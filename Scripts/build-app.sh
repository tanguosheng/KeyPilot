#!/bin/bash
# Builds a universal (Intel + Apple Silicon) KeyPilot.app in dist/.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
APP="$ROOT/dist/KeyPilot.app"
SOURCES=$(find "$ROOT/Sources/KeyPilot" -name "*.swift" | sort)
DEPLOYMENT_TARGET="12.0"

rm -rf "$BUILD" "$APP"
mkdir -p "$BUILD/x86_64" "$BUILD/arm64" \
         "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "Compiling x86_64..."
X86_64_FLAGS=(-O)
SWIFT_LIB_DIR="$(dirname "$(xcrun --find swiftc)")/../lib/swift/macosx"
if ! lipo -archs "$SWIFT_LIB_DIR/libswiftCompatibility56.a" 2>/dev/null | grep -qw x86_64; then
    # CommandLineTools on Apple Silicon ships arm64-only compatibility libraries.
    # KeyPilot doesn't use Swift concurrency, so skip these shims for x86_64.
    X86_64_FLAGS+=(-disable-autolinking-runtime-compatibility)
fi
xcrun --sdk macosx swiftc "${X86_64_FLAGS[@]}" \
    -target "x86_64-apple-macos${DEPLOYMENT_TARGET}" \
    -o "$BUILD/x86_64/KeyPilot" $SOURCES

echo "Compiling arm64..."
xcrun --sdk macosx swiftc -O \
    -target "arm64-apple-macos${DEPLOYMENT_TARGET}" \
    -o "$BUILD/arm64/KeyPilot" $SOURCES

lipo -create "$BUILD/x86_64/KeyPilot" \
             "$BUILD/arm64/KeyPilot" \
             -output "$APP/Contents/MacOS/KeyPilot"
chmod 755 "$APP/Contents/MacOS/KeyPilot"

cp "$ROOT/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
xattr -cr "$APP"

# Ad-hoc signature. Rebuilding changes the cdhash, so Accessibility permission
# must be approved again after every build.
codesign --force --deep --sign - "$APP"

echo "Built: $APP"