#!/bin/bash
# Builds dist/KeyPilot-<version>.pkg from dist/KeyPilot.app.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/KeyPilot.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$ROOT/Info.plist")
OUTPUT="$ROOT/dist/KeyPilot-$VERSION.pkg"

if [ ! -x "$APP/Contents/MacOS/KeyPilot" ]; then
    "$ROOT/Scripts/build-app.sh"
fi

WORK=$(mktemp -d /tmp/keypilot-pkg.XXXXXX)
trap 'rm -rf "$WORK"' EXIT
STAGE="$WORK/root"
COMPONENT="$WORK/component.pkg"
EXPANDED="$WORK/expanded"

mkdir -p "$STAGE/Applications"
ditto "$APP" "$STAGE/Applications/KeyPilot.app"
xattr -cr "$STAGE/Applications/KeyPilot.app"
find "$STAGE" -name '._*' -delete

pkgbuild \
    --root "$STAGE" \
    --identifier local.tgs.keypilot.pkg \
    --version "$VERSION" \
    --scripts "$ROOT/Packaging/scripts" \
    --install-location / \
    --ownership recommended \
    "$COMPONENT"

# Bundle relocation would let Installer move the app to a stale copy with the
# same bundle identifier. Strip it so the payload always lands in /Applications.
pkgutil --expand "$COMPONENT" "$EXPANDED"
/usr/bin/python3 "$ROOT/Scripts/strip-relocate.py" "$EXPANDED/PackageInfo"
pkgutil --flatten "$EXPANDED" "$OUTPUT"

echo "Built: $OUTPUT"
