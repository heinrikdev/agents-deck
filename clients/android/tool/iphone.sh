#!/bin/bash
# The deck app on an iPhone (paired with Xcode, over USB or Wi-Fi): what
# `adb` and the intent extras do for the tablet.
#
#   tool/iphone.sh install                 build (release, signed) and install
#   tool/iphone.sh bundle FILE             the pairing (agentctl pair iphone
#                                          --bundle FILE); FILE is deleted after
#   tool/iphone.sh host IP                 the Mac's Wi-Fi address
#   tool/iphone.sh tunnel DECK,EXTRAS      the Mac's Cloudflare Tunnel hostnames
#   tool/iphone.sh launch                  open the app
#
# IPHONE=<devicectl identifier> picks the phone; else the first paired one.
set -euo pipefail

HERE="$(cd "$(dirname "$0")/.." && pwd)"   # clients/android
APP_ID=dev.raiget.agentsdeck

device() {
  if [ -n "${IPHONE:-}" ]; then echo "$IPHONE"; return; fi
  local j; j="$(mktemp)"
  xcrun devicectl list devices --json-output "$j" >/dev/null 2>&1
  python3 -c '
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    hw = d.get("hardwareProperties", {})
    if hw.get("platform") == "iOS" and hw.get("deviceType") == "iPhone" \
       and d.get("connectionProperties", {}).get("pairingState") == "paired":
        print(d["identifier"]); break
' "$j"
  rm -f "$j"
}

put() {  # put <local file> <name in Documents>
  local dev; dev="$(device)"
  [ -n "$dev" ] || { echo "no paired iPhone found" >&2; exit 1; }
  xcrun devicectl device copy to --device "$dev" --source "$1" \
    --destination "Documents/$2" --domain-type appDataContainer \
    --domain-identifier "$APP_ID" >/dev/null
  echo "$2 → iPhone"
}

text() {  # text <name> <value>
  local f; f="$(mktemp)"
  printf '%s' "$2" > "$f"
  put "$f" "$1"
  rm -f "$f"
}

case "${1:-}" in
  install)
    if [ -z "${FLUTTER_ROOT:-}" ]; then
      FLUTTER_ROOT="$(ls -d "$HOME"/sdk/flutter-* 2>/dev/null | sort -V | tail -1)"
    fi
    (cd "$HERE" && "$FLUTTER_ROOT/bin/flutter" build ios --release)
    xcrun devicectl device install app --device "$(device)" \
      "$HERE/build/ios/iphoneos/Runner.app" >/dev/null
    echo "installed"
    ;;
  bundle)
    [ -f "${2:-}" ] || { echo "usage: $0 bundle FILE" >&2; exit 1; }
    put "$2" agents.json
    rm -f "$2"   # a private key: only the phone keeps it
    ;;
  host)
    [[ "${2:-}" =~ ^[A-Za-z0-9.:-]{1,253}$ ]] || { echo "usage: $0 host IP" >&2; exit 1; }
    text host.txt "$2"
    ;;
  tunnel)
    [[ "${2:-}" =~ ^[A-Za-z0-9.-]+,[A-Za-z0-9.-]+$ ]] || { echo "usage: $0 tunnel DECK,EXTRAS" >&2; exit 1; }
    text tunnel.txt "$2"
    ;;
  launch)
    xcrun devicectl device process launch --device "$(device)" --terminate-existing "$APP_ID" >/dev/null
    echo "launched"
    ;;
  *)
    sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
    ;;
esac
