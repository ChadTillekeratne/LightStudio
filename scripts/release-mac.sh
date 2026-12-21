#!/bin/bash
# Usage: scripts/release-mac.sh 'Developer ID Application: ...' profile ['Developer ID Installer: ...']
set -euo pipefail
cd "$(dirname "$0")/.."
appID=${1:?Specify a Developer ID Application identity}
profile=${2:?Specify a notarytool Keychain profile}
installerID=${3:-}
check_identity() {
    if [[ "$1" != "Developer ID $2: "* ]] || ! security find-identity -v | grep -F "\"$1\"" >/dev/null; then
        echo "Missing valid Developer ID $2 identity with private key" >&2
        exit 1
    fi
}
check_identity "$appID" Application
if [[ -n "$installerID" ]]; then check_identity "$installerID" Installer; fi
xcrun notarytool history --keychain-profile "$profile" >/dev/null
./build.sh
app=.build/LightStudio.app
stage=$(mktemp -d .build/release.XXXXXXXX)
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
base="LightStudio-$version-arm64"
cat > "$stage/node.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>com.apple.security.cs.allow-jit</key><true/>
</dict></plist>
PLIST
sign=(codesign --force --options runtime --timestamp --sign "$appID")
"${sign[@]}" --entitlements "$stage/node.plist" "$app/Contents/MacOS/node"
"${sign[@]}" "$app"
codesign --verify --strict --deep "$app"
"$app/Contents/MacOS/node" --version
notarize() {
    xcrun notarytool submit "$1" --keychain-profile "$profile" --wait
    xcrun stapler staple "$2"
    xcrun stapler validate "$2"
}
ditto -c -k --keepParent "$app" "$stage/submission.zip"
notarize "$stage/submission.zip" "$app"
spctl --assess --type execute --verbose "$app"
mkdir "$stage/dist"
ditto -c -k --keepParent "$app" "$stage/dist/$base.zip"
if [[ -n "$installerID" ]]; then
    ./scripts/installer.sh --existing-app
    pkg="$stage/dist/$base.pkg"
    productsign --sign "$installerID" --timestamp ".build/$base.pkg" "$pkg"
    notarize "$pkg" "$pkg"
    spctl --assess --type install --verbose "$pkg"
fi
echo "Verified distribution files in $stage/dist"
