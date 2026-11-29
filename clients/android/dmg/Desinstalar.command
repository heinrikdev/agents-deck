#!/bin/bash
PLIST="$HOME/Library/LaunchAgents/dev.raiget.agentsdeck-extras.plist"
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
rm -f "$PLIST"
rm -rf "$HOME/Library/Application Support/AgentsPanel" "$HOME/Applications/Agents Panel.app"
rm -f "$HOME/.local/share/agents-terminal/extras.sock"
echo "Agents Panel e o serviço deck-extras removidos (o agents deck continua instalado)."
read -r -p "Enter pra fechar"
