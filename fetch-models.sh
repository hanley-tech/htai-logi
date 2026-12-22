#!/bin/bash
# Fetch only on explicit invocation. The app and build never contact the vendor.
set -euo pipefail
manifest="$(cd "$(dirname "$0")" && pwd)/Resources/models.txt"
directory="$HOME/Library/Application Support/HT Logi/Models"
mkdir -p "$directory"
cd "$directory"
case "${1:-}" in
  --verify) verify=1 ;;
  "") verify=0 ;;
  *) echo "Usage: ./fetch-models.sh [--verify]" >&2; exit 2 ;;
esac

scratch=$(mktemp -d .fetch-XXXXXXXX)
trap 'find "$scratch" -type f -delete; rmdir "$scratch"' EXIT
if [[ $verify == 0 ]]; then
  echo "Logitech owns these assets. Review https://www.logitech.com/en-us/tos/terms before use."
fi
while read -r name digest url; do
  [[ "$name" =~ ^[[:alnum:]]+\.usdz$ && "$digest" =~ ^[0-9a-f]{64}$ ]] || exit 1
  case "$url" in
    https://www.logitechg.com/*|https://resource.logitechg.com/*) ;;
    *) echo "Unrecognized host for $name" >&2; exit 1 ;;
  esac
  file="$name"
  if [[ ! -f "$file" ]]; then
    if [[ $verify == 1 ]]; then
      echo "Missing $name. Run ./fetch-models.sh to use Logitech Detailed." >&2
      exit 1
    fi
    file="$scratch/$name"
    echo "Downloading $name from $url"
    curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
      --connect-timeout 15 --max-time 120 --output "$file" "$url"
  fi
  if ! printf '%s  %s\n' "$digest" "$file" | shasum -a 256 -c - >/dev/null; then
    echo "Unexpected contents for $name. Check the asset and mesh layout. No files were installed." >&2
    exit 1
  fi
  unzip -tq "$file" >/dev/null
  echo "Verified $name"
done < "$manifest"
for file in "$scratch"/*.usdz; do
  if [[ -f "$file" ]]; then mv -n "$file" .; fi
done
