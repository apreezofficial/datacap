# DataCap

## Mac menu bar app (built, working)
`./scripts/package-mac.sh` → `dist/DataCap.app`. Open it; it lives in the menu bar.
- Pick interface (Wi-Fi `en0` for a hotspot) and "Use current" to meter only the hotspot SSID. Needs Location permission to read the SSID; failures show in the menu.
- 64-bit counters via sysctl; baseline, reset and reconnect handling; persisted in `~/Library/Application Support/DataCap`. Decimal GB, midnight reset.
- Warn at 2 GB (one notification). At 5 GB: Wi-Fi radio is powered off (CoreWLAN, fallback `networksetup`). Powering off, not just disassociating, avoids auto-reconnect; a watchdog re-cuts if it comes back. "Cap reached" and "Connection blocked" are separate; Resume turns Wi-Fi back on and stops re-cutting. Next day auto-restores.
- **Unverified:** the real cutoff was not tested live on this Mac (it would drop the connection). Test with Demo mode.
- Cutoff only handles Wi-Fi interfaces. USB/Bluetooth tether is reported as not blocked.
- Demo mode: 10 MB warn / 25 MB cap, with +5/+50 MB simulate buttons.
- Processes list uses `nettop`, best-effort, separate from the cap.

## iPhone companion (source written, not built)
`Sources/DataCapPhone` + `Sources/DataCapCore/Snapshot.swift`: create an iOS App in Xcode, add these files, set Info.plist `NSLocalNetworkUsageDescription` and `NSBonjourServices` = `_datacap._tcp`. Pair with the 6-digit code (5 min) in the Mac menu; later syncs use a bearer token. Sync is plain HTTP on the LAN, polled while the app is open. Verify Personal Hotspot separately on real devices; failures show in-app. LAN cannot deliver an alert after the Mac disconnects or wake a suspended app.

## Optional APNs relay (design only)
Mac POSTs `{event,total}` to a relay URL (`defaults write com.apreezofficial.datacap relayURL <url>`) before cutting; relay holds the APNs key and pushes to the iPhone's device token. Fire-and-forget; cutoff never waits on it.

## iPhone cellular monitoring (not implemented — see CELLULAR.md)
