#!/usr/bin/env bash
# Build Cedar and install it into ~/Library/Input Methods, then (re)register the input source.
# Usage: scripts/install.sh [Debug|Release]   (default Release)
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
config="${1:-Release}"
cd "$root"

"$root/scripts/fetch-engine.sh"
xcodegen generate --quiet
xcodebuild -project Cedar.xcodeproj -scheme Cedar -configuration "$config" \
  -derivedDataPath build/DerivedData build -quiet

src="build/DerivedData/Build/Products/$config/Cedar.app"
dest="$HOME/Library/Input Methods/Cedar.app"
mkdir -p "$HOME/Library/Input Methods"

# The running server keeps the old binary mapped; IMK relaunches it on the next keystroke.
pkill -x Cedar 2>/dev/null || true
rsync -a --delete "$src/" "$dest/"
"$dest/Contents/MacOS/Cedar" --prepare || true
swift scripts/input-source.swift register "$dest"
swift scripts/input-source.swift enable || true
swift scripts/input-source.swift status
echo "Installed $dest ($config)"
