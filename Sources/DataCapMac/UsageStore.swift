import Foundation
import DataCapCore

struct Settings: Codable {
    var interface = "en0"
    var meteredSSID = ""          // empty = count the interface regardless of network name
    var warnBytes: Int64 = 2_000_000_000
    var capBytes: Int64 = 5_000_000_000
    var demoMode = false
    var notifyStep: Int64? = nil        // bytes between "you used N GB" alerts (default 1 GB)
    var customAlerts: [Int64]? = nil    // extra one-off daily alert thresholds, in bytes
    var demoWarnBytes: Int64 = 10_000_000   // 10 MB
    var demoCapBytes: Int64 = 25_000_000    // 25 MB
}

struct DayState: Codable {
    var day = ""
    var rx: Int64 = 0
    var tx: Int64 = 0
    var warned = false
    var capReached = false
    var blocked = false
    var resumed = false
    var notifiedBytes: Int64? = nil
    var firedCustom: [Int64]? = nil
    var gbNotified: Int64? = nil   // highest whole decimal GB already announced today
    var lastRx: UInt64? = nil   // baseline; nil = take a fresh baseline next sample
    var lastTx: UInt64? = nil
}

struct Paired: Codable { var name: String; var token: String }

enum Store {
    static let dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DataCap", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    static func load<T: Decodable>(_ name: String, _ type: T.Type) -> T? {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }
    static func save<T: Encodable>(_ name: String, _ v: T) {
        if let d = try? JSONEncoder().encode(v) { try? d.write(to: dir.appendingPathComponent(name), options: .atomic) }
    }
    static func today() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }
}
