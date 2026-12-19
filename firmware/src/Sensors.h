#pragma once
#include <Arduino.h>
#include <OneWire.h>
#include <DallasTemperature.h>
#include <Preferences.h>
#include "config.h"

struct Measurements {
  float voltageV = 0.0f;
  float currentA = 0.0f;
  float apparentPowerVA = 0.0f;
  float apparentEnergyVAh = 0.0f;
  float temperatureC = NAN;
  bool loadConnected = false;
  bool voltageValid = false;
  bool currentValid = false;
  bool temperatureValid = false;
};

class Sensors {
private:
  OneWire oneWire{PIN_DS18B20};
  DallasTemperature temperatureSensor{&oneWire};
  Preferences preferences;
  float voltageOffsetV = LEGACY_ADC_REFERENCE_V / 2.0f;
  float currentOffsetV = LEGACY_ADC_REFERENCE_V / 2.0f;
  float energyVAh = 0.0f;
  uint32_t lastEnergyUpdateMs = 0;
  uint32_t lastEnergySaveMs = 0;
  float lastValidTemperatureC = NAN;

  float adcPseudoVolts(uint16_t raw) const {
    // Intentionally preserves the old firmware's raw * 5.0 / 4095 conversion
    // so the existing calibration remains the starting point for comparison.
    return (static_cast<float>(raw) * LEGACY_ADC_REFERENCE_V) / ADC_MAX_COUNTS;
  }

  float calibrateOffset(uint8_t pin) {
    uint64_t sum = 0;
    for (uint16_t i = 0; i < ADC_CALIBRATION_SAMPLES; ++i) {
      sum += analogRead(pin);
      delayMicroseconds(ADC_SAMPLE_DELAY_US);
    }
    return adcPseudoVolts(static_cast<uint16_t>(sum / ADC_CALIBRATION_SAMPLES));
  }

  float sampleRms(uint8_t pin, float offsetV) {
    double sumSquares = 0.0;
    for (uint16_t i = 0; i < ADC_RMS_SAMPLES; ++i) {
      const float sampleV = adcPseudoVolts(analogRead(pin)) - offsetV;
      sumSquares += static_cast<double>(sampleV) * sampleV;
      delayMicroseconds(ADC_SAMPLE_DELAY_US);
    }
    return sqrtf(static_cast<float>(sumSquares / ADC_RMS_SAMPLES));
  }

  void updateTemperature() {
    const float value = temperatureSensor.getTempCByIndex(0);
    if (value != DEVICE_DISCONNECTED_C && value != 85.0f && isfinite(value) && value >= -55.0f && value <= 125.0f) {
      lastValidTemperatureC = value;
    }
    // Start the next conversion without blocking the main loop for 375–750 ms.
    temperatureSensor.requestTemperatures();
  }

public:
  void begin() {
    analogReadResolution(12);
    analogSetPinAttenuation(PIN_VOLTAGE, ADC_11db);
    analogSetPinAttenuation(PIN_CURRENT, ADC_11db);

    Serial.println(F("Calibrating ADC zero offsets (legacy method)..."));
    voltageOffsetV = calibrateOffset(PIN_VOLTAGE);
    currentOffsetV = calibrateOffset(PIN_CURRENT);

    temperatureSensor.begin();
    temperatureSensor.setResolution(11);
    temperatureSensor.setWaitForConversion(false);
    temperatureSensor.requestTemperatures();

    preferences.begin("smartplug", false);
    energyVAh = preferences.getFloat("energyVAh", 0.0f);
    lastEnergyUpdateMs = millis();
    lastEnergySaveMs = millis();
  }

  Measurements read(bool integrateEnergy) {
    Measurements result;

    const float voltageSensorRms = sampleRms(PIN_VOLTAGE, voltageOffsetV);
    const float currentSensorRms = sampleRms(PIN_CURRENT, currentOffsetV);

    result.voltageV = voltageSensorRms * VOLTAGE_CALIBRATION;
    result.currentA = (currentSensorRms / ACS712_SENSITIVITY_V_PER_A) * CURRENT_CALIBRATION;
    if (result.voltageV < VOLTAGE_NOISE_FLOOR_V) result.voltageV = 0.0f;
    if (result.currentA < CURRENT_NOISE_FLOOR_A) result.currentA = 0.0f;

    result.voltageValid = isfinite(result.voltageV) && result.voltageV >= 0.0f;
    result.currentValid = isfinite(result.currentA) && result.currentA >= 0.0f;
    result.apparentPowerVA = result.voltageV * result.currentA;
    result.loadConnected = result.currentA > 0.05f;

    const uint32_t now = millis();
    const float elapsedHours = static_cast<float>(now - lastEnergyUpdateMs) / 3600000.0f;
    if (integrateEnergy && isfinite(result.apparentPowerVA) && elapsedHours > 0.0f && elapsedHours < 0.1f) {
      energyVAh += result.apparentPowerVA * elapsedHours;
    }
    lastEnergyUpdateMs = now;

    if (now - lastEnergySaveMs >= ENERGY_SAVE_INTERVAL_MS) {
      preferences.putFloat("energyVAh", energyVAh);
      lastEnergySaveMs = now;
    }
    result.apparentEnergyVAh = energyVAh;

    updateTemperature();
    result.temperatureC = lastValidTemperatureC;
    result.temperatureValid = isfinite(lastValidTemperatureC);
    return result;
  }

  void saveEnergyNow() { preferences.putFloat("energyVAh", energyVAh); }
};
