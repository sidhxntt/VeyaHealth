import Foundation

/// Care+ on the backend (`/v1/care/*`), for when Apple's on-device model isn't
/// available. The server screens for crisis and urgent messages itself and answers
/// with Claude (or its offline stand-in without an API key). Nil when signed out,
/// offline or the server can't answer, so callers keep their own fallback.
@MainActor
enum CareServer {
    static var isReachable: Bool { APIClient.shared.isSignedIn }

    /// `/v1/care/answer`: the question with the Health Profile.
    /// TODO(care-stream): use /v1/care/answer/stream, send the chat so far as `history`,
    /// and show the reply's `safety` help lines.
    static func answer(_ question: String, profile: String?) async -> String? {
        var body: JSON = ["question": String(question.prefix(2000))]
        if let profile { body["profile"] = String(profile.prefix(12000)) }
        return await text("/v1/care/answer", body, key: "answer")
    }

    /// `/v1/care/take`: a short take on one insight.
    static func take(on insight: String, profile: String?) async -> String? {
        var body: JSON = ["topic": ["id": "insight", "title": String(insight.prefix(300)), "summary": String(insight.prefix(4000))]]
        if let profile { body["profile"] = String(profile.prefix(12000)) }
        return await text("/v1/care/take", body, key: "take")
    }

    /// `/v1/care/ideas`: goal, check or challenge ideas.
    static func ideas(kind: String, area: String?, profile: String, count: Int) async -> [String]? {
        guard isReachable else { return nil }
        var body: JSON = ["kind": kind, "profile": String(profile.prefix(12000)), "count": count]
        if let area { body["area"] = area }
        guard let reply = try? await APIClient.shared.send("POST", "/v1/care/ideas", body),
              let ideas = reply["ideas"] as? [String] else { return nil }
        let cleaned = ideas.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return cleaned.isEmpty ? nil : cleaned
    }

    /// `/v1/care/meal`: a meal photo (JPEG) read by Claude: each food with its grams and what it
    /// adds up to. The server doesn't keep the photo. Nil when signed out, offline or it can't read it.
    static func meal(_ jpeg: Data) async -> [JSON]? {
        guard isReachable else { return nil }
        let body: JSON = ["image": jpeg.base64EncodedString(), "media_type": "image/jpeg"]
        guard let reply = try? await APIClient.shared.send("POST", "/v1/care/meal", body),
              let items = reply["items"] as? [JSON] else { return nil }
        return items
    }

    private static func text(_ path: String, _ body: JSON, key: String) async -> String? {
        guard isReachable, let reply = try? await APIClient.shared.send("POST", path, body),
              let text = (reply[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}
