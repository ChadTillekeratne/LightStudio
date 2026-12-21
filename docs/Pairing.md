# Pairing

Scan refreshes known mesh devices and requests status from lights on the existing network. Use Add to include a discovered device. A fresh install without an existing network generates independent local keys. No Desktop account, cloud service or phone is needed for the experimental pairing path.

For a new unprovisioned light, enable its Bluetooth pairing mode, open Manage Lights and choose Pair next to the matching device. Confirm only a device you own in a trusted physical environment. Advertising a Bluetooth Mesh provisioning service does not prove a device is an amaran light. The current implementation supports in-band public keys without an out-of-band verification code. It declines devices that advertise additional authentication requirements. Pairing shares credentials with the selected device. Do not reset previously working fixtures to test this.

After enrollment, keep the light powered while the proxy connects, configures the application key and binds the primary vendor model. If configuration is pending, use Scan to retry. This has been simulated, not validated with a factory-new fixture. Fixtures already provisioned on a different network cannot be adopted by scanning. This app does not perform remote factory resets.
