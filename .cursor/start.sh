#!/usr/bin/env bash
# Runs on every Cloud Agent boot: ensure Android SDK env vars are set for non-login shells.
set -euo pipefail

ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-/opt/android-sdk}"
export ANDROID_HOME="$ANDROID_SDK_ROOT"
export ANDROID_SDK_ROOT

if [ -d "$ANDROID_SDK_ROOT/cmdline-tools/latest/bin" ]; then
  export PATH="$ANDROID_SDK_ROOT/cmdline-tools/latest/bin:$ANDROID_SDK_ROOT/platform-tools:$PATH"
fi

if command -v fvm >/dev/null 2>&1; then
  REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  if [ -d "$REPO_ROOT/.fvm/flutter_sdk/bin" ]; then
    export PATH="$REPO_ROOT/.fvm/flutter_sdk/bin:$HOME/.pub-cache/bin:$PATH"
  fi
fi

# Accept licenses quietly if a new SDK component was added (idempotent).
if command -v sdkmanager >/dev/null 2>&1; then
  yes | sdkmanager --licenses >/dev/null 2>&1 || true
fi

exit 0