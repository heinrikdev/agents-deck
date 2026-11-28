#!/bin/sh
# Keeps the agents deck tablet linked over USB (run by the LaunchAgent
# dev.raiget.agentsdeck-usb). While the tablet is plugged in:
#  - forwards the deck's device port through the cable, so the tablet reaches
#    it at 127.0.0.1:7341 even with no network;
#  - lets the app keep the screen landscape, either way up (Android 16+
#    ignores the app's orientation on tablets, and a reboot undoes this);
#  - keeps adb reachable over Wi-Fi too (adb tcpip 5555, undone by a reboot),
#    remembering the tablet's address; with the cable out it reconnects to
#    it (tool/tadb picks whichever link is up);
#  - tells the app this Mac's address on the tablet's Wi-Fi, so it finds the
#    Mac again after the cable comes out (and after the Mac's IP changes).
ADB="$HOME/Library/Android/sdk/platform-tools/adb"
SERIAL="${AGENTSDECK_TABLET:-R9XNC0142MK}"
PKG=dev.raiget.agentsdeck
IPFILE="$HOME/Library/Caches/agentsdeck-tablet-ip"
last=""
tick=0
while :; do
  if [ "$("$ADB" -s "$SERIAL" get-state 2>/dev/null)" = device ]; then
    # 7341: the deck's device listener; 7342: deck-extras (usage, Mac load).
    for port in 7341 7342; do
      "$ADB" -s "$SERIAL" reverse --list 2>/dev/null | grep -q "tcp:$port" ||
        "$ADB" -s "$SERIAL" reverse "tcp:$port" "tcp:$port" >/dev/null 2>&1
    done
    if [ "$("$ADB" -s "$SERIAL" shell cmd window get-ignore-orientation-request 2>/dev/null | awk '{print $2}')" != false ]; then
      "$ADB" -s "$SERIAL" shell cmd window set-ignore-orientation-request false >/dev/null 2>&1
      "$ADB" -s "$SERIAL" shell cmd window user-rotation free >/dev/null 2>&1
      echo "$(date '+%F %T') tablet: landscape locked"
    fi
    # The Mac's address on the interface that reaches the tablet's Wi-Fi.
    tip=$("$ADB" -s "$SERIAL" shell ip -4 -o addr show wlan0 2>/dev/null | awk '{print $4}' | cut -d/ -f1)
    # adb over Wi-Fi: on after every reboot, and the address kept for later.
    if [ -n "$tip" ]; then
      [ "$(cat "$IPFILE" 2>/dev/null)" = "$tip" ] || echo "$tip" > "$IPFILE"
      if [ "$("$ADB" -s "$SERIAL" shell getprop service.adb.tcp.port 2>/dev/null | tr -d '\r')" != 5555 ]; then
        "$ADB" -s "$SERIAL" tcpip 5555 >/dev/null 2>&1 && echo "$(date '+%F %T') tablet: adb over Wi-Fi on" && sleep 3
      fi
      "$ADB" devices | grep -q "^$tip:5555[[:space:]]*device" || "$ADB" connect "$tip:5555" >/dev/null 2>&1
    fi
    ip=""
    if [ -n "$tip" ]; then
      ifc=$(route -n get "$tip" 2>/dev/null | awk '/interface:/{print $2}')
      [ -n "$ifc" ] && ip=$(ipconfig getifaddr "$ifc" 2>/dev/null)
    fi
    if [ -n "$ip" ] && [ "$ip" != "$last" ]; then
      "$ADB" -s "$SERIAL" shell am start -n "$PKG/.MainActivity" --es host "$ip" >/dev/null 2>&1 &&
        last="$ip" && echo "$(date '+%F %T') tablet: Mac at $ip"
    fi
  else
    last=""
    # Cable out: keep adb's Wi-Fi link to the tablet up (every ~30 s).
    tick=$(( (tick + 1) % 10 ))
    tip=$(cat "$IPFILE" 2>/dev/null)
    if [ "$tick" = 0 ] && [ -n "$tip" ] && ! "$ADB" devices | grep -q "^$tip:5555[[:space:]]*device"; then
      "$ADB" connect "$tip:5555" >/dev/null 2>&1
    fi
  fi
  sleep 3
done
