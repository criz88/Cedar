#!/usr/bin/env bash
# Build the installer package: build/Yuanpin-<version>.pkg.
# It installs Yuanpin.app into the user's ~/Library/Input Methods (no administrator password),
# registers the input sources without enabling them, and ends by explaining how to add Yuanpin
# in System Settings. Unsigned: sign with productsign before distributing.
# Usage: scripts/make-pkg.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
version="$(awk '/MARKETING_VERSION:/ {print $2}' project.yml)"
identifier="app.yuanpin.inputmethod.Yuanpin.pkg"
work="build/pkg"

"$root/scripts/fetch-engine.sh"
xcodegen generate --quiet
xcodebuild -project Yuanpin.xcodeproj -scheme Yuanpin -configuration Release \
  -derivedDataPath build/DerivedData build -quiet

rm -rf "$work"
mkdir -p "$work/root"
ditto "build/DerivedData/Build/Products/Release/Yuanpin.app" "$work/root/Yuanpin.app"

# Install exactly where we say, even if another copy of the bundle exists elsewhere.
pkgbuild --analyze --root "$work/root" "$work/components.plist" >/dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$work/components.plist"

pkgbuild --root "$work/root" --component-plist "$work/components.plist" \
  --install-location "/Library/Input Methods" --scripts scripts/pkg/scripts \
  --identifier "$identifier" --version "$version" "$work/component.pkg" >/dev/null 2>&1

# pkgbuild always asks for root; a home-folder install should not ask for an administrator.
pkgutil --expand "$work/component.pkg" "$work/component"
sed -i '' 's/auth="root"/auth="none"/' "$work/component/PackageInfo"
pkgutil --flatten "$work/component" "$work/Yuanpin.pkg"

cat > "$work/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Yuanpin</title>
    <conclusion file="conclusion.html" mime-type="text/html"/>
    <domains enable_anywhere="false" enable_currentUserHome="true" enable_localSystem="false"/>
    <options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
    <choices-outline><line choice="yuanpin"/></choices-outline>
    <choice id="yuanpin" visible="false"><pkg-ref id="$identifier"/></choice>
    <pkg-ref id="$identifier" version="$version" onConclusion="none">Yuanpin.pkg</pkg-ref>
</installer-gui-script>
XML

productbuild --distribution "$work/distribution.xml" --resources scripts/pkg/resources \
  --package-path "$work" "build/Yuanpin-$version.pkg" >/dev/null
echo "Built build/Yuanpin-$version.pkg"
