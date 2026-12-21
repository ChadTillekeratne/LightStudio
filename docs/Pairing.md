# Pairing

Scan refreshes known mesh devices and requests status from lights on the existing network. Use Add to include a discovered device. A fresh install without an existing network generates independent local keys. No Desktop account, cloud service or phone is needed for the experimental pairing path.

For a new unprovisioned light, enable its Bluetooth pairing mode, open Manage Lights and choose Pair next to the matching device. Confirm only a device you own in a trusted physical environment. Advertising a Bluetooth Mesh provisioning service does not prove a device is an amaran light. The current implementation supports in-band public keys without an out-of-band verification code. It declines devices that advertise additional authentication requirements. Pairing shares credentials with the selected device. Do not reset previously working fixtures to test this.

After enrollment, keep the light powered while the proxy connects, configures the application key and binds the primary vendor model. If configuration is pending, use Scan to retry. This has been simulated, not validated with a factory-new fixture. Fixtures already provisioned on a different network cannot be adopted by scanning. This app does not perform remote factory resets.

## Share amaran control between Macs

On the original Mac choose **Manage → amaran lights → Export Pairing**. Use a unique, strong password (12 characters minimum). Send the encrypted `.lspair` file privately, for example by AirDrop, and send the password separately. Anyone with both can control this mesh network.

On the other Mac choose **Manage → Import Pairing** and enter the password. Import requires a fresh amaran setup. Existing paired networks are protected against replacement. Select **Scan** and add any additional lights. Quit the first controller if the second Mac cannot connect. Do not reset the light.

Make a new export from the original Mac for each recipient. Each export reserves one controller address. Never reuse a file across Macs or after reinstalling from scratch. Offline files cannot enforce single use. Delete the file after import. Presets, device provisioning keys and counters stay local. Use the original Mac for provisioning new lights. Simultaneous connections depend on the hardware.
