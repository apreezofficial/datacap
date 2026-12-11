# DataCap

Daily data budget for a Mac that uses an iPhone Personal Hotspot. The Mac menu bar app counts bytes on the hotspot connection, warns at 2 GB and cuts Wi-Fi at 5 GB. The iPhone app shows the Mac's usage and the phone's own cellular usage.

| iPhone (APDataCap) | Mac menu bar |
|---|---|
| <img src="docs/screenshots/iphone.png" width="300"> | <img src="docs/screenshots/mac-menu.png" width="300"> |

## Build
- Mac: `./scripts/package-mac.sh` → `dist/DataCap.app`
- iPhone: open `DataCap.xcodeproj`, scheme `DataCapPhone`, choose your Team, run on a device.

## Honest limits
- The cutoff powers the Wi-Fi radio off; it has only been tested in demo mode logic, not against a real 5 GB cap.
- The iPhone refreshes in the background only when iOS allows (roughly every 15+ minutes); no instant push without a paid Apple Developer account and relay.
- Phone cellular usage reads the cellular interface counter, so it includes hotspot traffic. Don't add it to the Mac total.

Full details: [docs/README.md](docs/README.md), [docs/CELLULAR.md](docs/CELLULAR.md).
