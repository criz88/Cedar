#!/usr/bin/env bash
# Fetch the pinned msime-engine-capi release, its quanpin data pack, and the 五笔 / 注音 / 粤拼
# dictionaries of the same data release into Vendor/.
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
want_stamp="${MSIME_CAPI_VERSION}+${MSIME_DATA_VERSION}+languages"

if [[ -f "$stamp" && "$(cat "$stamp")" == "$want_stamp" && -d "$vendor/MSIMEEngine.xcframework" && -d "$vendor/data" ]]; then
  echo "Vendor is up to date ($want_stamp)"
  exit 0
fi

mkdir -p "$downloads"
fetch() {
  local file="$1" sha="$2"
  local url="${3:-https://github.com/metasequoiaime/msime/releases/download/msime-engine-capi-v${MSIME_CAPI_VERSION}/${file}}"
  if [[ ! -f "$downloads/$file" ]] || ! echo "$sha  $downloads/$file" | shasum -a 256 -c --quiet - 2>/dev/null; then
    echo "Downloading $file"
    curl -fL --retry 3 -o "$downloads/$file.part" "$url"
    mv "$downloads/$file.part" "$downloads/$file"
  fi
  echo "$sha  $downloads/$file" | shasum -a 256 -c -
}
fetch "${capi_name}.tar.gz" "$MSIME_CAPI_SHA256"
fetch "${data_name}.tar.gz" "$MSIME_DATA_SHA256"
dict_release="https://github.com/metasequoiaime/msime-dictionary/releases/download/dict-v${MSIME_DATA_VERSION}"
fetch msime-wubi.db "$MSIME_WUBI_SHA256" "$dict_release/msime-wubi.db"
fetch msime-zhuyin.db "$MSIME_ZHUYIN_SHA256" "$dict_release/msime-zhuyin.db"
fetch msime-cantonese.db "$MSIME_CANTONESE_SHA256" "$dict_release/msime-cantonese.db"
fetch msime-libchewing_data_LICENSE.txt "$MSIME_CHEWING_LICENSE_SHA256" "$dict_release/msime-libchewing_data_LICENSE.txt"
fetch msime-rime_cantonese_LICENSE.txt "$MSIME_CANTONESE_LICENSE_SHA256" "$dict_release/msime-rime_cantonese_LICENSE.txt"
fetch msime-engine-dictionary-NOTICE.md "$MSIME_DICT_NOTICE_SHA256" \
  "https://raw.githubusercontent.com/metasequoiaime/msime/${MSIME_DICT_NOTICE_COMMIT}/resources/licenses/msime-engine-dictionary-NOTICE.md"

rm -rf "$vendor/capi" "$vendor/data" "$vendor/MSIMEEngine.xcframework"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
tar -xzf "$downloads/${capi_name}.tar.gz" -C "$work"
tar -xzf "$downloads/${data_name}.tar.gz" -C "$work"
mv "$work/$capi_name" "$vendor/capi"
mv "$work/$data_name" "$vendor/data"
# 五笔 is merged into the dictionary generation; 注音 and 粤拼 are opened through language_dictionaries.
cp "$downloads/msime-wubi.db" "$downloads/msime-zhuyin.db" "$downloads/msime-cantonese.db" "$vendor/data/"
mkdir -p "$vendor/data/licenses"
cp "$downloads/msime-libchewing_data_LICENSE.txt" "$downloads/msime-rime_cantonese_LICENSE.txt" \
  "$downloads/msime-engine-dictionary-NOTICE.md" "$vendor/data/licenses/"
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
