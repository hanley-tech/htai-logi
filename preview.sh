#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
cp Resources/models.txt build/
swiftc -warnings-as-errors -D PREVIEW Sources/{Shared,Mouse,Yeti}/*.swift \
    Sources/App/{Panel,Controls}.swift Tools/Preview.swift -o build/preview
swiftc Tools/WindowID.swift -o build/shot
for device in "${@:-mouse}"; do
[[ "$device" == mouse || "$device" == yeti ]] || exit 2
args=(--test)
if [[ "$device" == yeti ]]; then args=(--yeti); fi
for tab in 0 1 2 3; do
    build/preview "$tab" "$((tab % 3))" "${args[@]}" &
    pid=$!
    trap 'kill "$pid"' EXIT
    sleep 1.8
    window=$(build/shot "$pid")
    test -n "$window"
    screencapture -ox -l "$window" "build/$device-tab-$tab.png"
    kill "$pid"
    wait "$pid" 2>/dev/null || true
    trap - EXIT
    sips -Z 555 "build/$device-tab-$tab.png" --out "build/$device-thumb-$tab.png" > /dev/null
done
done
