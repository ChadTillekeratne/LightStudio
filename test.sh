#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source scripts/runtime.sh
mkdir -p .build/tests
check() {
    local test=$1
    shift
    swiftc -parse-as-library "$@" "tests/$test.swift" -o ".build/tests/$test"
    ".build/tests/$test"
}
check LibraryChecks src/Models/Library.swift src/Neewer/Protocol.swift
check LoginChecks src/App/Login.swift
check MigrationChecks src/Models/LegacyPresets.swift
check NeewerChecks src/Neewer/Protocol.swift src/UI/ColorWheel.swift
check StudioChecks src/App/{Controller,Integration}.swift src/Amaran/*.swift src/Models/*.swift src/Neewer/*.swift
"$runtime/bin/node" --experimental-strip-types tests/packets.mjs
"$runtime/bin/node" --experimental-strip-types tests/pair.mjs
"$runtime/bin/node" --experimental-strip-types tests/transfer.mjs
