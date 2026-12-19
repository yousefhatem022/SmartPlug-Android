#include <Arduino.h>
#include <WiFi.h>
#include <WiFiClient.h>
#include <WiFiClientSecure.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include "config.h"
#include "Sensors.h"
#include "Safety.h"

Sensors sensors;
Safety safety;
WiFiClientSecure tlsClient;
WiFiClient plainClient;
PubSubClient mqtt;
Measurements latest;

bool relayOn = false;
bool relayRequested = false;
uint32_t lastSampleMs = 0;
uint32_t lastTelemetryMs = 0;
uint32_t lastWiFiAttemptMs = 0;
uint32_t lastMqttAttemptMs = 0;
String topicBase;
String topicTelemetry;
String topicStatus;
String topicCommand;
String topicAck;
String topicAvailability;

void driveRelay(bool turnOn) {
  // Local fault latch always has priority over a cloud request.
  relayOn = turnOn && !safety.tripped();
  const uint8_t outputLevel = RELAY_ACTIVE_LOW ? (relayOn ? LOW : HIGH) : (relayOn ? HIGH : LOW);
  digitalWrite(PIN_RELAY, outputLevel);
}

void publishDocument(const String& topic, JsonDocument& document, bool retained = false) {
  if (!mqtt.connected()) return;
  char payload[768];
  const size_t length = serializeJson(document, payload, sizeof(payload));
  if (length > 0 && length < sizeof(payload)) mqtt.publish(topic.c_str(), payload, retained);
}

void publishStatus() {
  StaticJsonDocument<256> document;
  document["deviceId"] = DEVICE_ID;
  document["online"] = true;
  document["relayOn"] = relayOn;
  document["faultCode"] = static_cast<uint8_t>(safety.code());
  document["currentLimitA"] = safety.getCurrentLimit();
  document["temperatureLimitC"] = safety.getTemperatureLimit();
  document["currentLimitEnabled"] = safety.currentLimitIsEnabled();
  publishDocument(topicStatus, document, true);
  if (mqtt.connected()) mqtt.publish(topicAvailability.c_str(), "online", true);
}

void publishAck(const char* command, const char* commandId, bool accepted, const char* message) {
  StaticJsonDocument<256> document;
  document["command"] = command;
  if (commandId && commandId[0]) document["commandId"] = commandId;
  document["accepted"] = accepted;
  document["message"] = message;
  document["relayOn"] = relayOn;
  document["faultCode"] = static_cast<uint8_t>(safety.code());
  publishDocument(topicAck, document, false);
}

void handleMqttMessage(char* topic, byte* payload, unsigned int length) {
  (void)topic;
  StaticJsonDocument<512> document;
  const DeserializationError error = deserializeJson(document, payload, length);
  if (error) {
    publishAck("invalid_json", nullptr, false, "Invalid JSON payload");
    return;
  }

  const char* command = document["command"] | "";
  const char* commandId = document["commandId"] | "";
  bool accepted = false;
  const char* message = "Unknown command";

  if (strcmp(command, "set_relay") == 0) {
    const bool requested = document["on"] | false;
    if (!requested) {
      relayRequested = false;
      driveRelay(false);
      accepted = true;
      message = "Relay switched OFF";
    } else if (safety.tripped()) {
      accepted = false;
      message = "Relay blocked: safety fault is latched; reset after conditions are safe";
    } else if (!latest.temperatureValid || !latest.currentValid) {
      // Do not latch a false sensor fault just because a command arrives before
      // the first complete sensor sample after boot. The user may retry shortly.
      accepted = false;
      message = "Sensor readings are not ready yet; retry after the first telemetry update";
    } else {
      relayRequested = true;
      safety.evaluate(latest, relayRequested);
      driveRelay(relayRequested);
      accepted = !safety.tripped() && relayOn;
      message = accepted ? "Relay switched ON" : "Relay blocked by safety checks";
    }
  } else if (strcmp(command, "set_limits") == 0) {
    const float amps = document["currentLimitA"] | safety.getCurrentLimit();
    const float tempC = document["temperatureLimitC"] | safety.getTemperatureLimit();
    const bool enabled = document["currentLimitEnabled"] | safety.currentLimitIsEnabled();
    accepted = safety.configure(amps, tempC, enabled);
    message = accepted ? "Protection limits saved" : "Invalid protection limit values";
    if (accepted) safety.evaluate(latest, relayRequested);
    if (safety.tripped()) { relayRequested = false; driveRelay(false); }
  } else if (strcmp(command, "reset_fault") == 0) {
    accepted = safety.reset(latest);
    if (accepted) {
      relayRequested = false; // Reset never automatically restarts the load.
      driveRelay(false);
      message = "Fault cleared; relay remains OFF";
    } else {
      message = "Reset rejected: temperature/current must be valid and safe";
    }
  } else if (strcmp(command, "emergency_stop") == 0) {
    safety.emergencyStop();
    relayRequested = false;
    driveRelay(false);
    accepted = true;
    message = "Emergency stop latched; explicit safe reset required";
  }

  publishAck(command, commandId, accepted, message);
  publishStatus();
}

void beginWiFi() {
  if (WiFi.status() == WL_CONNECTED || millis() - lastWiFiAttemptMs < WIFI_RETRY_INTERVAL_MS) return;
  lastWiFiAttemptMs = millis();
  Serial.printf("Connecting to Wi-Fi SSID: %s\n", WIFI_SSID);
  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
}

void beginMqtt() {
  if (mqtt.connected() || WiFi.status() != WL_CONNECTED || millis() - lastMqttAttemptMs < MQTT_RETRY_INTERVAL_MS) return;
  lastMqttAttemptMs = millis();

  const String clientId = String(DEVICE_ID) + "-" + String(static_cast<uint32_t>(ESP.getEfuseMac()), HEX);
  bool connected = false;
  if (strlen(MQTT_USERNAME) > 0) {
    connected = mqtt.connect(clientId.c_str(), MQTT_USERNAME, MQTT_PASSWORD,
                              topicAvailability.c_str(), 1, true, "offline");
  } else {
    connected = mqtt.connect(clientId.c_str(), nullptr, nullptr,
                              topicAvailability.c_str(), 1, true, "offline");
  }

  if (connected) {
    Serial.println(F("MQTT connected"));
    mqtt.subscribe(topicCommand.c_str(), 1);
    publishStatus();
  } else {
    Serial.printf("MQTT connection failed, state=%d\n", mqtt.state());
  }
}

void publishTelemetry() {
  StaticJsonDocument<512> document;
  document["deviceId"] = DEVICE_ID;
  document["voltageV"] = latest.voltageV;
  document["currentA"] = latest.currentA;
  // These are apparent values, not true real-power watts or billing kWh.
  document["apparentPowerVA"] = latest.apparentPowerVA;
  document["apparentEnergyVAh"] = latest.apparentEnergyVAh;
  if (latest.temperatureValid) document["temperatureC"] = latest.temperatureC;
  else document["temperatureC"] = nullptr;
  document["loadConnected"] = latest.loadConnected;
  document["relayOn"] = relayOn;
  document["faultCode"] = static_cast<uint8_t>(safety.code());
  document["highCurrent"] = safety.highCurrentWarning(latest.currentA);
  document["highTemperature"] = safety.highTemperatureWarning(latest.temperatureC, latest.temperatureValid);
  document["currentLimitA"] = safety.getCurrentLimit();
  document["temperatureLimitC"] = safety.getTemperatureLimit();
  document["currentLimitEnabled"] = safety.currentLimitIsEnabled();
  document["rssiDbm"] = WiFi.status() == WL_CONNECTED ? WiFi.RSSI() : 0;
  document["uptimeSeconds"] = millis() / 1000;
  publishDocument(topicTelemetry, document, false);
}

void setup() {
  Serial.begin(115200);
  delay(100);

  // Fail-safe output state before initializing network or sensors.
  pinMode(PIN_RELAY, OUTPUT);
  digitalWrite(PIN_RELAY, RELAY_ACTIVE_LOW ? HIGH : LOW);
  relayOn = false;
  relayRequested = false;

  topicBase = String(MQTT_TOPIC_PREFIX) + "/" + DEVICE_ID;
  topicTelemetry = topicBase + "/telemetry";
  topicStatus = topicBase + "/status";
  topicCommand = topicBase + "/command";
  topicAck = topicBase + "/ack";
  topicAvailability = topicBase + "/availability";

  sensors.begin();
  safety.begin();

  if (MQTT_USE_TLS) {
    tlsClient.setCACert(MQTT_ROOT_CA);
    mqtt.setClient(tlsClient);
  } else {
    mqtt.setClient(plainClient);
  }
  mqtt.setServer(MQTT_HOST, MQTT_PORT);
  mqtt.setCallback(handleMqttMessage);
  mqtt.setBufferSize(768);
  mqtt.setKeepAlive(MQTT_KEEPALIVE_SECONDS);
  mqtt.setSocketTimeout(5);

  beginWiFi();
  Serial.println(F("SmartPlug firmware ready; relay is OFF"));
}

void loop() {
  beginWiFi();
  beginMqtt();
  if (mqtt.connected()) mqtt.loop();

  const uint32_t now = millis();
  if (now - lastSampleMs >= SAMPLE_INTERVAL_MS) {
    lastSampleMs = now;
    latest = sensors.read(relayOn);
    safety.evaluate(latest, relayRequested);
    if (safety.tripped()) {
      relayRequested = false;
      driveRelay(false);
    } else {
      driveRelay(relayRequested);
    }
  }

  if (now - lastTelemetryMs >= TELEMETRY_INTERVAL_MS) {
    lastTelemetryMs = now;
    publishTelemetry();
    if (mqtt.connected()) publishStatus();
    Serial.printf("V=%.2fV I=%.3fA S=%.2fVA T=%.2fC Relay=%s Fault=%u\n",
                  latest.voltageV, latest.currentA, latest.apparentPowerVA,
                  latest.temperatureValid ? latest.temperatureC : NAN,
                  relayOn ? "ON" : "OFF", static_cast<uint8_t>(safety.code()));
  }
  delay(2);
}
