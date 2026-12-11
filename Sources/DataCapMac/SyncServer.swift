import Foundation
import Network
import DataCapCore

/// Minimal HTTP server on the LAN. POST /pair {code,deviceName} -> {token}; GET /status (Bearer token) -> UsageSnapshot.
/// Advertised over Bonjour. LAN delivery only works while both devices share a reachable network;
/// it cannot deliver an alert after the Mac cuts its connection.
@MainActor
final class SyncServer {
    weak var monitor: Monitor?
    private var listener: NWListener?

    func start() {
        do {
            let fixed = try? NWListener(using: .tcp, on: 52718)
            let l = try fixed ?? NWListener(using: .tcp)   // fixed port so the phone can reconnect after restarts
            l.service = NWListener.Service(name: Host.current().localizedName ?? "Mac", type: dataCapBonjourType)
            l.stateUpdateHandler = { [weak self] st in
                Task { @MainActor in
                    switch st {
                    case .ready: self?.monitor?.serverStatus = "listening on port \(l.port?.rawValue ?? 0)"
                    case .failed(let e): self?.monitor?.serverStatus = "failed: \(e)"
                    default: break
                    }
                }
            }
            l.newConnectionHandler = { [weak self] c in
                c.start(queue: .global())
                self?.receive(c, buffer: Data())
            }
            l.start(queue: .global())
            listener = l
        } catch { monitor?.serverStatus = "failed: \(error)" }
    }

    nonisolated private func receive(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, err in
            var buf = buffer; if let d = data { buf.append(d) }
            if let text = String(data: buf, encoding: .utf8), let r = text.range(of: "\r\n\r\n") {
                let head = String(text[..<r.lowerBound]); let body = String(text[r.upperBound...])
                let clen = head.lowercased().components(separatedBy: "content-length:").dropFirst().first
                    .flatMap { Int($0.prefix { $0 != "\r" }.trimmingCharacters(in: .whitespaces)) } ?? 0
                if body.utf8.count >= clen {
                    Task { @MainActor in
                        let resp = self?.handle(head: head, body: body) ?? Self.http(500, "{}")
                        c.send(content: resp, completion: .contentProcessed { _ in c.cancel() })
                    }
                    return
                }
            }
            if done || err != nil { c.cancel(); return }
            self?.receive(c, buffer: buf)
        }
    }

    private func handle(head: String, body: String) -> Data {
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        guard parts.count >= 2, let m = monitor else { return Self.http(400, "{}") }
        let method = String(parts[0]), path = String(parts[1])
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        if method == "POST", path == "/pair" {
            guard let req = try? JSONDecoder().decode(PairRequest.self, from: Data(body.utf8)),
                  let tok = m.consumePairCode(req.code, device: req.deviceName),
                  let d = try? enc.encode(PairResponse(token: tok)) else { return Self.http(403, "{\"error\":\"bad or expired code\"}") }
            return Self.http(200, String(decoding: d, as: UTF8.self))
        }
        if method == "GET", path == "/status" {
            let auth = lines.first { $0.lowercased().hasPrefix("authorization:") } ?? ""
            let tok = auth.components(separatedBy: "Bearer ").last?.trimmingCharacters(in: .whitespaces) ?? ""
            guard m.isAuthorized(tok) else { return Self.http(401, "{\"error\":\"unauthorized\"}") }
            if let d = try? enc.encode(m.snapshot()) { return Self.http(200, String(decoding: d, as: UTF8.self)) }
        }
        return Self.http(404, "{}")
    }

    nonisolated static func http(_ code: Int, _ body: String) -> Data {
        Data("HTTP/1.1 \(code) X\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)".utf8)
    }

    /// Optional APNs relay: POST the threshold event to a user-run relay URL (defaults write `relayURL`). Fire-and-forget.
    func pushToRelay(event: String, snapshot: UsageSnapshot) async {
        guard let s = UserDefaults.standard.string(forKey: "relayURL"), let url = URL(string: s) else { return }
        var r = URLRequest(url: url); r.httpMethod = "POST"; r.timeoutInterval = 5
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        r.httpBody = try? enc.encode(["event": event, "total": "\(snapshot.totalBytes)"])
        _ = try? await URLSession.shared.data(for: r)
    }
}
