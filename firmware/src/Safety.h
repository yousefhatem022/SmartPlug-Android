#pragma once
#include <Arduino.h>
#include <Preferences.h>
#include "config.h"
#include "Sensors.h"

enum FaultCode : uint8_t {
  FAULT_NONE = 0,
  FAULT_OVERCURRENT = 1,
  FAULT_OVERTEMPERATURE = 2,
  FAULT_TEMPERATURE_SENSOR = 3,
  FAULT_REMOTE_EMERGENCY_STOP = 4,
  FAULT_CURRENT_SENSOR = 5
};

class Safety {
private:
  FaultCode fault = FAULT_NONE;
  float currentLimitA = DEFAULT_CURRENT_LIMIT_A;
  float temperatureLimitC = DEFAULT_TEMP_LIMIT_C;
  bool currentLimitEnabled = DEFAULT_CURRENT_LIMIT_ENABLED;
  Preferences preferences;

  void persist() {
    preferences.putFloat("iLimit", currentLimitA);
    preferences.putFloat("tLimit", temperatureLimitC);
    preferences.putBool("iEnabled", currentLimitEnabled);
  }

public:
  void begin() {
    preferences.begin("smartplug", false);
    currentLimitA = preferences.getFloat("iLimit", DEFAULT_CURRENT_LIMIT_A);
    temperatureLimitC = preferences.getFloat("tLimit", DEFAULT_TEMP_LIMIT_C);
    currentLimitEnabled = preferences.getBool("iEnabled", DEFAULT_CURRENT_LIMIT_ENABLED);
    if (!isfinite(currentLimitA) || currentLimitA < 0.2f || currentLimitA > HARDWARE_MAX_CURRENT_A) currentLimitA = DEFAULT_CURRENT_LIMIT_A;
    if (!isfinite(temperatureLimitC) || temperatureLimitC < 25.0f || temperatureLimitC > 90.0f) temperatureLimitC = DEFAULT_TEMP_LIMIT_C;
  }

  bool configure(float amps, float celsius, bool enabled) {
    if (!isfinite(amps) || amps < 0.2f || amps > HARDWARE_MAX_CURRENT_A ||
        !isfinite(celsius) || celsius < 25.0f || celsius > 90.0f) return false;
    currentLimitA = amps;
    temperatureLimitC = celsius;
    currentLimitEnabled = enabled;
    persist();
    return true;
  }

  void evaluate(const Measurements& m, bool relayRequested) {
    if (fault != FAULT_NONE || !relayRequested) return;

    if (!m.temperatureValid) {
      fault = FAULT_TEMPERATURE_SENSOR;
      return;
    }
    if (!m.currentValid) {
      fault = FAULT_CURRENT_SENSOR;
      return;
    }
    if (m.temperatureC >= temperatureLimitC) {
      fault = FAULT_OVERTEMPERATURE;
      return;
    }
    const float activeCurrentLimit = currentLimitEnabled ? min(currentLimitA, HARDWARE_MAX_CURRENT_A) : HARDWARE_MAX_CURRENT_A;
    if (m.currentA > activeCurrentLimit) {
      fault = FAULT_OVERCURRENT;
    }
  }

  bool resetAllowed(const Measurements& m) const {
    return m.temperatureValid && m.currentValid &&
           m.temperatureC < (temperatureLimitC - RESET_TEMP_MARGIN_C) &&
           m.currentA < RESET_CURRENT_MAX_A;
  }

  bool reset(const Measurements& m) {
    if (!resetAllowed(m)) return false;
    fault = FAULT_NONE;
    return true;
  }

  void emergencyStop() { fault = FAULT_REMOTE_EMERGENCY_STOP; }
  bool tripped() const { return fault != FAULT_NONE; }
  FaultCode code() const { return fault; }
  float getCurrentLimit() const { return currentLimitA; }
  float getTemperatureLimit() const { return temperatureLimitC; }
  bool currentLimitIsEnabled() const { return currentLimitEnabled; }

  bool highCurrentWarning(float currentA) const {
    const float warningLimit = currentLimitEnabled ? max(0.0f, currentLimitA - 2.0f) : max(0.0f, HARDWARE_MAX_CURRENT_A - 2.0f);
    return currentA > warningLimit;
  }
  bool highTemperatureWarning(float temperatureC, bool valid) const {
    return valid && temperatureC > TEMP_WARNING_C;
  }
};
