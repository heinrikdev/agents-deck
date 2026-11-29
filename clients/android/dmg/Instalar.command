#!/bin/bash
# Instala o Agents Panel (o deck do tablet em tela cheia no Mac) e o serviço
# deck-extras que ele usa (novo agente, sessões, chat, rename, uso do Claude).
set -e
DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$HOME/Applications/Agents Panel.app"
SUP="$HOME/Library/Application Support/AgentsPanel"
PLIST="$HOME/Library/LaunchAgents/dev.raiget.agentsdeck-extras.plist"
echo "== Agents Panel =="
if [ ! -x "/Applications/agents deck.app/Contents/MacOS/agentctl" ]; then
  echo "Falta o agents deck. Instale antes:"
  echo "  https://github.com/brushknight/agents-deck/releases"
  echo "abra ele uma vez e rode de novo este instalador."
  read -r -p "Enter pra sair"; exit 1
fi
PY=""
for p in /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3; do
  if [ -x "$p" ] && "$p" -c 'import sys; assert sys.version_info >= (3, 9)' 2>/dev/null; then PY="$p"; break; fi
done
if [ -z "$PY" ]; then
  echo "Falta o Python 3 (3.9+). Rode: xcode-select --install   (ou: brew install python)"
  read -r -p "Enter pra sair"; exit 1
fi
echo "python: $PY"
mkdir -p "$HOME/Applications" "$SUP" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
rm -rf "$APP"
cp -R "$DIR/Agents Panel.app" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
cp "$APP/Contents/Resources/deck-extras.py" "$SUP/deck-extras.py"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>dev.raiget.agentsdeck-extras</string>
  <key>ProgramArguments</key>
  <array><string>$PY</string><string>-I</string><string>$SUP/deck-extras.py</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/agentsdeck-extras.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/agentsdeck-extras.log</string>
</dict>
</plist>
PL
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
SOCK="$HOME/.local/share/agents-terminal/extras.sock"
for i in $(seq 1 20); do [ -S "$SOCK" ] && break; sleep 0.5; done
if [ -S "$SOCK" ]; then echo "serviço deck-extras: rodando"; else echo "serviço deck-extras não subiu: veja ~/Library/Logs/agentsdeck-extras.log"; fi
tail -3 "$HOME/Library/Logs/agentsdeck-extras.log" 2>/dev/null || true
open "$APP"
echo
echo "Pronto. O Agents Panel está em ~/Applications (abre em tela cheia; Esc sai, ⌘Q fecha)."
read -r -p "Enter pra fechar"
