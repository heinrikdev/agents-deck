#!/bin/bash
# Builds the tablet APK and the Agents Panel DMG into an output folder:
#   tool/build-release.sh [out-dir]      (default: build/release)
# Runs the shared UI tests first. Used by .github/workflows/panel.yml on the
# self-hosted runner on this Mac, and works by hand too.
#
# Needs: Flutter (FLUTTER_ROOT or ~/sdk/flutter-*), the Android SDK, a JDK,
# Xcode. The APK is signed with ~/.android/debug.keystore (the key the tablet
# already has, so it installs over the old one). The tile-number font is
# licensed and not in git: it's taken from fonts/, else from
# ~/.config/agentsdeck-build/.
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"   # clients/android
UI="$HERE/../flutter/agents_ui"
OUT="${1:-$HERE/build/release}"

if [ -z "${FLUTTER_ROOT:-}" ]; then
  FLUTTER_ROOT="$(ls -d "$HOME"/sdk/flutter-* 2>/dev/null | sort -V | tail -1)"
fi
FLUTTER="$FLUTTER_ROOT/bin/flutter"
[ -x "$FLUTTER" ] || { echo "flutter not found (set FLUTTER_ROOT)" >&2; exit 1; }
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
export JAVA_HOME="${JAVA_HOME:-$(/usr/libexec/java_home 2>/dev/null || true)}"
export PATH="$FLUTTER_ROOT/bin:$PATH"

FONT=PPNeueMachina-Ultrabold.otf
if [ ! -f "$HERE/fonts/$FONT" ]; then
  if [ -f "$HOME/.config/agentsdeck-build/$FONT" ]; then
    mkdir -p "$HERE/fonts"
    cp "$HOME/.config/agentsdeck-build/$FONT" "$HERE/fonts/"
  else
    echo "missing fonts/$FONT (or ~/.config/agentsdeck-build/$FONT)" >&2
    exit 1
  fi
fi

echo "== tests"
(cd "$UI" && "$FLUTTER" pub get >/dev/null && "$FLUTTER" test --reporter compact)

cd "$HERE"
"$FLUTTER" pub get >/dev/null
echo "== apk"
"$FLUTTER" build apk --release --target-platform android-arm64
echo "== macos"
"$FLUTTER" build macos --release

echo "== dmg"
rm -rf "$OUT" && mkdir -p "$OUT"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/Agents Panel.app"
cp -R "build/macos/Build/Products/Release/Agents Panel.app" "$APP"
cp tool/deck-extras.py "$APP/Contents/Resources/"
codesign --force --deep --sign - "$APP"
cp dmg/Instalar.command dmg/Desinstalar.command dmg/LEIA-ME.txt "$STAGE/"
chmod +x "$STAGE"/*.command
hdiutil create -quiet -volname "Agents Panel" -srcfolder "$STAGE" -ov \
  -format UDZO "$OUT/Agents-Panel.dmg"
cp build/app/outputs/flutter-apk/app-release.apk "$OUT/agents-deck-tablet.apk"
(cd "$OUT" && shasum -a 256 Agents-Panel.dmg agents-deck-tablet.apk > SHA256SUMS)
ls -la "$OUT"
