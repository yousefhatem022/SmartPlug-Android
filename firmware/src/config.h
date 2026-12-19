#pragma once
#include <Arduino.h>
#include "secrets.h"

// Hardware mapping copied from the uploaded legacy SystemVars.h.
static constexpr uint8_t PIN_RELAY = 5;       // Active-LOW relay input
static constexpr uint8_t PIN_DS18B20 = 4;
static constexpr uint8_t PIN_VOLTAGE = 34;    // ADC1, input-only
static constexpr uint8_t PIN_CURRENT = 35;    // ADC1, input-only
static constexpr bool RELAY_ACTIVE_LOW = true;

// Preserve the legacy conversion/calibration constants as the initial baseline.
// These are NOT proof of electrical accuracy; do not change without calibration.
static constexpr float LEGACY_ADC_REFERENCE_V = 5.0f;
static constexpr float VOLTAGE_CALIBRATION = 333.0f;
static constexpr float ACS712_SENSITIVITY_V_PER_A = 0.100f; // ACS712-20A nominal
static constexpr float CURRENT_CALIBRATION = 1.0f;
static constexpr float CURRENT_NOISE_FLOOR_A = 0.0f; // legacy Inoise = 0
static constexpr float VOLTAGE_NOISE_FLOOR_V = 0.0f; // legacy Vnoise = 0
static constexpr uint16_t ADC_MAX_COUNTS = 4095;
static constexpr uint16_t ADC_CALIBRATION_SAMPLES = 1000;
static constexpr uint16_t ADC_RMS_SAMPLES = 2000;
static constexpr uint16_t ADC_SAMPLE_DELAY_US = 200;

// Original protection defaults from SystemVars.h.
static constexpr float HARDWARE_MAX_CURRENT_A = 10.0f;
static constexpr float DEFAULT_CURRENT_LIMIT_A = 10.0f;
static constexpr bool DEFAULT_CURRENT_LIMIT_ENABLED = false;
static constexpr float DEFAULT_TEMP_LIMIT_C = 40.0f; // legacy TEMP_MAX
static constexpr float TEMP_WARNING_C = 30.0f;       // legacy TEMP_safe
static constexpr float RESET_CURRENT_MAX_A = 0.20f;
static constexpr float RESET_TEMP_MARGIN_C = 2.0f;

static constexpr uint32_t SAMPLE_INTERVAL_MS = 1000;
static constexpr uint32_t TELEMETRY_INTERVAL_MS = 3000;
static constexpr uint32_t WIFI_RETRY_INTERVAL_MS = 10000;
static constexpr uint32_t MQTT_RETRY_INTERVAL_MS = 5000;
static constexpr uint32_t ENERGY_SAVE_INTERVAL_MS = 60000;
static constexpr uint32_t MQTT_KEEPALIVE_SECONDS = 30;

static constexpr char MQTT_TOPIC_PREFIX[] = "smartplug";
