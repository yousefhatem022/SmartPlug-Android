from contextlib import asynccontextmanager
from datetime import datetime, timedelta, timezone
import hmac

from fastapi import Depends, FastAPI, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field
from sqlalchemy import desc, select
from sqlalchemy.orm import Session

from .config import settings
from .database import Base, engine, get_db
from .models import DeviceCommand, DeviceEvent, DeviceState, Telemetry
from .mqtt_service import client as mqtt_client, publish_command, start_mqtt, stop_mqtt
from .security import create_token, require_user


@asynccontextmanager
async def lifespan(app: FastAPI):
    Base.metadata.create_all(bind=engine)
    start_mqtt()
    yield
    stop_mqtt()


app = FastAPI(title=settings.app_name, version="1.1.0", lifespan=lifespan)
origins = [item.strip() for item in settings.cors_origins.split(",") if item.strip()]
app.add_middleware(CORSMiddleware, allow_origins=origins, allow_credentials=True,
                   allow_methods=["GET", "POST", "OPTIONS"], allow_headers=["Authorization", "Content-Type"])


class Login(BaseModel):
    username: str = Field(min_length=1, max_length=80)
    password: str = Field(min_length=1, max_length=256)


class RelayCommand(BaseModel):
    on: bool


class Limits(BaseModel):
    currentLimitA: float = Field(ge=0.2, le=10)
    temperatureLimitC: float = Field(ge=25, le=90)
    currentLimitEnabled: bool = True


def _online(last_seen) -> bool:
    if not last_seen:
        return False
    if last_seen.tzinfo is None:
        last_seen = last_seen.replace(tzinfo=timezone.utc)
    return last_seen >= datetime.now(timezone.utc) - timedelta(seconds=45)


def _send(payload: dict):
    try:
        return publish_command(payload)
    except RuntimeError as exc:
        raise HTTPException(status_code=503, detail=str(exc)) from exc


@app.get("/health")
def health():
    return {"ok": True, "mqttConnected": mqtt_client.is_connected(), "version": app.version}


@app.post("/api/auth/login")
def login(body: Login):
    username_ok = hmac.compare_digest(body.username, settings.admin_username)
    password_ok = hmac.compare_digest(body.password, settings.admin_password)
    if not (username_ok and password_ok):
        raise HTTPException(status_code=401, detail="Incorrect username or password")
    return {"accessToken": create_token(body.username), "tokenType": "bearer", "expiresIn": 43200}


@app.get("/api/device")
def device(_: str = Depends(require_user), db: Session = Depends(get_db)):
    state = db.get(DeviceState, settings.device_id)
    if not state:
        return {"deviceId": settings.device_id, "online": False, "relayOn": False,
                "faultCode": 0, "lastSeen": None, "lastTelemetry": None}
    return {"deviceId": state.device_id, "online": bool(state.online and _online(state.last_seen)),
            "relayOn": state.relay_on, "faultCode": state.fault_code,
            "lastSeen": state.last_seen, "lastTelemetry": state.last_telemetry}


@app.get("/api/telemetry")
def telemetry(limit: int = Query(100, ge=1, le=1000), _: str = Depends(require_user),
              db: Session = Depends(get_db)):
    rows = db.scalars(select(Telemetry).where(Telemetry.device_id == settings.device_id)
                      .order_by(desc(Telemetry.created_at)).limit(limit)).all()
    return [{"timestamp": row.created_at, "voltageV": row.voltage_v, "currentA": row.current_a,
             "apparentPowerVA": row.apparent_power_va, "apparentEnergyVAh": row.apparent_energy_vah,
             "temperatureC": row.temperature_c, "relayOn": row.relay_on,
             "loadConnected": row.load_connected, "faultCode": row.fault_code} for row in reversed(rows)]


@app.get("/api/events")
def events(limit: int = Query(50, ge=1, le=200), _: str = Depends(require_user),
           db: Session = Depends(get_db)):
    rows = db.scalars(select(DeviceEvent).where(DeviceEvent.device_id == settings.device_id)
                      .order_by(desc(DeviceEvent.created_at)).limit(limit)).all()
    return [{"id": row.id, "type": row.event_type, "severity": row.severity,
             "message": row.message, "payload": row.payload, "timestamp": row.created_at}
            for row in rows]


@app.get("/api/commands")
def commands(limit: int = Query(30, ge=1, le=100), _: str = Depends(require_user),
             db: Session = Depends(get_db)):
    rows = db.scalars(select(DeviceCommand).where(DeviceCommand.device_id == settings.device_id)
                      .order_by(desc(DeviceCommand.created_at)).limit(limit)).all()
    return [{"commandId": row.command_id, "command": row.command, "payload": row.payload,
             "state": row.state, "accepted": row.accepted, "responseMessage": row.response_message,
             "createdAt": row.created_at, "acknowledgedAt": row.acknowledged_at} for row in rows]


@app.post("/api/commands/relay")
def relay(body: RelayCommand, _: str = Depends(require_user)):
    return _send({"command": "set_relay", "on": body.on})


@app.post("/api/commands/limits")
def limits(body: Limits, _: str = Depends(require_user)):
    return _send({"command": "set_limits", **body.model_dump()})


@app.post("/api/commands/reset-fault")
def reset_fault(_: str = Depends(require_user)):
    return _send({"command": "reset_fault"})


@app.post("/api/commands/emergency-stop")
def emergency_stop(_: str = Depends(require_user)):
    return _send({"command": "emergency_stop"})
