#!/bin/bash
# Source from the repository root. Keep the runtime and its license together.
set -euo pipefail
if [[ "$(uname -s)-$(uname -m)" != Darwin-arm64 ]]; then
    echo 'Build on an Apple Silicon Mac from a native ARM64 shell.' >&2
    exit 1
fi
version=v22.24.0
package="node-$version-darwin-arm64"
archive=".build/downloads/$package.tar.gz"
checksum=3c50870c74752340f1413be9b5005f1b1d71dbbe8e1a890a9425568614a75b5b
mkdir -p .build/downloads .build/runtime
if [[ ! -f "$archive" ]]; then
    curl --fail --silent --show-error --location --retry 3 \
        "https://nodejs.org/dist/$version/$package.tar.gz" -o "$archive.part"
    mv "$archive.part" "$archive"
fi
printf '%s  %s\n' "$checksum" "$archive" | shasum -a 256 --check
tar -xzf "$archive" -C .build/runtime "$package/bin/node" "$package/LICENSE"
runtime=".build/runtime/$package"
