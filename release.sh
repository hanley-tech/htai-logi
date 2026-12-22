#!/bin/bash
# Package a universal, notarized Mac download without replacing a running development build.
set -euo pipefail
cd "$(dirname "$0")"
: "${SIGN_ID:?Set SIGN_ID to a Developer ID Application identity}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to a notarytool Keychain profile}"
command -v create-dmg >/dev/null || { echo "Install create-dmg with Homebrew." >&2; exit 1; }
xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null
mkdir -p build
work=$(mktemp -d "$PWD/build/distribution.XXXXXX")
echo "Working directory: $work"
mkdir -p "$work/source/Resources" "$work/payload"
cp -R Sources Tests Tools build.sh model-preview.sh "$work/source/"
cp Resources/{Info.plist,models.txt,Release.entitlements} "$work/source/Resources/"
cd "$work/source"
SIGN_ID=- ./build.sh
app="$work/payload/HT Logi.app"
ditto "build/HT Logi.app" "$app"
bin="$app/Contents/MacOS/HTLogi"
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
minimum=$(plutil -extract LSMinimumSystemVersion raw Resources/Info.plist)
case "$(uname -m)" in
  arm64) other=x86_64 ;;
  x86_64) other=arm64 ;;
  *) echo "Unsupported build machine" >&2; exit 1 ;;
esac
swiftc -warnings-as-errors -target "$other-apple-macosx$minimum" Sources/{Shared,Mouse,Yeti,App}/*.swift -o build/other
lipo -create build/desktop-executable build/other -output "$bin"
archs=$(lipo -archs "$bin")
[[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]] || { echo "Unexpected architectures: $archs" >&2; exit 1; }
for arch in arm64 x86_64; do
  actual=$(xcrun vtool -arch "$arch" -show-build "$bin" | awk '/minos/ {print $2}')
  [[ "$actual" == "$minimum" ]] || { echo "$arch requires $actual, expected $minimum" >&2; exit 1; }
done
codesign --force --timestamp --options runtime --entitlements Resources/Release.entitlements --sign "$SIGN_ID" "$app"
codesign --verify --strict --all-architectures "$app"
codesign -dv --verbose=4 "$app" 2>&1 | grep '^Authority=Developer ID Application:' >/dev/null || {
  echo "Expected a Developer ID Application signature." >&2; exit 1;
}

name="HT-Logi-$version-universal.dmg"
dmg="$work/$name"
create-dmg --volname "HT Logi $version" --volicon "$app/Contents/Resources/Logi.icns" \
  --window-size 560 340 --icon-size 112 --icon "HT Logi.app" 140 145 \
  --app-drop-link 420 145 --hide-extension "HT Logi.app" --no-internet-enable "$dmg" "$work/payload"
codesign --force --timestamp --sign "$SIGN_ID" "$dmg"
codesign --verify --strict "$dmg"

echo "Submitting signed disk image to Apple for notarization."
xcrun notarytool submit "$dmg" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json >"$work/notary.json"
cat "$work/notary.json"
if [[ "$(plutil -extract status raw "$work/notary.json")" != Accepted ]]; then
  id=$(plutil -extract id raw "$work/notary.json")
  xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" "$work/notary-log.json"
  echo "Notarization failed. See $work/notary-log.json" >&2
  exit 1
fi
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
hdiutil verify "$dmg" >/dev/null
spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
mkdir "$work/mount"
hdiutil attach -readonly -mountpoint "$work/mount" -nobrowse "$dmg"
trap 'hdiutil detach "$work/mount"' EXIT
mounted="$work/mount/HT Logi.app"
codesign --verify --strict --all-architectures "$mounted"
spctl --assess --type execute --verbose=2 "$mounted"
[[ "$(readlink "$work/mount/Applications")" == /Applications ]]
if [[ -n "$(find "$mounted" -iname '*.usdz' -print)" ]]; then
  echo "Unexpected model in release" >&2
  exit 1
fi
hdiutil detach "$work/mount"
trap - EXIT
out="$(dirname "$work")/releases"
mkdir -p "$out"
cp "$dmg" "$out/$name"
cd "$out"
shasum -a 256 "$name" >"$name.sha256"
shasum -a 256 -c "$name.sha256"
echo "Ready for release: $out/$name"
