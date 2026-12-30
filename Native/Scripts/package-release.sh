#!/bin/zsh
set -euo pipefail

native_root=$(cd -- "$(dirname -- "$0")/.." && pwd)
app="$native_root/.build/Build/Products/Release/ClipFlow.app"
output="$native_root/.build/distribution"
if (( $# >= 1 )); then app="$1"; fi
if (( $# >= 2 )); then output="$2"; fi
plist="$app/Contents/Info.plist"

bundle=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$plist")
if [[ "$bundle" != com.clipflow.native ]]; then
  printf '%s\n' 'Expected a ClipFlow Swift macOS app.' >&2
  exit 1
fi

/usr/bin/codesign --verify --deep --strict "$app"
architectures=" $(/usr/bin/lipo -archs "$app/Contents/MacOS/ClipFlow") "
if [[ "$architectures" != *" arm64 "* || "$architectures" != *" x86_64 "* ]]; then
  printf '%s\n' 'Expected both arm64 and x86_64 in ClipFlow.' >&2
  exit 1
fi

mkdir -p -- "$output"
work=$(mktemp -d "$output/.clipflow-package.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
zip=clipflow-macos-swift.zip
/usr/bin/ditto -c -k --keepParent "$app" "$work/$zip"
/bin/mv -f -- "$work/$zip" "$output/$zip"
printf 'Package: %s\n' "$output/$zip"
/usr/bin/shasum -a 256 "$output/$zip"
