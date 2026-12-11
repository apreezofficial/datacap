import Foundation
import BackgroundTasks
import UserNotifications
#if canImport(DataCapCore)
import DataCapCore
#endif

/// Best-effort background refresh. iOS decides when (typically every 15+ min, less if the phone is idle,
/// in Low Power Mode, or you force-quit the app). It cannot run continuously.
enum BackgroundWork {
    static let taskID = "com.apreezofficial.datacap.phone.refresh"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskID, using: nil) { task in
            nonisolated(unsafe) let t = task
            schedule()   // always queue the next one first
            let work = Task {
                await run()
                t.setTaskCompleted(success: true)
            }
            t.expirationHandler = { work.cancel() }
        }
    }

    static func schedule() {
        let r = BGAppRefreshTaskRequest(identifier: taskID)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }

    static func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Samples the phone's cellular counter and checks the Mac's state; notifies on a new warning/cap.
    static func run() async {
        await MainActor.run { let m = CellularMeter(); m.sample() }
        let d = UserDefaults.standard
        guard let host = d.string(forKey: "host"), let token = d.string(forKey: "token"), !token.isEmpty,
              let url = URL(string: "http://\(host)/status") else { return }
        var r = URLRequest(url: url); r.timeoutInterval = 10
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, _) = try? await URLSession.shared.data(for: r) else { return }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        guard let s = try? dec.decode(UsageSnapshot.self, from: data) else { return }
        let step = max(100_000_000, s.notifyStepBytes ?? 1_000_000_000)
        let level = (s.totalBytes / step) * step
        let gbKey = "lastLevel"
        let gbDay = d.string(forKey: gbKey + "Day") ?? ""
        let seen = gbDay == CellularMeter.today() ? Int64(d.integer(forKey: gbKey)) : 0
        if level > seen && !s.demoMode {
            d.set(Int(level), forKey: gbKey); d.set(CellularMeter.today(), forKey: gbKey + "Day")
            if s.capState == .ok {
                let g = UNMutableNotificationContent()
                g.title = "Mac used \(DataCapFormat.bytes(level)) today"
                g.body = "\(DataCapFormat.bytes(s.totalBytes)) of \(DataCapFormat.bytes(s.capBytes))."
                g.sound = .default
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: g, trigger: nil))
            }
        }
        let key = "lastNotified"
        let day = CellularMeter.today()
        let last = d.string(forKey: key) ?? ""
        let now = "\(day):\(s.capState.rawValue)"
        guard now != last, s.capState != .ok else { if s.capState == .ok { d.set("", forKey: key) }; return }
        d.set(now, forKey: key)
        let c = UNMutableNotificationContent()
        c.title = s.capState == .capReached ? "Mac data cap reached" : "Mac data warning"
        c.body = "\(DataCapFormat.bytes(s.totalBytes)) used of \(DataCapFormat.bytes(s.capBytes))" + (s.connectionBlocked ? " — connection blocked." : ".")
        c.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}
