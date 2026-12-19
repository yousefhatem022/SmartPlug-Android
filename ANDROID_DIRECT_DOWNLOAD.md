# Permanent Android APK download link

This project includes a GitHub Actions workflow at `.github/workflows/android-release.yml`.
It builds the Flutter Android app, runs `flutter analyze`, and publishes a versioned GitHub Release when a `v*` tag is pushed.

## One-time setup

1. Create a **public** GitHub repository and upload/push this project folder.
2. In the repository, open **Settings → Secrets and variables → Actions → Variables**.
3. Add a repository variable named `API_URL` containing the HTTPS URL of the deployed SmartPlug FastAPI backend. The backend must be reachable from the phone over the internet; a local address such as `192.168.x.x` only works while the phone is on that same LAN and is not a public deployment.
4. Open **Actions → Build SmartPlug Android APK → Run workflow** to test the build. This creates a downloadable workflow artifact.
5. To publish a permanent versioned release, create and push a tag such as `v1.0.0`:

   ```bash
   git tag v1.0.0
   git push origin v1.0.0
   ```

## Direct download URL

After the first successful tagged release, the stable URL is:

`https://github.com/OWNER/REPOSITORY/releases/latest/download/app-release.apk`

Replace `OWNER/REPOSITORY` with the actual public repository path. Each later tagged release updates the `latest` download target.

## Important

- The direct APK URL does not host the backend. The API must be deployed separately with HTTPS, authentication, and secure configuration.
- Do not put administrator passwords, MQTT credentials, or signing keystores in the repository.
- The APK is not signed with a private production release key by this workflow. For distribution beyond testing, configure Android release signing with GitHub Actions secrets and review app security/session storage first.
