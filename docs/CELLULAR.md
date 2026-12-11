# iPhone cellular monitoring (not implemented)
Public APIs give no per-app or system cellular counters in the background. Reliable metering needs a Network Extension packet tunnel (VPN):
- Paid Apple Developer account; Network Extension capability (Packet Tunnel Provider) on app + extension, App Group.
- A VPN server you operate (WireGuard/IKEv2-style endpoint), and its privacy implications: traffic routes through it.
- Label: "cellular traffic through VPN" only. Excludes traffic outside the tunnel, carrier overhead and Personal Hotspot data; never add the Mac counter to a carrier total. No system-wide cutoff is possible.

## What the app does now (no VPN)
`CellularMeter` reads the public `getifaddrs` counters for `pdp_ip0` (the cellular interface) and keeps a daily total. It counts ALL traffic on that interface, including Personal Hotspot traffic from the Mac, so never add it to the Mac total. 32-bit counters wrap at 4.29 GB and reset on reboot; usage while the app is closed is picked up on the next launch unless the phone rebooted or wrapped twice. Not a carrier bill, not per-app, no cutoff.
