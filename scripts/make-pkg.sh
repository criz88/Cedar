#!/usr/bin/env bash
# Build the installer package: build/Cedar-<version>.pkg.
# It installs Cedar.app into the user's ~/Library/Input Methods (no administrator password),
# registers the input sources without enabling them, and ends by explaining how to add Cedar
# in System Settings. Unsigned: sign with productsign before distributing.
# Usage: scripts/make-pkg.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
version="$(awk '/MARKETING_VERSION:/ {print $2}' project.yml)"
identifier="app.cedar.inputmethod.Cedar.pkg"
work="build/pkg"

"$root/scripts/fetch-engine.sh"
xcodegen generate --quiet
xcodebuild -project Cedar.xcodeproj -scheme Cedar -configuration Release \
  -derivedDataPath build/DerivedData build -quiet

rm -rf "$work"
mkdir -p "$work/root"
ditto "build/DerivedData/Build/Products/Release/Cedar.app" "$work/root/Cedar.app"

# Install exactly where we say, even if another copy of the bundle exists elsewhere.
pkgbuild --analyze --root "$work/root" "$work/components.plist" >/dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$work/components.plist"

pkgbuild --root "$work/root" --component-plist "$work/components.plist" \
  --install-location "/Library/Input Methods" --scripts scripts/pkg/scripts \
  --identifier "$identifier" --version "$version" "$work/component.pkg" >/dev/null 2>&1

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
    <pkg-ref id="$identifier" version="$version" onConclusion="none">Cedar.pkg</pkg-ref>
</installer-gui-script>
XML

productbuild --distribution "$work/distribution.xml" --resources scripts/pkg/resources \
  --package-path "$work" "build/Cedar-$version.pkg" >/dev/null
echo "Built build/Cedar-$version.pkg"
