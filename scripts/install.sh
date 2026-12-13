#!/usr/bin/env bash
# Build Yuanpin and install it into ~/Library/Input Methods, then (re)register the input source.
# Usage: scripts/install.sh [Debug|Release]   (default Release)
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
config="${1:-Release}"
cd "$root"

"$root/scripts/fetch-engine.sh"
xcodegen generate --quiet
xcodebuild -project Yuanpin.xcodeproj -scheme Yuanpin -configuration "$config" \
  -derivedDataPath build/DerivedData build -quiet

src="build/DerivedData/Build/Products/$config/Yuanpin.app"
dest="$HOME/Library/Input Methods/Yuanpin.app"
mkdir -p "$HOME/Library/Input Methods"

# The running server keeps the old binary mapped; IMK relaunches it on the next keystroke.
pkill -x Yuanpin 2>/dev/null || true
rsync -a --delete "$src/" "$dest/"
"$dest/Contents/MacOS/Yuanpin" --prepare || true
swift scripts/input-source.swift register "$dest"
swift scripts/input-source.swift enable || true
swift scripts/input-source.swift status
echo "Installed $dest ($config)"
