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
    rm -rf "$d/$APP_NAME" 2>/dev/null || sudo rm -rf "$d/$APP_NAME"
  fi
done
# Forget the .pkg installer receipt, if it was installed that way.
if pkgutil --pkg-info "$LABEL" >/dev/null 2>&1; then
  sudo pkgutil --forget "$LABEL" >/dev/null || true
fi

if [ -d "$DATA" ]; then
  read -r -p "Also delete saved data (PIN config and usage) in $DATA? [y/N] " ans || ans=""
  case "$ans" in
    y|Y|yes|YES) rm -rf "$DATA"; echo "Data deleted." ;;
    *) echo "Data kept." ;;
  esac
fi
echo "Uninstalled."
