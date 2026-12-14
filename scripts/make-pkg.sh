#!/usr/bin/env bash
# Build the installer package: build/Cedar-<version>.pkg.
# It installs Cedar.app into the user's ~/Library/Input Methods (no administrator password),
# registers the input sources without enabling them, and ends by explaining how to add Cedar
# in System Settings.
#
# Optional environment variables for release builds:
#   CEDAR_VERSION            Override MARKETING_VERSION (e.g. 0.1.0-alpha.1)
#   CEDAR_BUILD_NUMBER       Override CURRENT_PROJECT_VERSION (numeric, e.g. 42)
#   APP_SIGN_IDENTITY        Developer ID Application identity for codesigning Cedar.app
#   INSTALLER_SIGN_IDENTITY  Developer ID Installer identity for signing the .pkg
#
# Usage: scripts/make-pkg.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
version="${CEDAR_VERSION:-$(awk '/MARKETING_VERSION:/ {print $2}' project.yml)}"
build_number="${CEDAR_BUILD_NUMBER:-$(awk '/CURRENT_PROJECT_VERSION:/ {print $2}' project.yml)}"
# pkgbuild/productbuild expect numeric versions without pre-release suffixes (e.g. 0.1.0).
pkg_version="${version%%-*}"
identifier="app.cedar.inputmethod.Cedar.pkg"
work="build/pkg"

"$root/scripts/fetch-engine.sh"
xcodegen generate --quiet

xcode_args=(
  -project Cedar.xcodeproj
  -scheme Cedar
  -configuration Release
  -destination "generic/platform=macOS"
  -derivedDataPath build/DerivedData
  "MARKETING_VERSION=$version"
  "CURRENT_PROJECT_VERSION=$build_number"
)
if [[ -n "${APP_SIGN_IDENTITY:-}" ]]; then
  xcode_args+=(
    "CODE_SIGN_IDENTITY=$APP_SIGN_IDENTITY"
    "CODE_SIGN_STYLE=Manual"
    "ENABLE_HARDENED_RUNTIME=YES"
    "CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO"
    "OTHER_CODE_SIGN_FLAGS=--timestamp"
  )
fi

xcodebuild "${xcode_args[@]}" build -quiet

rm -rf "$work"
mkdir -p "$work/root"
ditto "build/DerivedData/Build/Products/Release/Cedar.app" "$work/root/Cedar.app"

archs="$(lipo -archs "$work/root/Cedar.app/Contents/MacOS/Cedar")"
for arch in arm64 x86_64; do
  if [[ " $archs " != *" $arch "* ]]; then
    echo "Cedar.app is not universal: missing $arch (has: $archs)" >&2
    exit 1
  fi
done

if [[ -n "${APP_SIGN_IDENTITY:-}" ]]; then
  codesign --verify --deep --strict --verbose=2 "$work/root/Cedar.app"
fi

# Install exactly where we say, even if another copy of the bundle exists elsewhere.
pkgbuild --analyze --root "$work/root" "$work/components.plist" >/dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$work/components.plist"

pkgbuild --root "$work/root" --component-plist "$work/components.plist" \
  --install-location "/Library/Input Methods" --scripts scripts/pkg/scripts \
  --identifier "$identifier" --version "$pkg_version" "$work/component.pkg" >/dev/null 2>&1

# pkgbuild always asks for root; a home-folder install should not ask for an administrator.
pkgutil --expand "$work/component.pkg" "$work/component"
sed -i '' 's/auth="root"/auth="none"/' "$work/component/PackageInfo"
pkgutil --flatten "$work/component" "$work/Cedar.pkg"

cat > "$work/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Cedar</title>
    <conclusion file="conclusion.html" mime-type="text/html"/>
    <domains enable_anywhere="false" enable_currentUserHome="true" enable_localSystem="false"/>
    <options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
    <choices-outline><line choice="cedar"/></choices-outline>
    <choice id="cedar" visible="false"><pkg-ref id="$identifier"/></choice>
    <pkg-ref id="$identifier" version="$pkg_version" onConclusion="none">Cedar.pkg</pkg-ref>
</installer-gui-script>
XML

product_args=(
  --distribution "$work/distribution.xml"
  --resources scripts/pkg/resources
  --package-path "$work"
)
if [[ -n "${INSTALLER_SIGN_IDENTITY:-}" ]]; then
  product_args+=(--sign "$INSTALLER_SIGN_IDENTITY" --timestamp)
fi

productbuild "${product_args[@]}" "build/Cedar-$version.pkg" >/dev/null

if [[ -n "${INSTALLER_SIGN_IDENTITY:-}" ]]; then
  pkgutil --check-signature "build/Cedar-$version.pkg"
fi

echo "Built build/Cedar-$version.pkg"
