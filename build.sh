#!/usr/bin/env bash
# Builds a universal (arm64 + x86_64) KidsTimeTracker.app and dist/KidsTimeTracker.zip
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC_DIR="${SRC_DIR:-$ROOT/Sources/KidsTimeTracker}"
BUILD="$ROOT/build"
DIST="$ROOT/dist"
APP_NAME="Kids Time Tracker"
APP="$BUILD/$APP_NAME.app"
EXE="KidsTimeTracker"
TARGET_OS="13.0"

shopt -s nullglob
SOURCES=("$SRC_DIR"/*.swift)
if [ ${#SOURCES[@]} -eq 0 ]; then
  echo "No .swift files found in $SRC_DIR" >&2
  exit 1
fi

rm -rf "$BUILD" "$DIST"
mkdir -p "$BUILD/arm64" "$BUILD/x86_64" "$DIST"

# Pick an SDK that can actually compile SwiftUI. Some Command Line Tools releases ship
# an SDK whose SwiftUI macro plugin (@State) is missing; fall back to older SDKs then.
# Override with SDK=/path/to/MacOSX.sdk ./build.sh
if [ -z "${SDK:-}" ]; then
  PROBE="$BUILD/probe.swift"
  printf 'import SwiftUI\nstruct P: View { @State var x = 0; var body: some View { Text("\\(x)") } }\n' > "$PROBE"
  CANDIDATES=("$(xcrun --show-sdk-path)")
  SDK_ROOT="$(dirname "${CANDIDATES[0]}")"
  while IFS= read -r s; do CANDIDATES+=("$s"); done < <(ls -d "$SDK_ROOT"/MacOSX[0-9]*.sdk 2>/dev/null | sort -V -r)
  for s in "${CANDIDATES[@]}"; do
    if xcrun swiftc -typecheck -sdk "$s" -target "arm64-apple-macos$TARGET_OS" "$PROBE" >/dev/null 2>&1; then
      SDK="$s"; break
    fi
  done
  rm -f "$PROBE"
  [ -n "${SDK:-}" ] || { echo "No installed SDK can compile SwiftUI; install/update Xcode Command Line Tools" >&2; exit 1; }
fi
echo "==> Using SDK: $SDK"

for ARCH in arm64 x86_64; do
  echo "==> Compiling $ARCH"
  xcrun swiftc -O -swift-version 5 -sdk "$SDK" \
    -target "$ARCH-apple-macos$TARGET_OS" \
    -module-name KidsTimeTracker \
    "${SOURCES[@]}" \
    -o "$BUILD/$ARCH/$EXE"
done

echo "==> Creating universal binary"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$BUILD/arm64/$EXE" "$BUILD/x86_64/$EXE" -output "$APP/Contents/MacOS/$EXE"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -d "$ROOT/Resources" ]; then
  find "$ROOT/Resources" -mindepth 1 -maxdepth 1 ! -name Info.plist -exec cp -R {} "$APP/Contents/Resources/" \;
fi

echo "==> Ad-hoc signing"
codesign --force --deep --sign - "$APP"

echo "==> Packaging"
STAGE="$BUILD/stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/$APP_NAME.app"
for f in install.sh uninstall.sh reset.sh README.md; do
  if [ -f "$ROOT/$f" ]; then cp "$ROOT/$f" "$STAGE/$f"; else echo "warning: $f missing" >&2; fi
done
chmod +x "$STAGE"/*.sh 2>/dev/null || true
# ditto keeps the exec bits; zip contains the staging folder contents under KidsTimeTracker/
mv "$STAGE" "$BUILD/KidsTimeTracker"
ditto -c -k --keepParent --norsrc --noextattr --noacl "$BUILD/KidsTimeTracker" "$DIST/KidsTimeTracker.zip"

echo
echo "App:  $APP"
echo "Zip:  $DIST/KidsTimeTracker.zip"
lipo -info "$APP/Contents/MacOS/$EXE"
