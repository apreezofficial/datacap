import Foundation
import SwiftUI
import CoreWLAN
import CoreLocation
import UserNotifications
import AppKit
import ServiceManagement
import DataCapCore

struct ProcUsage: Identifiable { let id: String; let name: String; let bytes: Int64 }

@MainActor
final class Monitor: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var settings: Settings { didSet { Store.save("settings.json", settings) } }
    @Published var day: DayState
    @Published var currentSSID: String? = nil
    @Published var ssidProblem: String? = nil
    @Published var interfaceMissing = false
    @Published var interfaceUp = true
    @Published var blockError: String? = nil
    @Published var notifyStatus = "unknown"
    @Published var processes: [ProcUsage] = []
    @Published var pairCode: String? = nil
    @Published var pairCodeExpiry: Date? = nil
    @Published var paired: [Paired]
    @Published var serverStatus = "starting"
    @Published var measuring = false

    private var timer: Timer?
    private let loc = CLLocationManager()
    private var lastProc: [String: Int64] = [:]
    private var procTick = 0
    let server = SyncServer()

    override init() {
        settings = Store.load("settings.json", Settings.self) ?? Settings()
        day = Store.load("day.json", DayState.self) ?? DayState(day: Store.today())
        paired = Store.load("paired.json", [Paired].self) ?? []
        super.init()
        loc.delegate = self
        server.monitor = self
        NotificationCenter.default.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.day.lastRx = nil; self?.day.lastTx = nil; self?.tick() }
        }
    }

    func start() {
        requestLocation()
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] ok, err in
            Task { @MainActor in self?.notifyStatus = ok ? "allowed" : "denied — enable in System Settings ▸ Notifications" }
        }
        server.start()
        try? SMAppService.mainApp.register()   // start at login so the phone can always reconnect
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    // MARK: derived
    var warn: Int64 { settings.demoMode ? settings.demoWarnBytes : settings.warnBytes }
    var cap: Int64 { settings.demoMode ? settings.demoCapBytes : settings.capBytes }
    var total: Int64 { day.rx + day.tx }
    var remaining: Int64 { max(0, cap - total) }
    var networkLabel: String {
        settings.meteredSSID.isEmpty ? "any network on \(settings.interface)" : settings.meteredSSID
    }
    var capState: UsageSnapshot.CapState { day.capReached ? .capReached : (day.warned ? .warned : .ok) }

    func snapshot() -> UsageSnapshot {
        UsageSnapshot(networkName: networkLabel, interfaceName: settings.interface, uploadBytes: day.tx,
                      downloadBytes: day.rx, warnBytes: warn, capBytes: cap, capState: capState,
                      connectionBlocked: day.blocked, demoMode: settings.demoMode, generatedAt: Date(), notifyStepBytes: notifyStep)
    }

    // MARK: Wi-Fi / location
    func requestLocation() {
        let s = loc.authorizationStatus
        if s == .notDetermined { loc.requestWhenInUseAuthorization() }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.tick() }
    }
    private var isWifi: Bool { CWWiFiClient.shared().interface(withName: settings.interface) != nil }

    private func refreshSSID() {
        guard let wi = CWWiFiClient.shared().interface(withName: settings.interface) else {
            currentSSID = nil; ssidProblem = nil; return   // not a Wi-Fi interface
        }
        let status = loc.authorizationStatus
        if status == .denied || status == .restricted {
            ssidProblem = "Location permission denied — Wi-Fi name unreadable. Allow DataCap in System Settings ▸ Privacy & Security ▸ Location Services."
            currentSSID = nil; return
        }
        if status == .notDetermined { ssidProblem = "Waiting for Location permission (needed to read the Wi-Fi name)."; currentSSID = nil; return }
        if wi.powerOn() == false { currentSSID = nil; ssidProblem = nil; return }
        if let s = wi.ssid() { currentSSID = s; ssidProblem = nil }
        else { currentSSID = nil; ssidProblem = wi.serviceActive() ? "Connected, but macOS returned no Wi-Fi name (permission or redacted)." : nil }
    }

    func useCurrentNetwork() {
        if let s = currentSSID { settings.meteredSSID = s; day.lastRx = nil; day.lastTx = nil }
    }

    // MARK: tick
    func tick() {
        rolloverIfNeeded()
        refreshSSID()
        let counters = InterfaceCounters.read()
        guard let c = counters[settings.interface] else {
            interfaceMissing = true; measuring = false; day.lastRx = nil; day.lastTx = nil; persist(); return
        }
        interfaceMissing = false
        interfaceUp = c.isUp
        let onMetered: Bool
        if settings.meteredSSID.isEmpty { onMetered = c.isUp }
        else if let s = currentSSID { onMetered = c.isUp && s == settings.meteredSSID }
        else { onMetered = false }
        measuring = onMetered
        if !onMetered {
            day.lastRx = nil; day.lastTx = nil   // re-baseline when we come back; don't count other-network bytes
        } else if let lr = day.lastRx, let lt = day.lastTx {
            // Counter reset (reboot / interface re-created): current < last → count what's there now.
            day.rx += Int64(c.rx >= lr ? c.rx - lr : c.rx)
            day.tx += Int64(c.tx >= lt ? c.tx - lt : c.tx)
            day.lastRx = c.rx; day.lastTx = c.tx
        } else {
            day.lastRx = c.rx; day.lastTx = c.tx   // fresh baseline, nothing counted
        }
        evaluateThresholds()
        enforceBlock(onMetered: onMetered)
        persist()
        procTick += 1
        if procTick % 5 == 1 { sampleProcesses() }
    }

    private func persist() { Store.save("day.json", day) }

    private func rolloverIfNeeded() {
        let t = Store.today()
        if day.day != t {
            let wasBlocked = day.blocked
            day = DayState(day: t)
            if wasBlocked { setWiFiPower(true) }   // new day: restore the connection we cut
        }
    }

    private func evaluateThresholds() {
        let wasWarned = day.warned, wasCap = day.capReached
        defer { notifyPerGB(suppress: (!wasWarned && day.warned) || (!wasCap && day.capReached)) }
        if !day.warned && total >= warn {
            day.warned = true
            notify("DataCap: \(DataCapFormat.bytes(warn)) used", "\(DataCapFormat.bytes(total)) used on \(networkLabel). Cap is \(DataCapFormat.bytes(cap)).")
        }
        if !day.capReached && total >= cap {
            day.capReached = true
            day.blocked = false
            day.resumed = false
            notify("DataCap: cap reached", "\(DataCapFormat.bytes(total)) used — cutting \(settings.interface).")
            Task { await server.pushToRelay(event: "cap_reached", snapshot: snapshot()) } // best-effort, never gates cutoff
            cutConnection()
        }
    }

    var notifyStep: Int64 { max(100_000_000, settings.notifyStep ?? 1_000_000_000) }

    /// One notification each time the daily total passes another multiple of the chosen step (real mode only),
    /// plus any custom one-off thresholds. Step alerts are suppressed on the tick where the warning/cap already fired.
    private func notifyPerGB(suppress: Bool) {
        guard !settings.demoMode else { return }
        let step = notifyStep
        let level = (total / step) * step
        if level > (day.notifiedBytes ?? 0) {
            day.notifiedBytes = level
            if !suppress {
                notify("DataCap: \(DataCapFormat.bytes(level)) used today", "\(DataCapFormat.bytes(total)) on \(networkLabel). \(DataCapFormat.bytes(remaining)) left of \(DataCapFormat.bytes(cap)).")
            }
        }
        var fired = day.firedCustom ?? []
        for c in (settings.customAlerts ?? []).sorted() where total >= c && !fired.contains(c) {
            fired.append(c)
            notify("DataCap alert: \(DataCapFormat.bytes(c))", "You asked to be told at \(DataCapFormat.bytes(c)). Used \(DataCapFormat.bytes(total)) today.")
        }
        day.firedCustom = fired
    }

    // MARK: cutoff
    /// Wi-Fi: power the radio off (stays off, unlike disassociate which auto-reconnects).
    private func cutConnection() {
        guard let wi = CWWiFiClient.shared().interface(withName: settings.interface) else {
            blockError = "\(settings.interface) is not a Wi-Fi interface; this build can only cut Wi-Fi. Cap is reached but nothing was blocked."
            return
        }
        do {
            try wi.setPower(false)
            day.blocked = true; blockError = nil
        } catch {
            let r = Shell.run("/usr/sbin/networksetup", ["-setairportpower", settings.interface, "off"])
            if r.status == 0, !r.out.contains("Error") { day.blocked = true; blockError = nil }
            else { blockError = "Could not turn Wi-Fi off: \(error.localizedDescription) \(r.out)" }
        }
    }

    /// Watchdog: if the cap is reached and the user hasn't resumed, keep the radio off / re-cut if it came back.
    private func enforceBlock(onMetered: Bool) {
        guard day.capReached, !day.resumed else { return }
        if let wi = CWWiFiClient.shared().interface(withName: settings.interface) {
            if wi.powerOn() { cutConnection() } else { day.blocked = true }
        }
    }

    private func setWiFiPower(_ on: Bool) {
        guard let wi = CWWiFiClient.shared().interface(withName: settings.interface) else { return }
        do { try wi.setPower(on) } catch { _ = Shell.run("/usr/sbin/networksetup", ["-setairportpower", settings.interface, on ? "on" : "off"]) }
    }

    func resume() {
        day.resumed = true; day.blocked = false; blockError = nil
        setWiFiPower(true)
        day.lastRx = nil; day.lastTx = nil
        persist()
    }

    func resetToday() { let w = day.blocked; day = DayState(day: Store.today()); if w { setWiFiPower(true) }; persist() }
    func simulate(mb: Int64) { day.rx += mb * 1_000_000; evaluateThresholds(); enforceBlock(onMetered: true); persist() }

    func notify(_ title: String, _ body: String) {
        let c = UNMutableNotificationContent(); c.title = title; c.body = body; c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    // MARK: processes (best-effort; separate from the cap total)
    private func sampleProcesses() {
        Task.detached {
            let r = Shell.run("/usr/bin/nettop", ["-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out"])
            var cur: [String: Int64] = [:]
            for line in r.out.split(separator: "\n").dropFirst() {
                let f = line.split(separator: ",", omittingEmptySubsequences: false)
                guard f.count >= 3, let i = Int64(f[1]), let o = Int64(f[2]) else { continue }
                cur[String(f[0])] = i + o
            }
            await MainActor.run {
                var list: [ProcUsage] = []
                for (k, v) in cur {
                    let d = v - (self.lastProc[k] ?? v)
                    if d > 0 {
                        let name = k.split(separator: ".").dropLast().joined(separator: ".")
                        list.append(ProcUsage(id: k, name: name.isEmpty ? k : name, bytes: d))
                    }
                }
                self.lastProc = cur
                self.processes = Array(list.sorted { $0.bytes > $1.bytes }.prefix(6))
            }
        }
    }

    // MARK: pairing
    func startPairing() {
        pairCode = String(format: "%06d", Int.random(in: 0...999_999))
        pairCodeExpiry = Date().addingTimeInterval(300)
    }
    func consumePairCode(_ code: String, device: String) -> String? {
        guard let c = pairCode, let e = pairCodeExpiry, Date() < e, c == code else { return nil }
        pairCode = nil; pairCodeExpiry = nil
        let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        paired.append(Paired(name: device, token: token)); Store.save("paired.json", paired)
        return token
    }
    func isAuthorized(_ token: String) -> Bool { paired.contains { $0.token == token } }
    func unpairAll() { paired = []; Store.save("paired.json", paired) }
}
