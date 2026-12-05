import Foundation

/// One `Idempotency-Key` per write until it gets through (or is turned down), so sending it again after a
/// dropped connection replays the server's first answer instead of applying it twice. Keyed by what the
/// write is ("POST /v1/documents <page>"), so its retries, now or after a relaunch (SyncState keeps sync's
/// keys), reuse the key. The server keeps an answer for 24 hours.
struct IdempotencyKeys: Codable, Equatable {
    private var keys: [String: String] = [:]

    init() {}

    /// The key for `what`: the one it already has, or a new one.
    mutating func key(for what: String) -> String {
        if let key = keys[what] { return key }
        let key = UUID().uuidString.lowercased()
        keys[what] = key
        return key
    }

    /// After a try: a write that got through, or that the server turned down, starts over with a new key next
    /// time. One that didn't get through (offline, a server fault, or the same key still running) keeps it.
    mutating func finish(_ what: String, error: Error?) {
        guard let error else {
            keys[what] = nil
            return
        }
        if Self.turnedDown(error) { keys[what] = nil }
    }

    var isEmpty: Bool { keys.isEmpty }

    /// The server answered and won't change its mind for the same request: a 4xx other than a timeout (408),
    /// a conflict (409: the same key is still being worked on) or too many requests (429).
    static func turnedDown(_ error: Error) -> Bool {
        guard let error = error as? APIError else { return false }
        return (400..<500).contains(error.status) && ![408, 409, 429].contains(error.status)
    }
}
