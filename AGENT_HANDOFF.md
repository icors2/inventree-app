# AGENT_HANDOFF.md — Fork CI, cloud agents, and release workflow

Handoff notes for Chris and Cursor Cloud Agents working on **icors2/inventree-app**.

## What you are building

A **Flutter** Android (and upstream iOS) client for **InvenTree** inventory management. The app stores the server base URL and credentials locally after login.

## Cloud Agent environment

Committed config: **`.cursor/environment.json`**

- **`install`**: `.cursor/install.sh` — JDK 17, Android SDK command-line tools (API 36, NDK per `android/app/build.gradle`), FVM + pinned Flutter, `pub get`, translation codegen.
- **`start`**: `.cursor/start.sh` — exports `ANDROID_HOME` / PATH on each boot; re-accepts SDK licenses if needed.

After a successful environment build, agents can run:

```bash
fvm flutter analyze
fvm flutter test          # may need InvenTree server for full suite
fvm flutter build apk --debug
```

## GitHub Actions — Android APK

Workflow: **`.github/workflows/android.yaml`** (`Android`)

| Trigger | Behavior |
|---------|----------|
| Push to `master` | Build APK, upload artifact |
| Pull request to `master` | Same (validates fork changes) |
| `workflow_dispatch` | Manual build from Actions tab |
| Push tag `v*` (e.g. `v1.2.0`) | Build + attach APK to a **GitHub Release** |

**Artifact**: open the workflow run → **Artifacts** section.

- **`inventree-app-debug.apk`** — default when no signing secrets are configured.
- **`inventree-app-release.apk`** — when all signing secrets are set (see below).

APK path on runner:

- Debug: `build/app/outputs/flutter-apk/app-debug.apk`
- Release: `build/app/outputs/flutter-apk/app-release.apk`

### Optional release signing (fork secrets)

In the fork’s **Settings → Secrets and variables → Actions**, you may add:

| Secret | Purpose |
|--------|---------|
| `ANDROID_KEYSTORE_BASE64` | Base64-encoded `.jks` or `.keystore` |
| `ANDROID_KEY_ALIAS` | Key alias |
| `ANDROID_KEY_PASSWORD` | Key password |
| `ANDROID_STORE_PASSWORD` | Keystore password |

If any are missing, the workflow builds a **debug-signed** APK instead (still sideloadable).

### Other workflows (upstream)

| Workflow | Notes |
|----------|--------|
| `ci.yaml` | Analysis, clones InvenTree server, runs tests, Coveralls. Runs on public forks if Actions are enabled; may be slow. **Not disabled** in this fork. |
| `ios.yaml` | macOS iOS build `--no-codesign`. Unchanged; requires Apple toolchain on GitHub-hosted macOS. |

If GitHub Actions are disabled on the fork, enable them under **Settings → Actions → General**.

## Sideload the APK (Android)

1. Download the artifact from a green **Android** workflow run.
2. On the device: allow **Install unknown apps** for your file manager or browser.
3. Transfer the APK (USB, cloud storage, `adb install inventree-app-debug.apk`).
4. Open **InvenTree** and sign in.

```bash
adb install -r inventree-app-debug.apk
```

## Point the app at your InvenTree server

There is no hardcoded production URL in the fork docs. In the app:

1. Open the app → server selection / login flow.
2. Enter your server URL, e.g. `http://<server-ip>:8000` (use HTTPS in production).
3. Log in with a user account on that InvenTree instance.

For local/widget tests, upstream CI uses `http://localhost:8000` with a cloned [InvenTree](https://github.com/inventree/InvenTree) test server.

## Stay synced with upstream

```bash
git remote add upstream https://github.com/inventree/inventree-app.git   # once
git fetch upstream
git checkout master
git merge upstream/master    # or: git rebase upstream/master
git push origin master
```

Resolve conflicts in `pubspec.lock`, Gradle, and workflows carefully; re-run `fvm flutter pub get` and `invoke translate` after merges.

## Conventions

- **PR target**: `master` on **icors2/inventree-app** only.
- **Secrets**: never commit keystores, tokens, or internal hostnames (public fork).
- **Flutter**: respect `.fvmrc`; match CI’s FVM + translation steps before claiming a build is fixed.