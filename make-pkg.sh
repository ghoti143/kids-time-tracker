#!/usr/bin/env bash
# Builds dist/KidsTimeTracker-<version>.pkg: a double-clickable installer that works on
# both Intel and Apple Silicon Macs (macOS 13+). Run ./build.sh first (or this runs it).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="Kids Time Tracker.app"
APP="$ROOT/build/$APP_NAME"
IDENT="com.family.KidsTimeTracker"
VERSION="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$ROOT/Resources/Info.plist")}"
WORK="$ROOT/build/pkg"
OUT="$ROOT/dist/KidsTimeTracker-$VERSION.pkg"

[ -d "$APP" ] || "$ROOT/build.sh"

rm -rf "$WORK"
mkdir -p "$WORK/root/Applications" "$ROOT/dist"
ditto "$APP" "$WORK/root/Applications/$APP_NAME"

# Always install to /Applications; never "relocate" onto some other copy of the app.
pkgbuild --analyze --root "$WORK/root" "$WORK/component.plist" >/dev/null
/usr/libexec/PlistBuddy -c "Delete :0:BundleIsRelocatable" "$WORK/component.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :0:BundleIsRelocatable bool false" "$WORK/component.plist"

pkgbuild --root "$WORK/root" \
  --component-plist "$WORK/component.plist" \
  --scripts "$ROOT/packaging/scripts" \
  --identifier "$IDENT" \
  --version "$VERSION" \
  --install-location / \
  "$WORK/component.pkg"

cat > "$WORK/distribution.xml" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Kids Time Tracker $VERSION</title>
    <welcome file="welcome.html" mime-type="text/html"/>
    <conclusion file="conclusion.html" mime-type="text/html"/>
    <options customize="never" require-scripts="true" hostArchitectures="x86_64,arm64"/>
    <domains enable_localSystem="true"/>
    <volume-check>
        <allowed-os-versions><os-version min="13.0"/></allowed-os-versions>
    </volume-check>
    <choices-outline><line choice="default"><line choice="$IDENT"/></line></choices-outline>
    <choice id="default"/>
    <choice id="$IDENT" visible="false"><pkg-ref id="$IDENT"/></choice>
    <pkg-ref id="$IDENT" version="$VERSION" onConclusion="none">component.pkg</pkg-ref>
</installer-gui-script>
EOF

productbuild --distribution "$WORK/distribution.xml" \
  --resources "$ROOT/packaging/resources" \
  --package-path "$WORK" \
  "$OUT"

echo "Installer: $OUT"
