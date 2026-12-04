#!/bin/bash
set -euo pipefail

root_dir="$(cd "$(dirname "$0")/.." && pwd)"
build_dir="${DRUMSOUP_BUILD_DIR:-${root_dir}/build}"
dist_dir="${DRUMSOUP_DIST_DIR:-${root_dir}/dist}"
mode="${1:---release}"
variant="${2:---au}"

usage() {
    echo "Usage: $(basename "$0") [--release|--local] [--au|--vst3]" >&2
    echo "Release builds require DRUMSOUP_APPLICATION_IDENTITY, DRUMSOUP_INSTALLER_IDENTITY, and DRUMSOUP_NOTARY_PROFILE." >&2
}

if (( $# > 2 )); then
    usage
    exit 2
fi
case "$mode" in
    --release)
        if [[ "${DRUMSOUP_APPLICATION_IDENTITY:-}" != "Developer ID Application: "* ||
              "${DRUMSOUP_INSTALLER_IDENTITY:-}" != "Developer ID Installer: "* ||
              -z "${DRUMSOUP_NOTARY_PROFILE:-}" ]]; then
            usage
            exit 2
        fi
        artifact_suffix="macOS"
        ;;
    --local) artifact_suffix="macOS-local" ;;
    --help|-h) usage; exit 0 ;;
    *) usage; exit 2 ;;
esac

mkdir -p "$build_dir" "$dist_dir"
build_dir="$(cd "$build_dir" && pwd)"
dist_dir="$(cd "$dist_dir" && pwd)"
staging="$(mktemp -d "${dist_dir}/.drumsoup-installer.XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT

app_relative="Applications/DrumSoup.app"
au_relative="${app_relative}/Contents/PlugIns/DrumSoupAU.appex"
vst3_relative="Library/Audio/Plug-Ins/VST3/DrumSoup.vst3"
mkdir -p "${staging}/payload" "${staging}/resources"

case "$variant" in
    --au)
        artifact_base="DrumSoup-Impact"
        package_id="com.drumsoup.impact.pkg"
        distribution="Distribution.xml"
        resources=(welcome.html conclusion.html icon.png)
        mkdir -p "${staging}/payload/Applications" "${staging}/scripts"
        echo "Building DrumSoup App and AUv3 for Apple Silicon and Intel..." >&2
        xcodebuild \
            -project "${root_dir}/DrumSoup.xcodeproj" \
            -scheme DrumSoup \
            -configuration Release \
            -destination 'generic/platform=macOS' \
            -derivedDataPath "$build_dir" \
            'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO ENABLE_HARDENED_RUNTIME=YES \
            build >&2
        ditto "${build_dir}/Build/Products/Release/DrumSoup.app" "${staging}/payload/${app_relative}"
        bundles=("${staging}/payload/${au_relative}" "${staging}/payload/${app_relative}")
        entitlements=("${root_dir}/DrumSoupAU/DrumSoupAU.entitlements" "${root_dir}/DrumSoupApp/DrumSoupApp.entitlements")
        cp "${root_dir}/Installer/postinstall" "${staging}/scripts/postinstall"
        chmod +x "${staging}/scripts/postinstall"
        script_options=(--scripts "${staging}/scripts")
        ;;
    --vst3)
        artifact_base="DrumSoup-Impact-VST3"
        package_id="com.drumsoup.impact.vst3.pkg"
        distribution="VST3Distribution.xml"
        resources=(vst3-welcome.html icon.png)
        echo "Building DrumSoup VST3 for Apple Silicon and Intel..." >&2
        vst3_build_dir="${DRUMSOUP_VST3_BUILD_DIR:-${build_dir}/vst3}"
        sdk_option=()
        if [[ -n "${DRUMSOUP_VST3_SDK_ROOT:-}" ]]; then
            sdk_option=("-DDRUMSOUP_VST3_SDK_ROOT=${DRUMSOUP_VST3_SDK_ROOT}")
        fi
        cmake -S "$root_dir" -B "$vst3_build_dir" -G Xcode \
            '-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64' -DDRUMSOUP_BUILD_VST3=ON \
            -DSMTG_RUN_VST_VALIDATOR=ON \
            ${sdk_option[@]+"${sdk_option[@]}"} >&2
        cmake --build "$vst3_build_dir" --config Release --target DrumSoupVST3 >&2
        mkdir -p "${staging}/payload/${vst3_relative%/*}"
        ditto "${vst3_build_dir}/VST3/Release/DrumSoup.vst3" "${staging}/payload/${vst3_relative}"
        bundles=("${staging}/payload/${vst3_relative}")
        entitlements=("")
        script_options=()
        ;;
    *) usage; exit 2 ;;
esac

version="$(plutil -extract CFBundleShortVersionString raw "${bundles[0]}/Contents/Info.plist")"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "Expected a numeric release version." >&2
    exit 1
fi

sign_options=()
if [[ "$mode" == --release ]]; then
    sign_options=(--sign "$DRUMSOUP_INSTALLER_IDENTITY")
fi

for index in "${!bundles[@]}"; do
    bundle="${bundles[index]}"
    bundle_version="$(plutil -extract CFBundleShortVersionString raw "${bundle}/Contents/Info.plist")"
    executable="$(plutil -extract CFBundleExecutable raw "${bundle}/Contents/Info.plist")"
    if [[ "$bundle_version" != "$version" ]]; then
        echo "Version mismatch in ${bundle##*/}." >&2
        exit 1
    fi
    architectures=" $(lipo -archs "${bundle}/Contents/MacOS/${executable}") "
    if [[ "$architectures" != *" arm64 "* || "$architectures" != *" x86_64 "* ]]; then
        echo "Missing required architecture in ${bundle##*/}." >&2
        exit 1
    fi
    if [[ "$mode" == --release ]]; then
        entitlement_options=()
        if [[ -n "${entitlements[index]}" ]]; then
            entitlement_options=(--entitlements "${entitlements[index]}")
        fi
        codesign --force --timestamp --options runtime \
            --sign "$DRUMSOUP_APPLICATION_IDENTITY" \
            ${entitlement_options[@]+"${entitlement_options[@]}"} "$bundle"
    elif [[ "$variant" == --vst3 ]]; then
        codesign --force --sign - --timestamp=none --options runtime "$bundle"
    fi
    codesign --verify --strict --deep "$bundle"
done

for resource in "${resources[@]}"; do
    cp "${root_dir}/Installer/${resource}" "${staging}/resources/"
done
cp "${root_dir}/LICENSE" "${staging}/resources/LICENSE"
sed "s/@VERSION@/${version}/g" "${root_dir}/Installer/${distribution}" > "${staging}/Distribution.xml"

pkgbuild --analyze --root "${staging}/payload" "${staging}/components.plist" >&2
plutil -replace 0.BundleIsRelocatable -bool NO "${staging}/components.plist"
plutil -replace 0.BundleHasStrictIdentifier -bool YES "${staging}/components.plist"
pkgbuild \
    --root "${staging}/payload" \
    --component-plist "${staging}/components.plist" \
    ${script_options[@]+"${script_options[@]}"} \
    --identifier "$package_id" \
    --version "$version" \
    --install-location / \
    "${staging}/DrumSoup-Impact-Component.pkg" >&2

artifact_name="${artifact_base}-${version}-${artifact_suffix}.pkg"
package="${staging}/${artifact_name}"
productbuild \
    --distribution "${staging}/Distribution.xml" \
    --resources "${staging}/resources" \
    --package-path "$staging" \
    ${sign_options[@]+"${sign_options[@]}"} \
    "$package" >&2

if [[ "$mode" == --release ]]; then
    pkgutil --check-signature "$package" >&2
    echo "Submitting the signed installer to Apple..." >&2
    notary_result="${staging}/notary-result.json"
    if ! xcrun notarytool submit "$package" \
        --keychain-profile "$DRUMSOUP_NOTARY_PROFILE" \
        --wait --output-format json > "$notary_result"; then
        cat "$notary_result" >&2
        exit 1
    fi
    if [[ "$(plutil -extract status raw "$notary_result")" != Accepted ]]; then
        cat "$notary_result" >&2
        exit 1
    fi
    xcrun stapler staple "$package" >&2
    xcrun stapler validate "$package" >&2
    spctl --assess --type install "$package" >&2
else
    echo "Built an unsigned installer for local development." >&2
fi

mv -f "$package" "${dist_dir}/${artifact_name}"
printf '%s\n' "${dist_dir}/${artifact_name}"
