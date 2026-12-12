#!/usr/bin/env bash
# Fetch the pinned msime-engine-capi release and its quanpin data pack into Vendor/.
#
# Upstream: https://github.com/metasequoiaime/msime (crates/engine-capi)
# To upgrade: bump the versions and checksums in scripts/engine.env, then rerun.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=engine.env
source "$root/scripts/engine.env"

vendor="$root/Vendor"
downloads="$vendor/downloads"
capi_name="msime-engine-capi-${MSIME_CAPI_VERSION}-macos-universal"
data_name="msime-engine-data-quanpin-${MSIME_DATA_VERSION}"
stamp="$vendor/.stamp"
want_stamp="${MSIME_CAPI_VERSION}+${MSIME_DATA_VERSION}"

if [[ -f "$stamp" && "$(cat "$stamp")" == "$want_stamp" && -d "$vendor/MSIMEEngine.xcframework" && -d "$vendor/data" ]]; then
  echo "Vendor is up to date ($want_stamp)"
  exit 0
fi

mkdir -p "$downloads"
fetch() {
  local file="$1" sha="$2"
  local url="https://github.com/metasequoiaime/msime/releases/download/msime-engine-capi-v${MSIME_CAPI_VERSION}/${file}"
  if [[ ! -f "$downloads/$file" ]] || ! echo "$sha  $downloads/$file" | shasum -a 256 -c --quiet - 2>/dev/null; then
    echo "Downloading $file"
    curl -fL --retry 3 -o "$downloads/$file.part" "$url"
    mv "$downloads/$file.part" "$downloads/$file"
  fi
  echo "$sha  $downloads/$file" | shasum -a 256 -c -
}
fetch "${capi_name}.tar.gz" "$MSIME_CAPI_SHA256"
fetch "${data_name}.tar.gz" "$MSIME_DATA_SHA256"

rm -rf "$vendor/capi" "$vendor/data" "$vendor/MSIMEEngine.xcframework"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
tar -xzf "$downloads/${capi_name}.tar.gz" -C "$work"
tar -xzf "$downloads/${data_name}.tar.gz" -C "$work"
mv "$work/$capi_name" "$vendor/capi"
mv "$work/$data_name" "$vendor/data"
xattr -dr com.apple.quarantine "$vendor/capi" "$vendor/data" 2>/dev/null || true

# Wrap the static library as an XCFramework so SwiftPM can consume it as a binary target.
headers="$work/headers"
mkdir -p "$headers"
cp "$vendor/capi/include/msime_engine.h" "$headers/"
cat > "$headers/module.modulemap" <<'EOF'
module CMSIMEEngine {
    header "msime_engine.h"
    link "iconv"
    export *
}
EOF
xcodebuild -create-xcframework \
  -library "$vendor/capi/lib/libmsime_engine.a" -headers "$headers" \
  -output "$vendor/MSIMEEngine.xcframework" >/dev/null

echo "$want_stamp" > "$stamp"
echo "Vendor ready: engine $MSIME_CAPI_VERSION, data $MSIME_DATA_VERSION"
