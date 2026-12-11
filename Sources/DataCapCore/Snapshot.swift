import Foundation

/// Wire format shared by the Mac sync server and the iPhone companion.
public struct UsageSnapshot: Codable, Equatable, Sendable {
    public enum CapState: String, Codable, Sendable { case ok, warned, capReached }
    public var networkName: String
    public var interfaceName: String
    public var uploadBytes: Int64
    public var downloadBytes: Int64
    public var warnBytes: Int64
    public var capBytes: Int64
    public var capState: CapState
    public var connectionBlocked: Bool
    public var demoMode: Bool
    public var generatedAt: Date
    public var notifyStepBytes: Int64?

    public var totalBytes: Int64 { uploadBytes + downloadBytes }
    public var remainingBytes: Int64 { max(0, capBytes - totalBytes) }

    public init(networkName: String, interfaceName: String, uploadBytes: Int64, downloadBytes: Int64,
                warnBytes: Int64, capBytes: Int64, capState: CapState, connectionBlocked: Bool,
                demoMode: Bool, generatedAt: Date, notifyStepBytes: Int64? = nil) {
        self.notifyStepBytes = notifyStepBytes
        self.networkName = networkName; self.interfaceName = interfaceName
        self.uploadBytes = uploadBytes; self.downloadBytes = downloadBytes
        self.warnBytes = warnBytes; self.capBytes = capBytes; self.capState = capState
        self.connectionBlocked = connectionBlocked; self.demoMode = demoMode; self.generatedAt = generatedAt
    }
}

public struct PairRequest: Codable, Sendable {
    public var code: String
    public var deviceName: String
    public init(code: String, deviceName: String) { self.code = code; self.deviceName = deviceName }
}
public struct PairResponse: Codable, Sendable {
    public var token: String
    public init(token: String) { self.token = token }
}

public enum DataCapFormat {
    /// Decimal gigabytes/megabytes, as requested.
    public static func bytes(_ b: Int64) -> String {
        let d = Double(b)
        if d >= 1_000_000_000 { return String(format: "%.2f GB", d / 1e9) }
        if d >= 1_000_000 { return String(format: "%.1f MB", d / 1e6) }
        if d >= 1_000 { return String(format: "%.0f KB", d / 1e3) }
        return "\(b) B"
    }
}
public let dataCapBonjourType = "_datacap._tcp"
