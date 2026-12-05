# AGENTS.md — InvenTree mobile app (Flutter)

This repository is **icors2/inventree-app**, a public fork of [inventree/inventree-app](https://github.com/inventree/inventree-app). The app is the official **InvenTree** companion for phones and tablets: inventory, parts, stock, barcodes, purchase/sales orders, and more, talking to an [InvenTree server](https://github.com/inventree/InvenTree) over its REST API.

## Repository layout

| Path | Purpose |
|------|---------|
| `lib/` | Dart/Flutter application code (UI, API client, settings) |
| `lib/l10n/` | Translation ARB files; `collect_translations.py` generates Flutter localizations |
| `android/`, `ios/` | Platform projects (this fork focuses on **Android** builds) |
| `test/` | Unit and widget tests (many tests expect a running InvenTree server on port 8000) |
| `assets/` | Images, sounds, release notes |
| `.fvmrc` | Pinned Flutter SDK version (use **FVM**) |
| `tasks.py` | Invoke tasks (`translate`, `android`, `ios`, etc.) |
| `BUILDING.md` | Upstream developer setup notes |
| `.github/workflows/` | CI (analysis/tests), Android APK, iOS |
| `.cursor/` | Cloud Agent environment (`environment.json`, install/start scripts) |

## Toolchain

- **Flutter**: version in `.fvmrc` (currently 3.41.6). Always prefer `fvm flutter` / `fvm dart`.
- **JDK**: **17** for Android Gradle builds (`android/app/build.gradle`).
- **Python 3**: `lib/l10n/collect_translations.py` before analyze/build when translations change.

## Local build and test

```bash
# One-time (see .cursor/install.sh or BUILDING.md)
dart pub global activate fvm
fvm install
fvm flutter pub get
invoke translate   # or: cd lib/l10n && python3 collect_translations.py

fvm flutter analyze
fvm flutter test   # optional: start InvenTree test server per BUILDING.md / ci.yaml

# Debug APK (installable without release keystore)
fvm flutter build apk --debug
# Output: build/app/outputs/flutter-apk/app-debug.apk
```

Release APK/AAB requires `android/key.properties` and a keystore (see `AGENT_HANDOFF.md`). Without them, Gradle falls back to **debug signing** for release builds so CI and forks still produce installable APKs.

## Pull requests

- Open PRs only against **`master` on icors2/inventree-app**.
- Do **not** open PRs against upstream `inventree/inventree-app` from this fork unless explicitly coordinating with upstream maintainers.

## More detail

See **AGENT_HANDOFF.md** for CI artifacts, sideloading, server URL configuration, upstream sync, and optional Android signing secrets.