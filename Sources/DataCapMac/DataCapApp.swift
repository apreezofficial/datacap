import SwiftUI
import DataCapCore

@main
struct DataCapApp: App {
    @StateObject private var m = Monitor()
    var body: some Scene {
        MenuBarExtra {
            MenuView(m: m)
        } label: {
            Label(DataCapFormat.bytes(m.total), systemImage: m.day.blocked ? "wifi.slash" : (m.day.capReached ? "exclamationmark.triangle" : "arrow.up.arrow.down"))
                .task { m.start() }
        }
        .menuBarExtraStyle(.window)
    }
    init() { }
    // Monitor starts from MenuBarExtra label task below
}

struct MenuView: View {
    @ObservedObject var m: Monitor
    @State private var showSettings = false
    @State private var customGB = 3.0
    func gb(_ b: Binding<Int64>) -> Binding<Double> {
        Binding(get: { Double(b.wrappedValue) / 1e9 }, set: { b.wrappedValue = Int64(($0 * 1e9).rounded()) })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DataCap").font(.headline) + Text(m.settings.demoMode ? "  DEMO" : "").font(.caption).foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Measuring: \(m.networkLabel) · \(m.settings.interface)").font(.caption)
                Text(m.measuring ? "● counting" : "○ not counting (not on metered network)").font(.caption).foregroundStyle(.secondary)
                if let s = m.currentSSID { Text("Connected to: \(s)").font(.caption).foregroundStyle(.secondary) }
            }
            if let p = m.ssidProblem { warning(p) }
            if m.interfaceMissing { warning("Interface \(m.settings.interface) not found.") }
            Divider()
            row("Download", DataCapFormat.bytes(m.day.rx))
            row("Upload", DataCapFormat.bytes(m.day.tx))
            row("Today", DataCapFormat.bytes(m.total), bold: true)
            row("Remaining", "\(DataCapFormat.bytes(m.remaining)) of \(DataCapFormat.bytes(m.cap))")
            ProgressView(value: min(1, Double(m.total) / Double(max(1, m.cap))))
            Text("Warn at \(DataCapFormat.bytes(m.warn))").font(.caption).foregroundStyle(.secondary)
            HStack {
                badge(m.day.capReached ? "Cap reached" : (m.day.warned ? "Warning level" : "Under budget"), m.day.capReached ? .red : (m.day.warned ? .orange : .green))
                badge(m.day.blocked ? "Connection blocked" : "Connection open", m.day.blocked ? .red : .gray)
            }
            if let e = m.blockError { warning(e) }
            if m.day.capReached {
                Button("Resume (turn Wi-Fi back on)") { m.resume() }
            }
            Divider()
            Text("Top processes (best-effort, not used for cap)").font(.caption).foregroundStyle(.secondary)
            if m.processes.isEmpty { Text("sampling…").font(.caption) }
            ForEach(m.processes) { p in HStack { Text(p.name).lineLimit(1); Spacer(); Text(DataCapFormat.bytes(p.bytes)) }.font(.caption) }
            Divider()
            Text("Settings & pairing").font(.subheadline.bold())
            settings
            HStack { Button("Quit") { NSApplication.shared.terminate(nil) }; Spacer() }
        }
        .padding(12).frame(width: 320)
    }

    @ViewBuilder var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Interface", selection: $m.settings.interface) {
                ForEach(InterfaceCounters.hardwarePorts(), id: \.device) { Text("\($0.name) (\($0.device))").tag($0.device) }
            }
            HStack {
                Text("Network: \(m.settings.meteredSSID.isEmpty ? "any" : m.settings.meteredSSID)").font(.caption)
                Spacer()
                Button("Use current") { m.useCurrentNetwork() }.disabled(m.currentSSID == nil)
                Button("Any") { m.settings.meteredSSID = "" }
            }
            Text("Alerts").font(.caption.bold())
            Stepper("Warn at \(DataCapFormat.bytes(m.settings.warnBytes))", value: gb($m.settings.warnBytes), in: 0.5...50, step: 0.5)
            Stepper("Cap (cut off) at \(DataCapFormat.bytes(m.settings.capBytes))", value: gb($m.settings.capBytes), in: 0.5...100, step: 0.5)
            Stepper("Notify every \(DataCapFormat.bytes(m.notifyStep))", value: gb(Binding(get: { m.notifyStep }, set: { m.settings.notifyStep = $0 })), in: 0.1...10, step: 0.1)
            ForEach(m.settings.customAlerts ?? [], id: \.self) { c in
                HStack { Text("Also alert at \(DataCapFormat.bytes(c))").font(.caption); Spacer()
                    Button("Remove") { m.settings.customAlerts = (m.settings.customAlerts ?? []).filter { $0 != c } } }
            }
            HStack {
                Stepper("Custom: \(String(format: "%.1f", customGB)) GB", value: $customGB, in: 0.1...100, step: 0.5)
                Button("Add") {
                    let b = Int64(customGB * 1e9)
                    var l = m.settings.customAlerts ?? []; if !l.contains(b) { l.append(b) }
                    m.settings.customAlerts = l
                }
            }
            Toggle("Demo mode (10 MB warn / 25 MB cap)", isOn: $m.settings.demoMode)
            if m.settings.demoMode {
                Stepper("Demo warn \(m.settings.demoWarnBytes / 1_000_000) MB", value: $m.settings.demoWarnBytes, in: 1_000_000...1_000_000_000, step: 5_000_000)
                Stepper("Demo cap \(m.settings.demoCapBytes / 1_000_000) MB", value: $m.settings.demoCapBytes, in: 2_000_000...1_000_000_000, step: 5_000_000)
                HStack { Button("+5 MB") { m.simulate(mb: 5) }; Button("+50 MB") { m.simulate(mb: 50) } }
            }
            Button("Send test notification") { m.notify("DataCap test", "If you can read this, Mac alerts work.") }
            Button("Reset today") { m.resetToday() }
            Divider()
            Text("iPhone pairing · server \(m.serverStatus)").font(.caption)
            if let c = m.pairCode { Text("Code: \(c)  (5 min)").font(.title3.monospacedDigit()) }
            HStack { Button("New pairing code") { m.startPairing() }; Button("Unpair all (\(m.paired.count))") { m.unpairAll() } }
            Text("Notifications: \(m.notifyStatus)").font(.caption2).foregroundStyle(.secondary)
        }.padding(.top, 6)
    }
    func row(_ a: String, _ b: String, bold: Bool = false) -> some View {
        HStack { Text(a); Spacer(); Text(b).monospacedDigit().fontWeight(bold ? .bold : .regular) }
    }
    func warning(_ t: String) -> some View { Text("⚠︎ \(t)").font(.caption).foregroundColor(.orange).fixedSize(horizontal: false, vertical: true) }
    func badge(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2).background(c.opacity(0.25)).clipShape(Capsule())
    }
}
