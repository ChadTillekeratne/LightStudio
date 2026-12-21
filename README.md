# LightStudio

LightStudio is a macOS menu bar app with a Windows x64 system tray preview for controlling amaran Verge Max and NEEWER TL60 RGB lights over Bluetooth. Select one light or a group, adjust brightness and white temperature, and save presets and scenes. The TL60 also supports a color wheel and effects.

This is an unofficial project. The amaran integration uses a local Bluetooth Mesh helper. Initial pairing of a factory-new light is experimental. Read [Pairing](docs/Pairing.md) before adding devices.

## Build on Apple Silicon

Install the Xcode Command Line Tools with Swift 6. The first build needs internet access to retrieve the official Node.js 22.24.0 runtime. The build verifies its SHA-256 checksum and caches the archive under `.build/`. No separate Node installation or sibling project is required.

```sh
./build.sh
open .build/LightStudio.app
```

The build creates an ad hoc signed app for local use. To install it, quit old lighting controllers and copy the bundle into Applications. Allow Bluetooth access when prompted. Run only one controller per light.

Use `./build.sh amaran` for the standalone Amaran Mini variant, or `./build.sh all` to build both. Neither command installs or launches an app.

## macOS installer

Run `./scripts/installer.sh` on Apple Silicon to create `.build/LightStudio-2.1-arm64.pkg` for macOS 14 or newer. The script checks the extracted app against the original build. The package is unsigned and intended for local use.

Quit LightStudio before upgrading. Open the package, follow Installer, then launch LightStudio from Applications. The package installs only the application bundle and leaves user settings and pairing data in place.

## Windows x64 preview

Use Windows 10 build 19041 or newer with Bluetooth LE. Run the unsigned per-user installer or extract the entire portable ZIP and open `LightStudio.exe`. The packages include .NET and Node.js. Right-click the sun to enable **Start at sign-in** or quit.

Open **Manage** to discover TL60s. Click a light, Ctrl-click to group lights, or select **All lights**. White, RGB, the color wheel, 17 effects, presets, sections, drag ordering and saved scenes are available. Effects require Extended mode. Some effects flash rapidly. TL60 state reflects commands sent. Use **Reconnect** after a disconnect.

Windows supports one Verge Max using an existing Amaran Mini pairing or a local amaran Desktop database with one network and one Verge Max. Automatic import runs on first use. For manual import choose **Manage → Import pairing**. Factory-new amaran provisioning and multiple amaran fixtures currently require the Mac version. Windows stores its library in `%LOCALAPPDATA%\LightStudio` and shares mesh state with `%LOCALAPPDATA%\Amaran Mini`. Quit other controllers first. Keep the database private.

### Build the Windows packages

On macOS or Windows, install Python 3.10+, .NET SDK 9 with the .NET 8 runtime, Node.js 22.13+ and NSIS 3 with `makensis` on PATH. From the repository root run

```sh
python3 src/Windows/build.py
```

On Windows use `py -3` in place of `python3`. The build checks protocol fixtures and scene persistence, publishes the self-contained application, verifies the Node.js download, tests pairing import with temporary databases and produces `LightStudio-Setup-x64.exe` and `LightStudio-Windows-x64.zip` in `src/Windows/bin/`. To regenerate the reference packets on macOS run

```sh
mkdir -p .build
swiftc -parse-as-library src/Neewer/Protocol.swift tests/Windows/Packets.swift -o .build/packets
.build/packets > tests/Windows/packets.txt
```

## macOS controls

- Click a tile to select a light. Command-click to change a group, or choose **All lights**. Drag tiles to reorder.
- Open **Manage** to discover lights, rename them, or save different settings for each light in a scene.
- Click a preset to turn on compatible selected lights and apply it. Some effects flash rapidly.
- Use **Edit** to create sections or rename a section in place. Drag presets between sections.
- Toggle **Start at login** to launch LightStudio when signing in.

## Tests

Run `./test.sh` for Swift and JavaScript checks covering routing, preset migration, ordering, login settings, the color wheel, command formats and simulated mesh pairing. The tests do not connect to your lights or change login items.

## Project layout

| Path | Contents |
| --- | --- |
| `src/Windows` | Windows Forms tray app, Bluetooth transport and installer |
| `src/App` | SwiftUI entry point, device routing, startup and settings migration |
| `src/UI` | Light selector, presets, effects and color wheel |
| `src/Models` | Saved settings, lights and groups |
| `src/Amaran` | CoreBluetooth transport and helper process |
| `src/Mesh` | Local Node.js mesh helper and vendored modules |
| `src/Neewer` | TL60 commands and device lookup |
| `tests` | Hardware-independent checks |
| `scripts` | Pinned runtime setup |

## Local data and compatibility

LightStudio retains the original `local.chad.StudioMini` bundle identifier so existing preferences, scenes and presets survive the rename. On first launch it can import settings from the older individual apps. The amaran variants share private network keys and sequence counters in `~/Library/Application Support/Verge Bar/controller.sqlite`. Keep this file private and intact. Do not commit it or copy it between simultaneous controllers.

See [third-party notices](THIRD_PARTY.md) for dependency sources and licenses.
