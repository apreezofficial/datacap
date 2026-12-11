# DataCap

**Check your carrier's data numbers yourself.** DataCap is a free, open-source macOS menu bar app and iOS app that measure your own data usage, tell you every time you use another GB, and show how much of it is download and how much is upload.

- **Mac:** counts bytes sent and received on your hotspot connection, with a daily total, a remaining budget, and a list of the apps using the most data right now. It refreshes every 2 seconds.
- **iPhone:** shows the Mac's usage and your phone's own cellular usage, so you can compare the two against what your carrier reports.
- **Alerts:** a notification for every GB (or any step you choose), custom thresholds, a stronger warning, and an automatic cutoff of the Mac's Wi-Fi at your daily cap.
- **Private:** your usage is stored on your own devices. Nothing is sent to a server.

## Why this exists

One day my carrier's app said I had used **62.35 GB** of mobile data. I had no idea where it went. The hourly breakdown showed single hours of 28.8 GB and 16.57 GB, and I had no way to check it. Nothing on my phone or Mac could tell me which device or app was responsible, or whether the number was right.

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
