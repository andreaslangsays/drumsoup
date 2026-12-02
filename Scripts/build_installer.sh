#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="0.1.0"
BUILD_DIR="${ROOT_DIR}/build"
DIST_DIR="${ROOT_DIR}/dist"
STAGE_ROOT="${BUILD_DIR}/pkg_root"
SCRIPTS_STAGE="${BUILD_DIR}/pkg_scripts"
COMPONENT_PKG="${BUILD_DIR}/DrumSoup-Impact-Component.pkg"
FINAL_PKG="${DIST_DIR}/DrumSoup-Impact-${VERSION}-macOS.pkg"

echo "==> 1/4 Building DrumSoup Impact v${VERSION} (Release)..."
python3 "${ROOT_DIR}/Scripts/generate_xcodeproj.py"
xcodebuild \
    -project "${ROOT_DIR}/DrumSoup.xcodeproj" \
    -scheme DrumSoup \
    -configuration Release \
    -derivedDataPath "${BUILD_DIR}" \
    ONLY_ACTIVE_ARCH=YES \
    build

APP_SRC="${BUILD_DIR}/Build/Products/Release/DrumSoup.app"
if [ ! -d "${APP_SRC}" ]; then
    echo "ERROR: ${APP_SRC} not found!"
    exit 1
fi

echo "==> 2/4 Staging payload & postinstall script..."
rm -rf "${STAGE_ROOT}" "${SCRIPTS_STAGE}" "${COMPONENT_PKG}"
mkdir -p "${STAGE_ROOT}/Applications" "${SCRIPTS_STAGE}" "${DIST_DIR}"
ditto "${APP_SRC}" "${STAGE_ROOT}/Applications/DrumSoup.app"
cp "${ROOT_DIR}/Installer/postinstall" "${SCRIPTS_STAGE}/postinstall"
chmod +x "${SCRIPTS_STAGE}/postinstall"

echo "==> 3/4 Building component package..."
pkgbuild \
    --root "${STAGE_ROOT}" \
    --scripts "${SCRIPTS_STAGE}" \
    --identifier "com.drumsoup.impact.pkg" \
    --version "${VERSION}" \
    --install-location "/" \
    "${COMPONENT_PKG}"

echo "==> 4/4 Building product installer (${FINAL_PKG})..."
productbuild \
    --distribution "${ROOT_DIR}/Installer/Distribution.xml" \
    --resources "${ROOT_DIR}/Installer" \
    --package-path "${BUILD_DIR}" \
    "${FINAL_PKG}"

echo ""
echo "✅ Installer created successfully:"
echo "   ${FINAL_PKG}"
echo ""
echo "Double-click the .pkg (or run: sudo installer -pkg \"${FINAL_PKG}\" -target /)"
echo "to install DrumSoup.app and register the DrumSoup Impact AUv3 Instrument!"
