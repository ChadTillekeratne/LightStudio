# LightStudio

LightStudio is a macOS menu bar app with a Windows x64 system tray preview for controlling amaran Verge Max and NEEWER TL60 RGB lights over Bluetooth. Select one light, adjust brightness and white temperature, and save presets and scenes. Both platforms also support compatible Govee and Nanoleaf lights over the local network. The TL60 supports a color wheel and effects.

This is an unofficial project. The amaran integration uses a local Bluetooth Mesh helper. Initial pairing of a factory-new light is experimental. Read [Pairing](docs/Pairing.md) before adding devices.

## Scenes on macOS

Drag **Scenes** or **Devices** onto the other heading to swap them. **Devices** shows three lights per row with **Device Presets** below the controls. The menu remembers the order and which sections are expanded on this Mac. Collapsing either section only hides controls. Choose **Scenes → New** to open the editor. Check the lights to include and click each name to edit its power and settings. **Copy to other included lights** copies to compatible devices and leaves unsupported devices unchanged. White temperature is limited to each light’s range.

Choose **Nanoleaf Scenes** for a Nanoleaf device to use an animation stored on that light at a specific brightness. TL60 lights support their own effects. Some effects may flash.

**Save** changes only the library. **Save & Apply** also runs the scene. Click a saved scene at the top of the panel to apply its device list independently of the current selection. Rounded swatches preview each included light in device order. A power symbol means off and sparkles indicate an effect. Gradients approximate animations and use a generic spectrum when no palette is available. Offline lights and unavailable effects are skipped. Use **Manage → Scenes → Edit** to change or delete an entry. Existing snapshots retain their power behavior.

## Nanoleaf on macOS

Open **Manage → Nanoleaf** on the same trusted network as the light. Allow Local Network access if prompted. LightStudio discovers controllers advertising the Nanoleaf OpenAPI via Bonjour on port 16021. Enter [API pairing mode](https://support.nanoleaf.me/hc/en-us/articles/41108368751892-API-Authentication-Security) on the device and click **Pair** within 30 seconds. Repeat on each Mac. Matter-only devices without the local OpenAPI are unsupported.

The local API uses HTTP. LightStudio keeps the per-device token in the Mac login Keychain. Forgetting a light removes the local credential. Use the device settings to revoke access at the controller. Power, brightness, RGB, temperature and native Nanoleaf scenes depend on device capabilities. Mixed-brand saved scenes apply static settings. Select a single Nanoleaf and open **Nanoleaf Scenes** to play scenes stored on the device. Right-click a Nanoleaf scene and choose **Save as Device Preset** to save it without playing it, or use **+ Add current** while it plays. The preset recalls the native scene by name and restores the saved brightness. Additional Nanoleaf devices must have the same scene available. Color strips preview the palettes provided by the light. The brightness slider in this tab preserves the animation. Refresh after adding scenes in the Nanoleaf app. Apply White or RGB settings to stop playback.

## Govee LAN control on macOS

Connect the light to Wi-Fi in Govee Home and enable **LAN Control** in its device settings. On the same trusted network, open **Manage → Govee → Scan**, allow Local Network access, then click **Add**. Repeat on each Mac. Each Mac talks directly to the light. No API key or host computer is required.

LightStudio supports power, brightness (1–100%), whole-light RGB and white temperature where supported by the model. Use the normal tiles, color wheel, groups, presets and saved scenes. Native Govee effects and individual segments are unavailable. Saved lights are rediscovered at launch. Changes from other controllers appear on the next status poll.

If discovery fails, check **System Settings → Privacy & Security → Local Network**, client isolation and multicast filtering. The LAN protocol uses unencrypted UDP with multicast discovery on 239.255.255.250:4001, replies on 4002 and device commands on 4003. Close other apps occupying UDP 4002 on the same Mac.

## Build on Apple Silicon

Install the Xcode Command Line Tools with Swift 6. The first build needs internet access to retrieve the official Node.js 22.24.0 runtime. The build verifies its SHA-256 checksum and caches the archive under `.build/`. No separate Node installation or sibling project is required.

```sh
./build.sh
open .build/LightStudio.app
```

The build creates an ad hoc signed app for local use. To install it, quit old lighting controllers and copy the bundle into Applications. Allow Bluetooth access when prompted. Run only one controller per light.

Use `./build.sh amaran` for the standalone Amaran Mini variant, or `./build.sh all` to build both. Neither command installs or launches an app.

## macOS installer

Run `./scripts/installer.sh` on Apple Silicon to create `.build/LightStudio-2.11.1-arm64.pkg` for macOS 14 or newer. The script checks the extracted app against the original build. The package is unsigned and intended for local use.

Quit LightStudio before upgrading. Open the package, follow Installer, then launch LightStudio from Applications. The package installs only the application bundle and leaves user settings and pairing data in place.

## Windows x64 preview

Use Windows 10 build 19041 or newer with Bluetooth LE. Run the unsigned per-user installer or extract the entire portable ZIP and open `LightStudio.exe`. The packages include .NET and Node.js. Right-click the sun to enable **Start at sign-in** or quit.

Use **Devices → Manage** for Bluetooth discovery, Govee LAN control and Nanoleaf pairing. Click a tile to control one device. Drag tiles to reorder. The Scenes editor stores distinct power, white, RGB, effect or native scene settings for each checked light. Device Presets can target multiple compatible lights. Right-click a Nanoleaf scene to save it. See [Windows controls](src/Windows/README.txt).

The Windows preview uses the shared amaran mesh helper. Import a dedicated encrypted pairing export per computer, use a local amaran Desktop database or pair an unconfigured light. Bluetooth provisioning is experimental. The library and per-user protected Nanoleaf tokens live in `%LOCALAPPDATA%\LightStudio`. Keep `%LOCALAPPDATA%\Amaran Mini` private. LAN discovery may require bridged networking in a VM. A guest must have its own BLE adapter to control Bluetooth devices.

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

- Click a tile to select one light at a time. Manual controls affect only that light. Drag tiles to reorder, or drag the handle beside a name in Manage → My lights and release on the highlighted row.
- Open **Manage** to discover lights, rename them, or save different settings for each light in a scene.
- **Device Presets** shows presets assigned to the selected light. **+ Add current** saves one look for the selected light, even when offline.
- Click the device label below a preset to change **Applies To**. Clicking the preset applies it to all connected assigned lights, turning them on if necessary. A shared preset is edited once for all its targets. Use saved scenes for different settings on each light. Some effects flash rapidly.
- Edit keeps the selected light’s presets in view, including shared presets assigned to it. Empty sections remain available for drops. The original shared library stays backed up. Migration matches section names to devices, prefers a sole amaran light for a dedicated white section, and maps remaining presets to compatible devices.
- Sections are optional. Choose **+ Add current → No Section** to save directly under Device Presets when named sections exist. Right-click a preset and choose **Remove from section** to keep it without a heading. Use **Edit** to create sections or rename a section in place. Drag presets between sections.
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
| `src/Nanoleaf` | Bonjour discovery, Keychain access and local OpenAPI commands |
| `src/Govee` | Local network discovery, status and light controls |
| `src/Neewer` | TL60 commands and device lookup |
| `tests` | Hardware-independent checks |
| `scripts` | Pinned runtime setup |

## Local data and compatibility

LightStudio retains the original `local.chad.StudioMini` bundle identifier so existing preferences, scenes and presets survive the rename. On first launch it can import settings from the older individual apps. The amaran variants share private network keys and sequence counters in `~/Library/Application Support/Verge Bar/controller.sqlite`. Keep this file private and intact. Do not commit it or copy it between simultaneous controllers.

See [third-party notices](THIRD_PARTY.md) for dependency sources and licenses.

### Windows validation

On macOS with 7-Zip installed, run `python3 src/Windows/validate.py` after building to verify both packages against the published files and create a UTM installer ISO. Mount it in Windows and run **Install and validate.cmd** to install for the signed-in account, check the payload, and launch the app.

For a hardware-free WinForms check run `python3 tests/WinForms/build.py` and launch the separate `.build/windows-check/LightStudio.exe` on Windows. It uses a temporary library, exits after the checks and writes results to `%TEMP%\LightStudio-WinForms-check.txt`. This check does not exercise physical radios.
