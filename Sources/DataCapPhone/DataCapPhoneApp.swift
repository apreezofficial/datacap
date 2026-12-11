import SwiftUI
import Network
import UserNotifications
#if canImport(DataCapCore)
import DataCapCore
#endif

// iPhone companion. Add these files + DataCapCore/Snapshot.swift to a new iOS App target in Xcode.
// Info.plist: NSLocalNetworkUsageDescription, NSBonjourServices = [_datacap._tcp]

@main struct DataCapPhoneApp: App {
    init() { BackgroundWork.register(); BackgroundWork.requestNotifications() }
    var body: some Scene { WindowGroup { PhoneView() } }
}

@MainActor final class PhoneModel: ObservableObject {
    @Published var host = UserDefaults.standard.string(forKey: "host") ?? ""   // e.g. 192.168.1.20:PORT
    @Published var token = UserDefaults.standard.string(forKey: "token") ?? ""
    @Published var snap: UsageSnapshot?
    @Published var lastSync: Date?
    @Published var error: String?
    @Published var code = ""
    @Published var found: [NWBrowser.Result] = []
    private var browser: NWBrowser?

    func browse() {
        let b = NWBrowser(for: .bonjour(type: dataCapBonjourType, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] r, _ in Task { @MainActor in self?.found = Array(r) } }
        b.stateUpdateHandler = { [weak self] s in
            if case .failed(let e) = s { Task { @MainActor in self?.error = "Local network discovery failed: \(e)" } }
        }
        b.start(queue: .main); browser = b
    }
    /// Resolves a Bonjour result to host:port by opening a connection.
    func choose(_ r: NWBrowser.Result) {
        let c = NWConnection(to: r.endpoint, using: .tcp)
        c.stateUpdateHandler = { [weak self] st in
            if case .ready = st, case let .hostPort(h, p)? = c.currentPath?.remoteEndpoint {
                var hs = "\(h)"; if let i = hs.firstIndex(of: "%") { hs = String(hs[..<i]) }
                Task { @MainActor in self?.host = "\(hs):\(p.rawValue)"; UserDefaults.standard.set(self?.host, forKey: "host") }
                c.cancel()
            } else if case .failed = st { Task { @MainActor in self?.error = "Could not reach Mac (local network blocked? Personal Hotspot may isolate clients)." }; c.cancel() }
        }
        c.start(queue: .main)
    }
    func pair() async {
        guard let url = URL(string: "http://\(host)/pair") else { return }
        var r = URLRequest(url: url); r.httpMethod = "POST"; r.timeoutInterval = 6
        r.httpBody = try? JSONEncoder().encode(PairRequest(code: code, deviceName: "iPhone"))
        do {
            let (d, resp) = try await URLSession.shared.data(for: r)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { error = "Pairing rejected: wrong or expired code."; return }
            token = try JSONDecoder().decode(PairResponse.self, from: d).token
            UserDefaults.standard.set(token, forKey: "token"); error = nil; await refresh()
        } catch { self.error = "Can't reach Mac at \(host): \(error.localizedDescription)" }
    }
    func refresh() async {
        guard !token.isEmpty, let url = URL(string: "http://\(host)/status") else { return }
        var r = URLRequest(url: url); r.timeoutInterval = 6
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        do {
            let (d, resp) = try await URLSession.shared.data(for: r)
            if (resp as? HTTPURLResponse)?.statusCode == 401 { error = "Pairing no longer valid — pair again."; token = ""; return }
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            snap = try dec.decode(UsageSnapshot.self, from: d); lastSync = Date(); error = nil
        } catch {
            self.error = "Sync failed (Mac asleep, disconnected, or hotspot blocks local access): \(error.localizedDescription)"
            if let r = found.first { choose(r) }   // re-find the Mac (its address may have changed); next poll retries
        }
    }
}

struct PhoneView: View {
    @StateObject var m = PhoneModel()
    @StateObject var cell = CellularMeter()
    @Environment(\.scenePhase) var phase
    var body: some View {
        NavigationStack {
            List {
                if let e = m.error { Section { Text(e).foregroundStyle(.orange) } }
                if m.token.isEmpty { pairing } else if let s = m.snap { usage(s) } else { Text("Syncing…") }
                Section("Alerts") {
                    Button("Send test notification (in 5 s — leave the app)") {
                        let c = UNMutableNotificationContent(); c.title = "DataCap test"; c.body = "If you can read this, phone alerts work."; c.sound = .default
                        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "test", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
                    }
                }
                Section("This iPhone — cellular interface today") {
                    if cell.available {
                        LabeledContent("Total", value: DataCapFormat.bytes(cell.state.rx + cell.state.tx))
                        LabeledContent("Download", value: DataCapFormat.bytes(cell.state.rx))
                        LabeledContent("Upload", value: DataCapFormat.bytes(cell.state.tx))
                    } else { Text("No cellular interface found (cellular off or unavailable).").foregroundStyle(.orange) }
                    Text("Measures all traffic on this phone's cellular interface, including Personal Hotspot traffic from your Mac, so don't add it to the Mac total. It is not your carrier's bill, and counts can miss usage if the phone reboots or is idle for a long time.").font(.caption)
                }
            }
            .navigationTitle("DataCap")
            .refreshable { await m.refresh() }
            .onChange(of: phase) { _, p in if p == .active { cell.sample(); Task { await m.refresh() } } else if p == .background { BackgroundWork.schedule() } }
            .task { cell.start(); m.browse(); while true { await m.refresh(); try? await Task.sleep(for: .seconds(10)) } }
        }
    }
    var pairing: some View {
        Section("Pair with Mac") {
            ForEach(m.found, id: \.endpoint) { r in Button("\(String(describing: r.endpoint))") { m.choose(r) } }
            TextField("Mac address host:port", text: $m.host).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("6-digit code", text: $m.code).keyboardType(.numberPad)
            Button("Pair") { Task { await m.pair() } }
        }
    }
    func usage(_ s: UsageSnapshot) -> some View {
        Group {
            Section("Mac usage today (\(s.networkName))") {
                LabeledContent("Total", value: DataCapFormat.bytes(s.totalBytes))
                LabeledContent("Download", value: DataCapFormat.bytes(s.downloadBytes))
                LabeledContent("Upload", value: DataCapFormat.bytes(s.uploadBytes))
                LabeledContent("Remaining", value: DataCapFormat.bytes(s.remainingBytes))
                ProgressView(value: min(1, Double(s.totalBytes) / Double(max(1, s.capBytes))))
            }
            Section("State") {
                LabeledContent("Cap", value: s.capState == .capReached ? "Cap reached" : s.capState == .warned ? "Warning" : "OK")
                LabeledContent("Connection", value: s.connectionBlocked ? "Blocked" : "Open")
                if s.demoMode { Text("Demo mode on") }
                if let t = m.lastSync { LabeledContent("Last synced", value: t.formatted(date: .omitted, time: .standard)) }
                Text("Updates only while this app is open and the Mac is reachable. Not a background alert.").font(.caption)
            }
        }
    }
}
