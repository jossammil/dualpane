#!/bin/bash
# Builds an unsigned Release DualPane.ipa for LiveContainer, SideStore or AltStore.
# Usage: [VERSION=1.2.0] [BUILD=12] [COMMIT=<sha>] [CHANNEL=nightly|stable] scripts/package-ipa.sh [output-dir]
set -euo pipefail

cd "$(dirname "$0")/.."
OUT="${1:-dist}"
DERIVED="build/device"

# Values from CI replace the project's own; a plain local run is a "dev" build.
OVERRIDES=()
[ -n "${VERSION:-}" ] && OVERRIDES+=("MARKETING_VERSION=$VERSION")
[ -n "${BUILD:-}" ] && OVERRIDES+=("CURRENT_PROJECT_VERSION=$BUILD")
[ -n "${COMMIT:-}" ] && OVERRIDES+=("DUALPANE_COMMIT=$COMMIT")
[ -n "${CHANNEL:-}" ] && OVERRIDES+=("DUALPANE_CHANNEL=$CHANNEL")

rm -rf "$DERIVED/Build/Products"
xcodebuild -quiet \
  -project DualPane.xcodeproj \
  -scheme DualPane \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  ${OVERRIDES[@]+"${OVERRIDES[@]}"} \
  build

APP="$DERIVED/Build/Products/Release-iphoneos/DualPane.app"
[ -d "$APP" ] || { echo "Build output not found at $APP"; exit 1; }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/Payload" "$OUT"
cp -R "$APP" "$STAGE/Payload/"
(cd "$STAGE" && zip -qry DualPane.ipa Payload)
unzip -tq "$STAGE/DualPane.ipa"
mv -f "$STAGE/DualPane.ipa" "$OUT/DualPane.ipa"

echo "Built $OUT/DualPane.ipa ($(du -h "$OUT/DualPane.ipa" | cut -f1))"
