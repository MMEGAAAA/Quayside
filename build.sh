#!/bin/sh
# Builds build/Quayside.app. Needs Apple's Command Line Tools (xcode-select --install) or Xcode.
#   ./build.sh          build
#   ./build.sh test     build, then run the checks
#   ./build.sh run      build, then open the app
set -eu
cd "$(dirname "$0")"
OUT=build; APP="$OUT/Quayside.app"
ARCH=${ARCH:-$(uname -m)}
mkdir -p "$OUT/cache"

# Use the first SDK this compiler can read. After an update the newest one can be too new for it.
echo 'import SwiftUI
@available(macOS 26.0, *) func probe() -> some View { Text("").glassEffect(.regular, in: .capsule) }' > "$OUT/probe.swift"
SDK=
for candidate in "${SDKROOT:-}" "$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)" $(ls -dr /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.sdk 2>/dev/null || true); do
  [ -d "$candidate" ] || continue
  if xcrun swiftc -typecheck -sdk "$candidate" -target "$ARCH-apple-macosx14.0" -module-cache-path "$OUT/cache" "$OUT/probe.swift" 2>/dev/null; then SDK=$candidate; break; fi
done
rm -f "$OUT/probe.swift"
[ -n "$SDK" ] || { echo "No macOS 26 SDK works with this Swift compiler. Update the Command Line Tools or Xcode." >&2; exit 1; }
echo "Building with $(basename "$SDK") for $ARCH"

xcrun swiftc -O -wmo -swift-version 5 -sdk "$SDK" -target "$ARCH-apple-macosx14.0" -module-cache-path "$OUT/cache" -module-name Quayside -o "$OUT/Quayside" Sources/*.swift

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mv "$OUT/Quayside" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign "${SIGN_ID:--}" "$APP"
echo "Built $APP"

case "${1:-}" in
  test) "$APP/Contents/MacOS/Quayside" --self-test ;;
  run) open "$APP" ;;
esac
