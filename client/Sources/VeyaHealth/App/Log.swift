import Foundation
import os

/// The app's log, in Apple's unified logging: Console.app → the iPhone → filter
/// `subsystem:in.veyastudio.veyahealth` (or `log stream --predicate 'subsystem == "in.veyastudio.veyahealth"'`
/// for the simulator).
///
/// What's logged is kinds, counts, ids, HTTP status and durations. Never health data, names, emails or tokens:
/// those stay out of the log entirely. Interpolations are private unless marked `.public`, so anything
/// unexpected shows as <private>.
enum Log {
    private static let subsystem = "in.veyastudio.veyahealth"

    /// Loading and saving the account (SyncEngine).
    static let sync = Logger(subsystem: subsystem, category: "sync")
    /// Sign-in, sign-out and session refresh.
    static let auth = Logger(subsystem: subsystem, category: "auth")
    /// Push registration (PushNotifications).
    static let push = Logger(subsystem: subsystem, category: "push")
    /// Every request to the backend: method, route, status, time and the request id (APIClient).
    static let network = Logger(subsystem: subsystem, category: "network")
    /// Start-up (crash reports on or off) and the app config (AppConfig).
    static let app = Logger(subsystem: subsystem, category: "app")

    /// A path as a route, safe to log: no query or fragment, and every segment that isn't a plain word
    /// replaced, so "/v1/documents/2f1c…/file" logs as "/v1/documents/:id/file" and a device's push token
    /// never shows. A plain word is lowercase letters with `-` or `_` inside ("sign-out", "app"), at most 24.
    static func route(_ path: String) -> String {
        let bare = String(path.prefix { $0 != "?" && $0 != "#" })
        return bare.split(separator: "/", omittingEmptySubsequences: false).map { part -> String in
            let text = String(part)
            if text.isEmpty || text == "v1" { return text }
            return isWord(text) ? text : ":id"
        }
        .joined(separator: "/")
    }

    private static func isWord(_ text: String) -> Bool {
        guard let first = text.unicodeScalars.first, let last = text.unicodeScalars.last, text.count <= 24,
              ("a"..."z").contains(first), ("a"..."z").contains(last) else { return false }
        return text.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || $0 == "-" || $0 == "_" }
    }

    /// Milliseconds since `start`, for "in N ms".
    static func ms(since start: ContinuousClock.Instant) -> Int {
        let elapsed = ContinuousClock.now - start
        return Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
    }
}
