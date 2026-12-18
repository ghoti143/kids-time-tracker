#!/usr/bin/env bash
# Installs Kids Time Tracker and registers a LaunchAgent for the current user.
# Run while logged in as the kids' shared account.
set -euo pipefail

LABEL="com.family.KidsTimeTracker"
APP_NAME="Kids Time Tracker.app"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "NOTE: run this while logged in as the kids' shared account (the agent is installed for the current user: $(id -un))."

SRC=""
for c in "$HERE/$APP_NAME" "$HERE/build/$APP_NAME"; do
  if [ -d "$c" ]; then SRC="$c"; break; fi
done
if [ -z "$SRC" ]; then
  echo "Could not find '$APP_NAME' next to this script or in build/. Run ./build.sh first." >&2
  exit 1
fi

if [ -d /Applications ] && [ -w /Applications ]; then
  DEST_DIR="/Applications"; SUDO=""
elif sudo -n true 2>/dev/null || { [ -t 0 ] && echo "/Applications not writable; trying sudo..." && sudo -v; }; then
  DEST_DIR="/Applications"; SUDO="sudo"
else
  DEST_DIR="$HOME/Applications"; SUDO=""
  mkdir -p "$DEST_DIR"
fi
DEST="$DEST_DIR/$APP_NAME"

# Stop any running agent before replacing the app (idempotent upgrade)
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true

# Remove copies in the other location so only one remains
for d in /Applications "$HOME/Applications"; do
  if [ "$d" != "$DEST_DIR" ] && [ -d "$d/$APP_NAME" ]; then
    if [ -w "$d" ]; then rm -rf "$d/$APP_NAME"; else sudo rm -rf "$d/$APP_NAME" || true; fi
  fi
done

echo "Installing to $DEST"
$SUDO rm -rf "$DEST"
$SUDO ditto "$SRC" "$DEST"
$SUDO xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true

EXE="$DEST/Contents/MacOS/KidsTimeTracker"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$LABEL</string>
	<key>ProgramArguments</key>
	<array>
		<string>$EXE</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<dict>
		<key>SuccessfulExit</key>
		<false/>
	</dict>
	<key>ProcessType</key>
	<string>Interactive</string>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
</dict>
</plist>
PLIST_EOF
plutil -lint "$PLIST" >/dev/null

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

echo "Installed and started. It will launch automatically at every login for user '$(id -un)'."
