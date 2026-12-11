# iPhone cellular monitoring (not implemented)
Public APIs give no per-app or system cellular counters in the background. Reliable metering needs a Network Extension packet tunnel (VPN):
- Paid Apple Developer account; Network Extension capability (Packet Tunnel Provider) on app + extension, App Group.
- A VPN server you operate (WireGuard/IKEv2-style endpoint), and its privacy implications: traffic routes through it.
- Label: "cellular traffic through VPN" only. Excludes traffic outside the tunnel, carrier overhead and Personal Hotspot data; never add the Mac counter to a carrier total. No system-wide cutoff is possible.
