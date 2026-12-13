#!/usr/bin/env bash
# Build and install Cedar into ~/Library/Input Methods, then (re)register the input source.
#
# Defaults to Debug (`CedarDev.app`, bundle ID `app.cedar.inputmethod.Cedar.dev`, separate
# Application Support/Cedar-Dev, Caches, UserDefaults, and notifications) so local development
# runs side-by-side without touching your daily-driver Release `Cedar.app`.
#
# When an Apple Development signing certificate is in your Keychain (or DEV_SIGN_IDENTITY is set),
# Debug builds sign with it so macOS TCC permissions (e.g. Screen Recording) stay granted across
# rebuilds instead of resetting like ad-hoc (`-`) signatures.
#
# Usage: scripts/install.sh [Debug|Release]   (default Debug)
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
config="${1:-Debug}"
cd "$root"

if [[ "$config" == "Debug" ]]; then
  product="CedarDev"
  source_flag=(--dev)
else
  product="Cedar"
  source_flag=()
fi

sign_identity="${DEV_SIGN_IDENTITY:-}"
if [[ -z "$sign_identity" && "$config" == "Debug" ]]; then
  # Pick the Apple Development cert with the latest expiry so repeated builds keep a stable
  # Designated Requirement and never break TCC grants. Falls back to ad-hoc `-` if none exist.
  sign_identity="$(python3 - <<'PY'
import datetime, re, subprocess

out = subprocess.check_output(["security", "find-identity", "-v", "-p", "codesigning"], text=True)
hashes = re.findall(r'([0-9A-F]{40})\s+"Apple Development:', out)
if not hashes:
    print("-")
    raise SystemExit(0)

pem = subprocess.check_output(["security", "find-certificate", "-a", "-c", "Apple Development", "-p"], text=True)
certs = re.findall(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", pem, re.S)
best = None
for cert in certs:
    info = subprocess.check_output(["openssl", "x509", "-noout", "-enddate", "-fingerprint", "-sha1"], input=cert, text=True)
    m_fp = re.search(r"Fingerprint=([0-9A-F:]+)", info)
    m_end = re.search(r"notAfter=(.+)", info)
    if not (m_fp and m_end):
        continue
    fp = m_fp.group(1).replace(":", "")
    if fp not in hashes:
        continue
    end = datetime.datetime.strptime(m_end.group(1).strip(), "%b %d %H:%M:%S %Y %Z")
    if best is None or end > best[0]:
        best = (end, fp)

print(best[1] if best else hashes[0])
PY
)"
fi

"$root/scripts/fetch-engine.sh"
xcodegen generate --quiet

xcode_args=(
  -project Cedar.xcodeproj
  -scheme Cedar
  -configuration "$config"
  -derivedDataPath build/DerivedData
)
if [[ -n "$sign_identity" ]]; then
  xcode_args+=("CODE_SIGN_IDENTITY=$sign_identity")
fi
xcodebuild "${xcode_args[@]}" build -quiet

src="build/DerivedData/Build/Products/$config/${product}.app"
dest="$HOME/Library/Input Methods/${product}.app"
mkdir -p "$HOME/Library/Input Methods"

# Keep DerivedData out of LaunchServices so macOS only resolves the installed copy.
lsreg="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$lsreg" -u "$src" 2>/dev/null || true

# Kill only this variant; IMK relaunches it on the next keystroke.
pkill -x "$product" 2>/dev/null || true
rsync -a --delete "$src/" "$dest/"
"$dest/Contents/MacOS/$product" --prepare || true
swift scripts/input-source.swift "${source_flag[@]}" register "$dest"
swift scripts/input-source.swift "${source_flag[@]}" enable || true
swift scripts/input-source.swift "${source_flag[@]}" status
echo "Installed $dest ($config, sign=${sign_identity:-default})"
