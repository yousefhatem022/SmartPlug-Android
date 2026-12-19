# SmartPlug IoT — Flutter Android client

The Flutter client uses the same FastAPI service as the web dashboard. It includes:

- Administrator login and locally persisted bearer token.
- Device online/offline status and periodic refresh (3 seconds).
- Voltage, current, apparent power, temperature, and apparent-power history chart.
- Relay control with offline/fault lockout.
- Current and temperature protection settings.
- Safe fault-reset request and a confirmation step before emergency stop.
- Recent device events and command acknowledgement history.
- Clear queued-versus-acknowledged messaging; queued is not treated as physical execution.

## Generate the Android runner

The source bundle keeps the Flutter application code and dependencies small. On a machine with Flutter installed, from this directory run:

```bash
flutter create --platforms=android .
flutter pub get
```

Then set the backend URL and run on an Android emulator:

```bash
flutter run --dart-define=API_URL=http://10.0.2.2:8000
```

For a physical Android phone, use the computer's LAN address for local testing, or preferably the deployed HTTPS backend URL:

```bash
flutter run --dart-define=API_URL=https://YOUR-BACKEND.onrender.com
```

Do not put backend administrator credentials or MQTT credentials in the mobile app. The app stores only the short-lived API bearer token using `shared_preferences`; for a production release, replace this with platform-secure storage, add session expiry handling, app signing, and a release security review.

## Build

```bash
flutter analyze
flutter build apk --release --dart-define=API_URL=https://YOUR-BACKEND.onrender.com
```

The Flutter SDK is not installed in the generation environment, so `flutter analyze` and APK compilation have not been run here.
