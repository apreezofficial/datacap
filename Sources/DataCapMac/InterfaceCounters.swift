import Foundation
import Darwin

/// 64-bit per-interface byte counters via sysctl(NET_RT_IFLIST2).
/// (getifaddrs only exposes 32-bit counters, which wrap at 4 GB.)
enum InterfaceCounters {
    struct Counter { var rx: UInt64; var tx: UInt64; var isUp: Bool }

    static func read() -> [String: Counter] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &len, nil, 0) == 0, len > 0 else { return [:] }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, UInt32(mib.count), &buf, &len, nil, 0) == 0 else { return [:] }
        var out: [String: Counter] = [:]
        buf.withUnsafeBytes { raw in
            var off = 0
            while off + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.load(fromByteOffset: off, as: if_msghdr.self)
                let msgLen = Int(hdr.ifm_msglen)
                if msgLen == 0 { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2 {
                    let m = raw.load(fromByteOffset: off, as: if_msghdr2.self)
                    var nameBuf = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(m.ifm_index), &nameBuf) != nil {
                        let name = String(cString: nameBuf)
                        out[name] = Counter(rx: m.ifm_data.ifi_ibytes, tx: m.ifm_data.ifi_obytes,
                                            isUp: (Int32(m.ifm_flags) & IFF_UP) != 0)
                    }
                }
                off += msgLen
            }
        }
        return out
    }

    /// Hardware ports from `networksetup`, e.g. ("Wi-Fi", "en0").
    static func hardwarePorts() -> [(name: String, device: String)] {
        let text = Shell.run("/usr/sbin/networksetup", ["-listallhardwareports"]).out
        var result: [(String, String)] = []
        var current: String?
        for line in text.split(separator: "\n") {
            if line.hasPrefix("Hardware Port: ") { current = String(line.dropFirst(15)) }
            else if line.hasPrefix("Device: "), let c = current {
                result.append((c, String(line.dropFirst(8)))); current = nil
            }
        }
        return result
    }
}

enum Shell {
    @discardableResult
    static func run(_ path: String, _ args: [String]) -> (out: String, status: Int32) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe; p.standardError = pipe
        do { try p.run() } catch { return ("\(error)", -1) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (String(decoding: data, as: UTF8.self), p.terminationStatus)
    }
}
