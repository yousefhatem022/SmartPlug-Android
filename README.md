# SmartPlug IoT — private cloud platform

A replacement for the retired ThingsBoard setup, based on the uploaded ESP32 project (ESP32 + ZMPT101B + ACS712-20A + DS18B20 + active-low relay). The repository contains the ESP32 firmware, FastAPI backend, React web dashboard, Flutter Android client, and deployment templates.

## Important status

This is an initial implementation scaffold, not a certified electrical protection product and not yet a production deployment. Sensor calibration, relay ratings, electrical isolation, cloud credentials, TLS CA certificates, and physical tests are required before connecting a real mains load. Do not use the legacy Wi-Fi password or ThingsBoard token; rotate them because they were included in the uploaded source.

## Architecture

- ESP32 publishes `smartplug/<device-id>/telemetry`, `/status`, and retained `/availability`; subscribes to `/command`; publishes `/ack`.
- FastAPI subscribes to telemetry/status, persists readings, and publishes authenticated user commands to MQTT.
- React web and Flutter Android call the same REST API.
- MQTT is intended to use TLS on port 8883 in cloud deployment. Local Docker MQTT is deliberately plain port 1883 for isolated development only.

## 1) ESP32 firmware

Open `firmware/` in VS Code with PlatformIO. Edit the placeholder `firmware/src/secrets.h` (or copy `secrets.example.h`) with Wi-Fi and MQTT values plus the broker CA certificate. Keep `secrets.h` out of version control. The checked-in credentials are placeholders and cannot connect.

Libraries are declared in `platformio.ini`. Build and flash:

```bash
pio run
pio run --target upload
pio device monitor
```

Pin assignments preserve the uploaded project: relay GPIO5 (active-low), DS18B20 GPIO4, ZMPT101B GPIO34, ACS712 GPIO35. Confirm these against the physical board. DS18B20 needs its correct pull-up resistor. Never assume the legacy `333` voltage multiplier is calibrated.

### Calibration checklist

1. Keep the load disconnected and verify the relay boots OFF.
2. Verify all sensor outputs stay within the ESP32 ADC input range (never expose ESP32 GPIO to 5V).
3. Calibrate ZMPT101B `VOLTAGE_SCALE` using a trusted true-RMS meter across several safe operating points.
4. Calibrate ACS712 offset and `CURRENT_CALIBRATION` using a known resistive load and a trusted meter. The nominal 100mV/A value is only a starting point.
5. Verify relay contact rating, fuse, enclosure, creepage/clearance, isolation, and thermal behavior with a qualified person.
6. Test over-current, over-temperature, disconnected sensor, Wi-Fi loss, MQTT loss, and reboot behavior with a safe low-voltage test setup before mains testing.

The firmware calculates **apparent power (VA)** as Vrms × Irms. It does not claim true real power (W) or power factor because phase-aware simultaneous voltage/current sampling is not implemented. The accumulated quantity is apparent energy (VAh), not billing-grade real energy (Wh). The counter is saved to ESP32 NVS approximately once per minute; a sudden power loss may lose the most recent minute of accumulation.

Safety is enforced locally on the ESP32. A trip latches and requires an explicit reset command, and reset is accepted only when sensor readings are valid and the measured current and temperature have returned to safe margins. Cloud commands cannot override a latched trip. Software protection is supplementary and must never replace correctly rated hardware protection.

## 2) Cloud services (free-tier starting point)

The free-hosting products and limits can change. Verify current terms and region availability before creating accounts. Suggested deployment split:

- **MQTT broker:** HiveMQ Cloud Serverless (TLS endpoint on 8883). Create broker credentials; use the CA chain required by the broker in `secrets.h` and backend `MQTT_CA_FILE` if needed.
- **Database:** Neon PostgreSQL. Create a database and copy its TLS-enabled connection string into `DATABASE_URL`.
- **Backend:** Render Web Service using `backend/Dockerfile`; set environment variables from `backend/.env.example`. Render provides a free service URL on supported plans, subject to sleeping/usage limits.
- **Website:** Vercel project rooted at `frontend`; build command `npm run build`, output directory `dist`; set `VITE_API_URL` to the backend URL.
- **Free URL:** use the provider subdomains initially (for example `*.vercel.app` and `*.onrender.com`); no custom domain purchase required.

Do not put database passwords, MQTT credentials, JWT secrets, or device credentials in the React app. Only `VITE_API_URL` is public.

### Backend local run

```bash
cd backend
python -m venv .venv
# activate the venv, then:
pip install -r requirements.txt
cp .env.example .env
# set DATABASE_URL, MQTT_*, ADMIN_PASSWORD, JWT_SECRET
uvicorn app.main:app --reload --port 8000
```

API docs: `http://localhost:8000/docs`. The current login is a single administrator account configured by environment variables. Add proper user management, password hashing, refresh tokens, audit logging, and per-device authorization before public production use.

### Website local run

```bash
cd frontend
npm install
# create .env.local with VITE_API_URL=http://localhost:8000
npm run dev
```

### Android app local run

Install Flutter SDK and Android Studio, then:

```bash
cd android_app
flutter pub get
flutter run --dart-define=API_URL=http://10.0.2.2:8000
```

For a physical phone, use a reachable HTTPS backend URL rather than `10.0.2.2`. The mobile client is an initial functional UI; push notifications, secure token storage, app signing, and Play Store release configuration are not yet implemented.

## 3) Local MQTT testing

The `deploy/docker-compose.yml` file runs an intentionally anonymous local broker for development only. Do not expose it to the public internet. Copy `deploy/.env.example` to `deploy/.env` and change `MQTT_HOST` to `mqtt` for the backend. For the ESP32 bench test, set `MQTT_HOST` to the computer LAN IP, `MQTT_PORT` to 1883, `MQTT_USE_TLS` to 0, and leave MQTT username/password blank. For cloud use, use TLS and broker credentials.

## MQTT message contract

Command topic `smartplug/<device-id>/command`:

```json
{"command":"set_relay","on":true}
{"command":"set_limits","currentLimitA":5.0,"temperatureLimitC":55,"currentLimitEnabled":true}
{"command":"reset_fault"}
{"command":"emergency_stop"}
```

Telemetry topic `smartplug/<device-id>/telemetry` includes `voltageV`, `currentA`, `apparentPowerVA`, `apparentEnergyVAh`, `temperatureC`, `loadConnected`, `relayOn`, `faultCode`, limits, RSSI, and uptime. Status and command acknowledgements are published separately.

## Known next engineering tasks

- Replace nominal/legacy sensor scaling with measured calibration constants and ideally simultaneous ADC sampling for real power and power factor.
- Persist protection settings in ESP32 NVS; add brownout-safe behavior and sensor plausibility checks.
- Implement broker ACLs and unique credentials per device; verify command acknowledgement and state reconciliation.
- Add WebSocket/SSE live updates instead of dashboard polling; add notification delivery (FCM) and event history.
- Add user/device provisioning, hashed passwords, rate limits, CSRF/CORS hardening, audit log, backups, and deployment health checks.
- Add automated unit/integration tests and hardware-in-the-loop validation.

## 4) Web dashboard status (Phase 3)

The React dashboard now includes:

- Login using the backend-issued bearer token.
- Three-second polling for device state, the latest 120 telemetry samples, recent events, and recent commands.
- Voltage, current, apparent-power, and temperature cards plus an apparent-power history chart.
- Relay control, protection-limit updates, safe fault-reset request, and emergency-stop request.
- Recent device/protection events and command history, including queued, acknowledged, rejected, and publish-failed states.
- Explicit queued-versus-acknowledged messaging: a successful API publish is not displayed as proof that the physical relay changed.

Build and deployment have not yet been verified in this environment because the frontend npm dependencies are not installed and package-registry access was unavailable. On a machine with npm access, run `npm install` and `npm run build` from `frontend/` before deploying to Vercel.

## 5) Android client status (Phase 4)

The Flutter client now mirrors the core dashboard: login, live measurements, apparent-power chart, relay/protection controls, safety status, event history, and command acknowledgement history. It shares the same FastAPI backend and topic contract as the website. Generate the native Android runner and build instructions from `android_app/README.md`. Flutter SDK was not available in the generation environment, so Dart analysis and APK compilation remain unverified.
