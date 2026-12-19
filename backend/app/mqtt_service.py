import json
import ssl
from datetime import datetime, timezone
from uuid import uuid4

import paho.mqtt.client as mqtt
from sqlalchemy import select

from .config import settings
from .database import SessionLocal
from .models import DeviceCommand, DeviceEvent, DeviceState, Telemetry

client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="smartplug-api")
if settings.mqtt_username:
    client.username_pw_set(settings.mqtt_username, settings.mqtt_password)
if settings.mqtt_tls:
    if settings.mqtt_ca_file:
        client.tls_set(ca_certs=settings.mqtt_ca_file, tls_version=ssl.PROTOCOL_TLS_CLIENT)
    else:
        client.tls_set(tls_version=ssl.PROTOCOL_TLS_CLIENT)


def _base_topic() -> str:
    return f"smartplug/{settings.device_id}"


def _on_connect(c, userdata, flags, reason_code, properties):
    if reason_code == 0:
        base = _base_topic()
        c.subscribe([(f"{base}/telemetry", 1), (f"{base}/status", 1),
                     (f"{base}/ack", 1), (f"{base}/availability", 1)])
        print(f"MQTT connected; subscribed to {base}/#")
    else:
        print(f"MQTT connection rejected: {reason_code}")


def _event(db, event_type: str, message: str, payload: dict | None = None, severity: str = "info"):
    db.add(DeviceEvent(device_id=settings.device_id, event_type=event_type,
                       severity=severity, message=message, payload=payload))


def _on_message(c, userdata, msg):
    try:
        raw_text = msg.payload.decode("utf-8")
        if msg.topic.endswith("/availability"):
            availability = raw_text.strip().lower()
            data = {"online": availability == "online"}
        else:
            data = json.loads(raw_text)
            if not isinstance(data, dict):
                return
    except (UnicodeDecodeError, json.JSONDecodeError):
        print(f"Ignoring invalid MQTT payload on {msg.topic}")
        return

    db = SessionLocal()
    try:
        now = datetime.now(timezone.utc)
        state = db.get(DeviceState, settings.device_id) or DeviceState(device_id=settings.device_id)
        state.last_seen = now

        if msg.topic.endswith("/availability"):
            state.online = data["online"]
            _event(db, "availability", "Device online" if state.online else "Device offline", data,
                   "info" if state.online else "warning")
        elif msg.topic.endswith("/telemetry"):
            state.online = True
            state.last_telemetry = data
            if "relayOn" in data:
                state.relay_on = bool(data["relayOn"])
            if "faultCode" in data:
                state.fault_code = int(data["faultCode"] or 0)
            db.add(Telemetry(
                device_id=settings.device_id,
                voltage_v=data.get("voltageV"), current_a=data.get("currentA"),
                apparent_power_va=data.get("apparentPowerVA"),
                apparent_energy_vah=data.get("apparentEnergyVAh"),
                temperature_c=data.get("temperatureC"), relay_on=data.get("relayOn"),
                load_connected=data.get("loadConnected"), fault_code=data.get("faultCode"), raw=data,
            ))
        elif msg.topic.endswith("/status"):
            state.online = bool(data.get("online", True))
            state.relay_on = bool(data.get("relayOn", state.relay_on))
            previous_fault = int(state.fault_code or 0)
            reported_fault = int(data.get("faultCode", previous_fault))
            state.fault_code = reported_fault
            if reported_fault and reported_fault != previous_fault:
                _event(db, "safety_fault", f"Device reports safety fault {reported_fault}", data, "critical")
        elif msg.topic.endswith("/ack"):
            command_id = data.get("commandId")
            if command_id:
                command = db.get(DeviceCommand, str(command_id))
                if command:
                    command.accepted = bool(data.get("accepted", False))
                    command.state = "acknowledged" if command.accepted else "rejected"
                    command.response_message = str(data.get("message", ""))[:1000]
                    command.acknowledged_at = now
            _event(db, "command_ack", str(data.get("message", "Command acknowledged")), data,
                   "info" if data.get("accepted") else "warning")
            state.relay_on = bool(data.get("relayOn", state.relay_on))
            state.fault_code = int(data.get("faultCode", state.fault_code or 0))

        db.add(state)
        db.commit()
    except Exception as exc:
        db.rollback()
        print(f"MQTT persistence error: {exc}")
    finally:
        db.close()


client.on_connect = _on_connect
client.on_message = _on_message


def start_mqtt():
    try:
        client.connect_async(settings.mqtt_host, settings.mqtt_port, keepalive=45)
        client.loop_start()
    except Exception as exc:
        print(f"MQTT startup deferred: {exc}")


def stop_mqtt():
    try:
        client.loop_stop()
        client.disconnect()
    except Exception:
        pass


def publish_command(payload: dict):
    if not client.is_connected():
        raise RuntimeError("MQTT broker is not connected")

    command_id = str(uuid4())
    message = {**payload, "commandId": command_id}
    topic = f"{_base_topic()}/command"

    # Persist before publishing so a very fast device acknowledgement cannot race the DB insert.
    db = SessionLocal()
    try:
        db.add(DeviceCommand(command_id=command_id, device_id=settings.device_id,
                             command=str(payload.get("command", "unknown")), payload=message, state="queued"))
        db.add(DeviceEvent(device_id=settings.device_id, event_type="command_sent", severity="info",
                           message=f"Command sent: {payload.get('command', 'unknown')}", payload=message))
        db.commit()
    except Exception:
        db.rollback()
        raise
    finally:
        db.close()

    info = client.publish(topic, json.dumps(message), qos=1, retain=False)
    if info.rc != mqtt.MQTT_ERR_SUCCESS:
        db = SessionLocal()
        try:
            command_row = db.get(DeviceCommand, command_id)
            if command_row:
                command_row.state = "publish_failed"
                db.commit()
        finally:
            db.close()
        raise RuntimeError("MQTT publish failed")

    return {"queued": True, "commandId": command_id, "topic": topic, "command": message,
            "note": "Queued for device acknowledgement; this is not confirmation that the relay changed."}
