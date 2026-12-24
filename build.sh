#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

case "${1:-lightstudio}" in
    lightstudio) targets=(LightStudio) ;;
    amaran) targets=(Amaran) ;;
    all) targets=(LightStudio Amaran) ;;
    *) echo "Usage: $0 [lightstudio|amaran|all]" >&2; exit 2 ;;
esac

source scripts/runtime.sh
for target in "${targets[@]}"; do
    name=LightStudio
    exe=LightStudio
    # Preserve access to settings from the original release.
    identifier=local.chad.StudioMini
    flag=LIGHTSTUDIO
    if [[ "$target" == Amaran ]]; then
        name="Amaran Mini"
        exe=AmaranMini
        identifier=local.chad.VergeMini
        flag=AMARAN
    fi

    # Assemble a fresh bundle so removed resources cannot survive a rebuild.
    stage=$(mktemp -d .build/stage.XXXXXXXX)
    app="$stage/$name.app"
    dir="$app/Contents"
    mesh="$dir/Resources/Mesh"
    mkdir -p "$dir/MacOS" "$mesh/vendor"
    cp src/Mesh/*.mjs "$mesh/"
    cp src/Mesh/vendor/*.mts src/Mesh/vendor/LICENSE "$mesh/vendor/"
    cp "$runtime/LICENSE" "$mesh/Node-LICENSE"
    cp "$runtime/bin/node" "$dir/MacOS/node"
    codesign --force --sign - "$dir/MacOS/node"
    cat > "$dir/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$exe</string>
<key>CFBundleIdentifier</key><string>$identifier</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.11.1</string>
<key>CFBundleVersion</key><string>23</string>
<key>NSBonjourServices</key><array><string>_nanoleafapi._tcp</string></array>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSLocalNetworkUsageDescription</key><string>Discover and control Govee and Nanoleaf lights on your local network.</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Find, pair and control your studio lights over Bluetooth.</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
    swiftc -target arm64-apple-macosx14.0 -D "$flag" -parse-as-library src/*/*.swift -o "$dir/MacOS/$exe"
    codesign --force --sign - "$app"
    codesign --verify --strict --deep "$app"
    if [[ -d ".build/$name.app" ]]; then
        mv ".build/$name.app" "$stage/previous.app"
    fi
    mv "$app" ".build/$name.app"
    if [[ -d "$stage/previous.app" ]]; then rm -rf "$stage/previous.app"; fi
    rmdir "$stage"
    echo "Built .build/$name.app"
done
