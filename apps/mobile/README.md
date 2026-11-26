# Eduverse mobile

One Flutter codebase for Android and iOS. This milestone implements the public school lookup: enter the school code, retrieve a published profile, and render the school-specific brand from the API. It stores no student records or authentication tokens.

## Run locally

Use Flutter **3.50.1** (also pinned in `.fvmrc`). Start the Eduverse API and ensure the target school's public profile is enabled. Then:

```sh
flutter pub get
flutter analyze
flutter test
flutter run --dart-define=EDU_API_ORIGIN=https://your-development-api.example
```

The origin is environment configuration, not something supplied by a school. The client expects HTTPS in release builds. For a local Android emulator, use `http://10.0.2.2:8080` in a debug build; for iOS simulator or other local development, use a trusted HTTPS endpoint if the platform disallows local HTTP. Do not grant broad cleartext exceptions in release.

## Scope and next work

- Public API: `GET /api/v1/public/schools/{slug}`; validates the returned school code and brand settings. No authentication or sensitive data is sent.
- Separate cache and cancellation per school, safe transport error states, and dynamic Material 3 colors.
- Next slices: OIDC/PKCE, tenant membership, permission-based navigation, student workflows, offline storage. The public profile does not assert school membership or expose a private workspace.
- Native build, simulator/device, app links, and store signing need platform-specific verification. No stores or release deployment are configured.
