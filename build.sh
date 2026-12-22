#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in
  ""|--check|--install) ;;
  *) echo "Usage: ./build.sh [--check | --install]" >&2; exit 2 ;;
esac
mkdir -p build
export MACOSX_DEPLOYMENT_TARGET=26.0
common=(Sources/Shared/*.swift)
mouse=(Sources/Mouse/{Mouse,Details,Lab,Twin}.swift)

swiftc -target "$(uname -m)-apple-macosx26.0" -warnings-as-errors "${common[@]}" "${mouse[@]}" Sources/CLI/Inventory.swift Tests/Check.swift -o build/check
build/check
swiftc -target "$(uname -m)-apple-macosx26.0" -warnings-as-errors "${common[@]}" Sources/Yeti/{YetiAudio,AudioTest,YetiLighting,YetiHardware}.swift Tests/YetiCheck.swift -o build/yeti-check
build/yeti-check
swiftc -target "$(uname -m)-apple-macosx26.0" -warnings-as-errors "${common[@]}" Sources/Mouse/{Mouse,Details}.swift Sources/CLI/*.swift -o build/htlogi
swiftc -target "$(uname -m)-apple-macosx26.0" -warnings-as-errors Sources/{Shared,Mouse,Yeti,App}/*.swift -o build/desktop-executable
plutil -lint Resources/Info.plist
if [[ "${1:-}" == --check ]]; then exit 0; fi

./model-preview.sh
stage=$(mktemp -d build/package.XXXXXX)
app="$stage/HT Logi.app"
mkdir -p build/Logi.iconset "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/models.txt "$app/Contents/Resources/"
swiftc -target "$(uname -m)-apple-macosx26.0" -warnings-as-errors -parse-as-library Tools/Icon.swift -o build/icon
build/icon
iconutil -c icns build/Logi.iconset -o "$app/Contents/Resources/Logi.icns"
cp Resources/Info.plist "$app/Contents/"
cp build/desktop-executable "$app/Contents/MacOS/HTLogi"
codesign --force --sign "${SIGN_ID:--}" "$app"
codesign --verify --strict "$app"
rm -rf "build/HT Logi.app"
mv "$app" build/
rmdir "$stage"
app="build/HT Logi.app"

if [[ "${1:-}" == --install ]]; then
  target="$HOME/Applications/HT Logi.app"
  if [[ -d "$target" && -z "${SIGN_ID:-}" ]] && codesign -dv "$target" 2>&1 | grep -q '^Authority='; then
    echo "A signed build is installed. Set SIGN_ID to its signing identity to preserve permissions." >&2
    exit 1
  fi
  mkdir -p "$HOME/Applications"
  if [[ -d "$target" ]]; then
    mv "$target" "$(mktemp -d build/previous.XXXXXX)/"
  fi
  ditto "$app" "$target"
  open "$target"
fi
