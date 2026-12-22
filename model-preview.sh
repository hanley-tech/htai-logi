#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
cp Resources/models.txt build/
swiftc -warnings-as-errors Sources/{Shared,Mouse,Yeti}/*.swift Sources/App/Controls.swift Tests/ModelCheck.swift Tools/ModelPreview.swift -o build/model-preview
build/model-preview
if [[ "${1:-}" == --detailed ]]; then
  ./fetch-models.sh --verify
  build/model-preview --detailed
fi
