#!/usr/bin/env bash
# Packages build/OptimusDiff.app (from build-app.sh) into build/OptimusDiff-<VERSION>.dmg,
# with an Applications shortcut to drag the app onto.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.0.0}"
APP="build/OptimusDiff.app"
DMG="build/OptimusDiff-$VERSION.dmg"
[ -d "$APP" ] || { echo "build-dmg: $APP not found; run scripts/build-app.sh first" >&2; exit 1; }

STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG"
hdiutil create -volname "OptimusDiff $VERSION" -srcfolder "$STAGING" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
echo "Built $DMG"
