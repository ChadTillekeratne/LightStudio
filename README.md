# LightStudio

LightStudio is a macOS menu bar app for controlling amaran Verge Max and NEEWER TL60 RGB lights over Bluetooth. Select one light or a group, adjust brightness and white temperature, and save presets and scenes. The TL60 also supports a color wheel and effects.

This is an unofficial project. The amaran integration uses a local Bluetooth Mesh helper. Initial pairing of a factory-new light is experimental. Read [Pairing](docs/Pairing.md) before adding devices.

## Build on Apple Silicon

Install the Xcode Command Line Tools with Swift 6. The first build needs internet access to retrieve the official Node.js 22.24.0 runtime. The build verifies its SHA-256 checksum and caches the archive under `.build/`. No separate Node installation or sibling project is required.

```sh
./build.sh
open .build/LightStudio.app
```

The build creates an ad hoc signed app for local use. To install it, quit old lighting controllers and copy the bundle into Applications. Allow Bluetooth access when prompted. Run only one controller per light.

Use `./build.sh amaran` for the standalone Amaran Mini variant, or `./build.sh all` to build both. Neither command installs or launches an app.

## Controls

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
