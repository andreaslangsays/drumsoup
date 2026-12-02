#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="${ROOT_DIR}/build"
APP_SRC="${BUILD_DIR}/Build/Products/Release/DrumSoup.app"
APP_DST="/Applications/DrumSoup.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

echo "==> Building DrumSoup Impact (Release)..."
python3 "${ROOT_DIR}/Scripts/generate_xcodeproj.py"
xcodebuild \
    -project "${ROOT_DIR}/DrumSoup.xcodeproj" \
    -scheme DrumSoup \
    -configuration Release \
    -derivedDataPath "${BUILD_DIR}" \
    ONLY_ACTIVE_ARCH=YES \
    build

echo "==> Installing to ${APP_DST}..."
killall DrumSoup >/dev/null 2>&1 || true
rm -rf "${APP_DST}"
ditto "${APP_SRC}" "${APP_DST}"

echo "==> Registering AUv3 Instrument Extension..."
# Unregister any stale build-folder registrations so macOS uses /Applications/DrumSoup.app
pluginkit -r "${BUILD_DIR}/Build/Products/Debug/DrumSoup.app/Contents/PlugIns/DrumSoupAU.appex" >/dev/null 2>&1 || true
pluginkit -r "${BUILD_DIR}/Build/Products/Release/DrumSoup.app/Contents/PlugIns/DrumSoupAU.appex" >/dev/null 2>&1 || true
"${LSREGISTER}" -f -R -trusted "${APP_DST}"
pluginkit -a "${APP_DST}/Contents/PlugIns/DrumSoupAU.appex"
sleep 1

echo "==> Validating AUv3 with Apple auval..."
auval -v aumu drsp DrSp | tail -n 12

echo ""
echo "✅ DrumSoup Impact installed in ${APP_DST} and AUv3 validated!"
