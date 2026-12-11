# DataCap

Daily data budget for a Mac that uses an iPhone Personal Hotspot. The Mac menu bar app counts bytes on the hotspot connection, warns at 2 GB and cuts Wi-Fi at 5 GB. The iPhone app shows the Mac's usage and the phone's own cellular usage.

## Why this exists

One day my carrier's app said I had used **62.35 GB** of mobile data. I had no idea where it went. The hourly breakdown showed single hours of 28.8 GB and 16.57 GB, and nothing on my phone or Mac could tell me which device or app was responsible.

<img src="docs/screenshots/carrier-60gb.png" width="300">

(Account details cropped out.) So I built DataCap: it measures the Mac's traffic on the hotspot connection and the phone's own cellular traffic separately, so I can see which one is eating the data. It sends a notification each time the day passes another whole GB, a stronger warning at 2 GB (by default), and cuts the hotspot at the cap (5 GB by default). It is open source.

DataCap does not explain the carrier's number by itself. It only counts what it sees from the day you start running it, and the carrier's figure may include things it can't measure.

## Screenshots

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
