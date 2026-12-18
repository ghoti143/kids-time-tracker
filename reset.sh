#!/usr/bin/env bash
# "Forgot PIN" reset: deletes config.json (PIN + kids list), keeps usage.json.
set -euo pipefail

LABEL="com.family.KidsTimeTracker"
CONFIG="$HOME/Library/Application Support/KidsTimeTracker/config.json"

if [ -f "$CONFIG" ]; then
  rm -f "$CONFIG"
  echo "Deleted $CONFIG (usage.json was kept)."
else
  echo "No config.json found; nothing to delete."
fi

launchctl kickstart -k "gui/$(id -u)/$LABEL" 2>/dev/null || echo "Agent not running (or not installed); it will use the new state on next launch."

echo "On next launch the app will ask you to create a new PIN, and the kids will need to be re-added."
