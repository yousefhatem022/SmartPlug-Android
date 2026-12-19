# ESP32 SmartPlug Firmware (ThingsBoard-free)

This firmware is the first upgraded implementation based on the uploaded legacy ESP32 project.

## Preserved hardware mapping

| Part | ESP32 GPIO | Legacy behavior |
|---|---:|---|
| Relay IN | GPIO 5 | Active-LOW (`LOW` = ON, `HIGH` = OFF) |
| DS18B20 DATA | GPIO 4 | OneWire; use the existing 4.7 kΩ DATA-to-3V3 pull-up |
| ZMPT101B AO | GPIO 34 | Analog input |
| ACS712 OUT | GPIO 35 | Analog input |

## Build

1. Open this `firmware` folder in VS Code with PlatformIO.
2. Copy `src/secrets.example.h` to `src/secrets.h`.
3. Set Wi-Fi, MQTT broker hostname/port/credentials, device ID, and the broker's trusted CA certificate in `src/secrets.h`.
4. Build with `pio run`; upload with `pio run -t upload`; monitor with `pio device monitor`.

The checked-in `src/secrets.h` is only a placeholder so the project can compile before credentials are configured. It cannot connect to a real broker.

## MQTT contract

Base topic: `smartplug/<DEVICE_ID>`

- Publishes telemetry: `.../telemetry`
- Publishes retained device status: `.../status`
- Publishes retained availability/LWT: `.../availability` (`online` / `offline`)
- Subscribes to commands: `.../command`
- Publishes command acknowledgements: `.../ack`

Commands:

```json
{"command":"set_relay","commandId":"optional-id","on":true}
{"command":"set_limits","currentLimitA":5.0,"temperatureLimitC":45.0,"currentLimitEnabled":true}
{"command":"reset_fault","commandId":"optional-id"}
{"command":"emergency_stop","commandId":"optional-id"}
```

Telemetry uses the backend's current field names: `voltageV`, `currentA`, `apparentPowerVA`, `apparentEnergyVAh`, `temperatureC`, `loadConnected`, `relayOn`, `faultCode`, `highCurrent`, `highTemperature`, `currentLimitA`, `temperatureLimitC`, `currentLimitEnabled`, `rssiDbm`, and `uptimeSeconds`.

## What changed from the old firmware

- Removed all ThingsBoard hostnames, topics, RPC handlers, and access-token logic.
- Added a private MQTT topic contract that matches the project's FastAPI backend.
- Added reconnect scheduling and retained online/offline availability.
- Added command acknowledgements.
- Added a latched local safety fault: cloud ON commands cannot override a trip; reset is accepted only when sensor readings are valid, current is near zero, and temperature has returned below the configured limit with a margin.
- A successful reset leaves the relay OFF; it never restarts the load automatically.
- Persisted current/temperature protection settings and apparent-energy accumulation in ESP32 NVS.
- Fixed energy integration using elapsed time rather than `Power * 3600`.
- Kept the old GPIO mapping and legacy sensor conversion/calibration constants as the starting baseline to avoid silently changing established readings.

## Measurement semantics and calibration caveats

The old firmware computes `voltage × current`. This is **apparent power in VA**, not true real power in watts. The accumulated value is therefore **apparent energy in VAh**, not billing-grade kWh. True real power and kWh require synchronized voltage/current sampling and phase-aware processing (or a dedicated metering IC).

The legacy ADC conversion uses `raw × 5.0 / 4095` and `voltageCal = 333`, with ACS712 sensitivity `0.100 V/A`. These values are preserved for a first comparison with the working old project, not endorsed as universally correct ESP32 ADC calibration. Do not expose GPIO34/GPIO35 to signals outside ESP32 input limits. Verify sensor outputs and module supply/attenuation against the exact boards before reconnecting the sensor outputs. Keep mains wiring enclosed and have it handled/reviewed by a qualified person.

## Safety behavior

- Relay is forced OFF at boot.
- Local protection runs on the ESP32 and does not depend on Wi-Fi/cloud.
- Overcurrent, overtemperature, and sensor-failure faults latch.
- A cloud relay-OFF command is always allowed; a relay-ON command is rejected while a fault is latched.
- Reset requires valid temperature/current readings, temperature at least 2°C below the configured trip limit, and current below 0.20 A.
- Software protection is supplementary; it is not a replacement for correctly rated fuses, relay/contact protection, isolation, enclosure, and independent thermal/electrical protection.
