import Foundation
import Darwin

/// Counts bytes on the iPhone's cellular interface (pdp_ip0) using public getifaddrs counters.
/// What this measures: all traffic through the phone's cellular interface since the last sample,
/// INCLUDING Personal Hotspot traffic from your Mac. It is not a carrier bill and is not per-app.
/// Counters are 32-bit (wrap at 4.29 GB) and reset on reboot; we sample often and handle both.
/// Bytes used while the app is closed are picked up at the next launch (the counter keeps running),
/// unless the phone rebooted or the counter wrapped more than once in between.
@MainActor
final class CellularMeter: ObservableObject {
    struct State: Codable {
        var day = ""; var rx: Int64 = 0; var tx: Int64 = 0
        var lastRx: UInt32? = nil; var lastTx: UInt32? = nil; var boot: Int = 0
    }
    @Published var state: State
    @Published var available = true
    private var timer: Timer?
    private let key = "cellular.state"

    init() {
        if let d = UserDefaults.standard.data(forKey: key), let s = try? JSONDecoder().decode(State.self, from: d) { state = s }
        else { state = State() }
    }

    func start() {
        sample()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in Task { @MainActor in self?.sample() } }
    }

    nonisolated static func today() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f.string(from: Date())
    }
    nonisolated static func bootTime() -> Int {
        var tv = timeval(); var size = MemoryLayout<timeval>.size
        var mib: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        sysctl(&mib, 2, &tv, &size, nil, 0)
        return tv.tv_sec
    }
    nonisolated static func read() -> (rx: UInt32, tx: UInt32)? {
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let first = ifap else { return nil }
        defer { freeifaddrs(ifap) }
        var p: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = p {
            let name = String(cString: cur.pointee.ifa_name)
            if name == "pdp_ip0", let addr = cur.pointee.ifa_addr, Int32(addr.pointee.sa_family) == AF_LINK, let data = cur.pointee.ifa_data {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                return (d.ifi_ibytes, d.ifi_obytes)
            }
            p = cur.pointee.ifa_next
        }
        return nil
    }

    func sample() {
        let t = Self.today()
        if state.day != t { state.day = t; state.rx = 0; state.tx = 0 }   // midnight reset; keep baseline
        guard let c = Self.read() else { available = false; return }
        available = true
        let boot = Self.bootTime()
        if let lr = state.lastRx, let lt = state.lastTx, abs(boot - state.boot) < 5 {
            state.rx += Int64(c.rx &- lr)   // wrapping subtraction handles one 32-bit wrap
            state.tx += Int64(c.tx &- lt)
        } else if state.lastRx != nil {
            state.rx += Int64(c.rx); state.tx += Int64(c.tx)   // rebooted: counter restarted at 0
        }
        state.lastRx = c.rx; state.lastTx = c.tx; state.boot = boot
        if let d = try? JSONEncoder().encode(state) { UserDefaults.standard.set(d, forKey: key) }
    }
}
