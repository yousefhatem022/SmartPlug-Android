# SmartPlug Backend

FastAPI REST API + MQTT subscriber/publisher + SQLAlchemy persistence.

## Local setup

```bash
python -m venv .venv
# activate it
pip install -r requirements.txt
cp .env.example .env
# Fill DATABASE_URL, MQTT_HOST/PORT/credentials, ADMIN_PASSWORD, JWT_SECRET and CORS_ORIGINS.
uvicorn app.main:app --reload --port 8000
```

OpenAPI docs: `http://localhost:8000/docs`.

## MQTT contract

Base topic: `smartplug/<DEVICE_ID>`

| Topic | Direction | Purpose |
|---|---|---|
| `.../telemetry` | ESP32 → broker → API | Sensor measurements and device flags |
| `.../status` | ESP32 → broker → API | Retained relay/fault/limit state |
| `.../availability` | ESP32 → broker → API | Retained `online` / Last Will `offline` |
| `.../command` | API → broker → ESP32 | Relay, limit, reset, emergency-stop commands |
| `.../ack` | ESP32 → broker → API | Command result correlated by `commandId` |

All commands are published QoS 1 and include a UUID `commandId`. The API records a command as queued before publishing it, then updates it when an acknowledgement arrives. An HTTP `queued: true` response means the broker accepted the publish; it does **not** mean the physical relay has changed. Query `GET /api/commands` for acknowledgement state.

## REST endpoints

- `GET /health` — service and MQTT health.
- `POST /api/auth/login` — returns a 12-hour bearer token.
- `GET /api/device` — latest state and online status (45-second freshness window).
- `GET /api/telemetry?limit=100` — stored measurement history.
- `GET /api/events?limit=50` — device, safety and command events.
- `GET /api/commands?limit=30` — queued/acknowledged command history.
- `POST /api/commands/relay` — `{"on":true}`.
- `POST /api/commands/limits` — `{"currentLimitA":5.0,"temperatureLimitC":55,"currentLimitEnabled":true}`.
- `POST /api/commands/reset-fault` — request local safe reset.
- `POST /api/commands/emergency-stop` — latch local emergency stop.

## Security notes

Use a managed MQTT broker with TLS and non-empty credentials for cloud use. Keep credentials and JWT secret only in environment variables. The anonymous Mosquitto listener in `deploy/mosquitto.conf` is for isolated local development only and must never be exposed to the public internet. Before public production use, add broker topic ACLs/unique device credentials, login rate limiting, password hashing and user management, audit retention policies, backups, and monitoring. The current API uses one environment-configured administrator account.
