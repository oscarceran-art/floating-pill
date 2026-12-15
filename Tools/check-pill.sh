#!/bin/bash
# A standalone test harness for the Command Line Tools installation (no Xcode required).
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ]]; then
    export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
fi
mkdir -p .build/checks
sources=()
for source in Sources/ChatGPTPill/*.swift; do
    [[ "$source" == */ChatGPTPillApp.swift ]] || sources+=("$source")
done
swiftc -D PILL_CHECKS -parse-as-library -module-cache-path "$PWD/.build/checks/ModuleCache" \
    -target "$(uname -m)-apple-macosx14.0" "${sources[@]}" Tests/PillChecks.swift -o .build/checks/PillChecks
.build/checks/PillChecks
