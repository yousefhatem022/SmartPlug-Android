#pragma once
// Copy to secrets.h and fill in your own values. Never commit secrets.h.
#define WIFI_SSID "CHANGE_ME"
#define WIFI_PASSWORD "CHANGE_ME"

// Cloud broker endpoint and credentials (TLS is strongly recommended).
#define MQTT_HOST "CHANGE_ME.s1.eu.hivemq.cloud"
#define MQTT_PORT 8883
#define MQTT_USE_TLS 1
#define MQTT_USERNAME "CHANGE_ME"
#define MQTT_PASSWORD "CHANGE_ME"
#define DEVICE_ID "smartplug-01"

// Paste the broker's trusted root CA certificate here.
// Do not use setInsecure() for an internet-facing deployment.
static const char MQTT_ROOT_CA[] PROGMEM = R"CERT(
-----BEGIN CERTIFICATE-----
REPLACE_WITH_REAL_BROKER_ROOT_CA_CERTIFICATE
-----END CERTIFICATE-----
)CERT";
