#!/usr/bin/env bash
# Installs Kids Time Tracker and registers a LaunchAgent for the current user.
# Run while logged in as the kids' shared account.
set -euo pipefail

LABEL="com.family.KidsTimeTracker"
APP_NAME="Kids Time Tracker.app"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "NOTE: run this while logged in as the kids' shared account (the agent is installed for the current user: $(id -un))."

# In a source checkout, never install a build that is older than the code.
if [ -d "$HERE/Sources" ]; then
  BUILT="$HERE/build/$APP_NAME/Contents/MacOS/KidsTimeTracker"
  if [ ! -f "$BUILT" ] || [ -n "$(find "$HERE/Sources" "$HERE/Resources" "$HERE/build.sh" -type f -newer "$BUILT")" ]; then
    echo "The build is missing or older than the code; building first."
    "$HERE/build.sh"
  fi
fi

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

version() { /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$1/Contents/Info.plist" 2>/dev/null || echo none; }
echo "Installed version: $(version "$DEST"). Installing: $(version "$SRC")."

# The PIN, kids and limits live here, outside the app. Installing never writes to config.json;
# the backup is only a safety net.
DATA="$HOME/Library/Application Support/KidsTimeTracker"
if [ -f "$DATA/config.json" ]; then
  cp -p "$DATA/config.json" "$DATA/config.backup.json"
fi

# Stop every running copy before replacing the app, including one that was opened by hand:
# a new copy quits at once if it finds an old one still running.
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
running() { pgrep -U "$(id -u)" -x KidsTimeTracker >/dev/null; }
pkill -U "$(id -u)" -x KidsTimeTracker 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do running || break; sleep 0.5; done
if running; then
  echo "The old copy won't quit. Log out and back in, then run this again." >&2
  exit 1
fi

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

# launchd can need a moment to forget the old agent, so try a few times.
started=""
for _ in 1 2 3 4 5; do
  if launchctl bootstrap "gui/$(id -u)" "$PLIST" 2>/dev/null; then started=1; break; fi
  sleep 1
done
if [ -z "$started" ]; then
  echo "Installed, but it could not be started. Log out and back in to start it." >&2
  exit 1
fi

if [ -f "$DATA/config.backup.json" ]; then
  if cmp -s "$DATA/config.json" "$DATA/config.backup.json"; then
    echo "Your PIN, kids and limits are unchanged."
  else
    echo "WARNING: config.json changed during the install. The copy from before is $DATA/config.backup.json" >&2
  fi
fi

echo "Installed and started version $(version "$DEST"). It will launch automatically at every login for user '$(id -un)'."
