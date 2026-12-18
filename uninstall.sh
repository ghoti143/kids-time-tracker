#!/usr/bin/env bash
# Removes Kids Time Tracker and its LaunchAgent.
set -euo pipefail

LABEL="com.family.KidsTimeTracker"
APP_NAME="Kids Time Tracker.app"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DATA="$HOME/Library/Application Support/KidsTimeTracker"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$PLIST"

for d in /Applications "$HOME/Applications"; do
  if [ -d "$d/$APP_NAME" ]; then
    echo "Removing $d/$APP_NAME"
    if [ -w "$d" ]; then rm -rf "$d/$APP_NAME"; else sudo rm -rf "$d/$APP_NAME"; fi
  fi
done

if [ -d "$DATA" ]; then
  read -r -p "Also delete saved data (PIN config and usage) in $DATA? [y/N] " ans || ans=""
  case "$ans" in
    y|Y|yes|YES) rm -rf "$DATA"; echo "Data deleted." ;;
    *) echo "Data kept." ;;
  esac
fi
echo "Uninstalled."
