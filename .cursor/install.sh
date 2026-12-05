#!/usr/bin/env bash
# Cloud Agent / local bootstrap: Flutter (via FVM), Dart, JDK 17, Android SDK CLI tools.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

export DEBIAN_FRONTEND=noninteractive

sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  ca-certificates \
  curl \
  git \
  openjdk-17-jdk \
  python3 \
  python3-pip \
  unzip \
  wget \
  xz-utils \
  zip

# JDK 17 is required by the Android Gradle plugin for this project.
sudo ln -sf /usr/lib/jvm/java-17-openjdk-amd64 /usr/lib/jvm/java-17-openjdk || true
export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
sudo update-alternatives --set java "$(readlink -f /usr/lib/jvm/java-17-openjdk-amd64/bin/java)" 2>/dev/null || true

ANDROID_SDK_ROOT="${ANDROID_SDK_ROOT:-/opt/android-sdk}"
sudo mkdir -p "$ANDROID_SDK_ROOT/cmdline-tools"
if [ ! -x "$ANDROID_SDK_ROOT/cmdline-tools/latest/bin/sdkmanager" ]; then
  TMP_ZIP="$(mktemp /tmp/cmdline-tools.XXXXXX.zip)"
  curl -fsSL "https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip" -o "$TMP_ZIP"
  sudo rm -rf "$ANDROID_SDK_ROOT/cmdline-tools/latest"
  sudo unzip -q "$TMP_ZIP" -d "$ANDROID_SDK_ROOT/cmdline-tools"
  sudo mv "$ANDROID_SDK_ROOT/cmdline-tools/cmdline-tools" "$ANDROID_SDK_ROOT/cmdline-tools/latest"
  rm -f "$TMP_ZIP"
fi
sudo chown -R "$(whoami):$(whoami)" "$ANDROID_SDK_ROOT" 2>/dev/null || sudo chmod -R a+w "$ANDROID_SDK_ROOT"

export ANDROID_HOME="$ANDROID_SDK_ROOT"
export ANDROID_SDK_ROOT
export PATH="$ANDROID_SDK_ROOT/cmdline-tools/latest/bin:$ANDROID_SDK_ROOT/platform-tools:$PATH"

yes | sdkmanager --licenses >/dev/null || true
sdkmanager --install \
  "platform-tools" \
  "platforms;android-36" \
  "build-tools;35.0.0" \
  "ndk;28.2.13676358"

# Bootstrap Dart/Flutter so we can install FVM, then pin to .fvmrc.
if ! command -v dart >/dev/null 2>&1; then
  BOOTSTRAP_FLUTTER="/tmp/flutter-bootstrap"
  rm -rf "$BOOTSTRAP_FLUTTER"
  git clone https://github.com/flutter/flutter.git -b stable --depth 1 "$BOOTSTRAP_FLUTTER"
  export PATH="$BOOTSTRAP_FLUTTER/bin:$PATH"
  flutter --version
fi

dart pub global activate fvm
export PATH="$HOME/.pub-cache/bin:$PATH"

fvm install

# Reactivate FVM with the pinned SDK's Dart (bootstrap Flutter may use a newer Dart).
"$REPO_ROOT/.fvm/flutter_sdk/bin/dart" pub global activate fvm

fvm flutter config --jdk-dir "$JAVA_HOME"
fvm flutter doctor -v

cd lib/l10n
python3 collect_translations.py
cd "$REPO_ROOT"

fvm flutter pub get

for bin in fvm flutter dart; do
  target="/usr/local/bin/$bin"
  if [ -L "$target" ] || [ -e "$target" ]; then
    sudo rm -f "$target"
  fi
  if [ "$bin" = "fvm" ]; then
    sudo ln -sf "$HOME/.pub-cache/bin/fvm" "$target"
  else
    sudo ln -sf "$REPO_ROOT/.fvm/flutter_sdk/bin/$bin" "$target"
  fi
done

echo "Install complete. Flutter: $(fvm flutter --version | head -1)"