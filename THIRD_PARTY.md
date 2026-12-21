# Third-party notices

## amaran-cli

The four TypeScript files under `src/Mesh/vendor/` are from [amaran-cli, revision 397c3b2](https://github.com/theontho/amaran-cli/tree/397c3b249d63da86ac27cd98b4d008086e0d9ff2/src/ble). Module filenames and relative import extensions were changed for Node.js type stripping. The [upstream MIT license](src/Mesh/vendor/LICENSE) is included in the repository and copied into each app.

## Node.js

The build downloads the [official Node.js 22.24.0 macOS arm64 distribution](https://nodejs.org/dist/v22.24.0/) and verifies it against the pinned checksum in `scripts/runtime.sh`. The runtime and its accompanying license are bundled at build time. The license is included in `Contents/Resources/Mesh/Node-LICENSE`.

## Protocol references

The NEEWER integration used [NeewerLite](https://github.com/keefo/NeewerLite) and [NeewerLite-Python](https://github.com/taburineagle/NeewerLite-Python) as references for device identification and packet formats. The pairing flow used [aarondfrancis/amaran](https://github.com/aarondfrancis/amaran) as a reference for Bluetooth Mesh configuration.

## Windows runtime

The Windows packages include the [Node.js 22.24.0 Windows x64 distribution](https://nodejs.org/dist/v22.24.0/) verified in `src/Windows/build.py`. Its license is in `Mesh/Node-LICENSE`. The self-contained build also includes the [Microsoft .NET runtime](https://github.com/dotnet/runtime/blob/main/LICENSE.TXT).
