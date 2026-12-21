#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
    "") ./build.sh ;;
    --existing-app) codesign --verify --deep --strict .build/LightStudio.app ;;
    *) exit 2 ;;
esac
stage=$(mktemp -d .build/installer.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
app=LightStudio.app
version=$(plutil -extract CFBundleShortVersionString raw ".build/$app/Contents/Info.plist")
id=local.chad.StudioMini.pkg
file="LightStudio-$version-arm64.pkg"
mkdir "$stage/root"
ditto ".build/$app" "$stage/root/$app"
pkgbuild --analyze --root "$stage/root" "$stage/components.plist"
# Always install into Applications, even when a build copy exists elsewhere.
plutil -replace 0.BundleIsRelocatable -bool NO "$stage/components.plist"
plutil -replace 0.BundleOverwriteAction -string upgrade "$stage/components.plist"
pkgbuild --root "$stage/root" --component-plist "$stage/components.plist" \
    --identifier "$id" --version "$version" --install-location /Applications "$stage/App.pkg"
cat > "$stage/Distribution" <<XML
<installer-gui-script minSpecVersion="2">
    <title>LightStudio $version</title>
    <options customize="never" hostArchitectures="arm64" require-scripts="false"/>
    <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
    <volume-check><allowed-os-versions><os-version min="14.0"/></allowed-os-versions></volume-check>
    <choices-outline><line choice="app"/></choices-outline>
    <choice id="app" visible="false"><pkg-ref id="$id"/></choice>
    <pkg-ref id="$id" version="$version" onConclusion="none">App.pkg</pkg-ref>
    <pkg-ref id="$id">
        <must-close><app id="local.chad.StudioMini"/></must-close>
    </pkg-ref>
</installer-gui-script>
XML
productbuild --distribution "$stage/Distribution" --package-path "$stage" "$stage/$file"
pkgutil --expand-full "$stage/$file" "$stage/check"
payload="$stage/check/App.pkg/Payload/$app"
codesign --verify --deep --strict "$payload"
diff -qr ".build/$app" "$payload"
mv "$stage/$file" ".build/$file"
echo "Verified .build/$file"
