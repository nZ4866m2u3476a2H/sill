#!/bin/bash
# Pure checks for Sill Custom layout policy (iOSClient/CustomLayoutPolicy.swift).
#   Tests/checks/custom-layout/run.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
source "$here/../common.sh"
swiftc -O iOSClient/DuoPosture.swift iOSClient/CustomLayoutPolicy.swift "$here/main.swift" -o "$out/check"
"$out/check"
