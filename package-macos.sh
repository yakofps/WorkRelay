#!/bin/bash
# Build a local, ad-hoc-signed macOS beta ZIP; does not publish anything.
set -euo pipefail
if [[ $# -ne 1 ]]; then
    printf 'Usage: bash %s OUTPUT_DIRECTORY\n' "${0##*/}" >&2
    exit 2
fi
if [[ "$(uname -s)" != Darwin ]]; then
    printf 'Packaging requires macOS and Xcode Command Line Tools.\n' >&2
    exit 2
fi

root="$(cd "$(dirname "$0")" && pwd -P)"
mkdir -p "$1"
output="$(cd "$1" && pwd -P)"
stage="$(mktemp -d "$output/.workrelay-package.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
build="$stage/build"
payload="$stage/payload"
mkdir -p "$build/Sources" "$build/Resources" "$build/Integrations" "$payload"

# Build from the public source inputs, not from any existing local app.
cp "$root/build.sh" "$build/"
cp "$root"/Sources/*.swift "$build/Sources/"
cp "$root/Resources/Info.plist" "$root/Resources/RelayCatalog.tsv" "$build/Resources/"
cp "$root/Integrations/workrelay_mcp.py" "$build/Integrations/"
bash "$build/build.sh"

app="$build/WorkRelay.app"
plist="$app/Contents/Info.plist"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
arch="$(/usr/bin/lipo -archs "$app/Contents/MacOS/WorkRelay")"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ || ! "$arch" =~ ^(arm64|x86_64)$ ]]; then
    printf 'Unexpected version or architecture: %s / %s\n' "$version" "$arch" >&2
    exit 1
fi

name="WorkRelay-${version}-macOS-${arch}-beta.zip"
if [[ -e "$output/$name" || -e "$output/$name.sha256" ]]; then
    printf 'An archive or checksum already exists for %s. Use a new output directory.\n' "$name" >&2
    exit 1
fi
/usr/bin/ditto "$app" "$payload/WorkRelay.app"
cp "$root/LICENSE" "$payload/LICENSE"
/usr/bin/ditto -c -k --sequesterRsrc "$payload" "$stage/$name"

/usr/bin/ditto -x -k "$stage/$name" "$stage/unpacked"
codesign --verify --deep --strict "$stage/unpacked/WorkRelay.app"
cmp "$root/LICENSE" "$stage/unpacked/LICENSE"
"$stage/unpacked/WorkRelay.app/Contents/MacOS/WorkRelay" --self-test

(cd "$stage" && /usr/bin/shasum -a 256 "$name" > "$name.sha256")
mv -n "$stage/$name" "$output/"
mv -n "$stage/$name.sha256" "$output/"
(cd "$output" && /usr/bin/shasum -a 256 -c "$name.sha256")
printf '\nBeta ZIP: %s\nSHA-256: %s\n' "$output/$name" "$output/$name.sha256"
printf 'Signed locally (ad hoc); not Developer ID signed or notarized.\n'
