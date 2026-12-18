import Foundation
import Security

/// Care+ on the backend (`/v1/care/*`), for when Apple's on-device model isn't
/// available. Answers come from `/v1/care/answer/stream` a few words at a time, with
/// the chat so far so follow-ups make sense, and carry a `safety` block whose help
/// lines the chat keeps on screen. The server screens for crisis and urgent messages
/// itself, the same way the phone does first (`CareSafety`).
///
/// When it can't answer it says why in its own words (too many questions, the day's
/// cap, Care+ paused) and those words are what the person sees, rather than one
/// catch-all line. `.nothing` is signed out, offline or nothing useful back, so
/// callers keep their own fallback.
@MainActor
enum CareServer {
    static var isReachable: Bool { APIClient.shared.isSignedIn && AppConfig.shared.care }
    /// Care+ on the server is switched off for now (`features.care` in `GET /v1/app/config`).
    static var isPaused: Bool { !AppConfig.shared.care }

    /// What came back.
    enum Outcome: Sendable {
        /// The answer, and the help lines the reply carried.
        case answer(String, lines: [CareSafety.HelpLine])
        /// The server's own words for why not, written to be read as they are.
        case said(String)
        /// Signed out, offline, or nothing useful came back.
        case nothing
    }

    /// One piece of a streamed answer.
    enum Piece: Sendable {
        /// More words, to add to what's on screen.
        case text(String)
        /// The end: the safety block's help lines, and whether this was the crisis reply.
        case done(lines: [CareSafety.HelpLine], crisis: Bool)
        /// It stopped, in the server's own words. Nothing more will come.
        case trouble(String)
    }

    // MARK: Answers

    /// `/v1/care/answer/stream`: the answer as it's written. The whole chat so far goes
    /// with it, so "what about the second one?" has something to mean.
    static func stream(_ question: String, history: [CareSafety.Turn] = [], profile: String?, topic: JSON? = nil) -> AsyncStream<Piece> {
        AsyncStream { continuation in
            let task = Task { @MainActor in
                guard isReachable else {
                    continuation.finish()
                    return
                }
                let body = payload(question: question, history: history, profile: profile, topic: topic)
                var refreshed = false
                while true {
                    guard let request = signedRequest("/v1/care/answer/stream", body: body) else {
                        continuation.finish()
                        return
                    }
                    switch await read(request, into: continuation) {
                    case .ok:
                        continuation.finish()
                        return
                    case .expired where !refreshed:
                        // The access token ran out: one ordinary call refreshes it.
                        refreshed = true
                        _ = try? await APIClient.shared.me()
                    case .expired:
                        continuation.finish()
                        return
                    case let .failed(message):
                        if let message { continuation.yield(.trouble(message)) }
                        continuation.finish()
                        return
                    }
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private enum Read {
        case ok
        case expired
        /// `nil` when there's nothing worth saying (offline: the caller's own fallback reads better).
        case failed(String?)
    }

    /// Reads one Server-Sent Events reply, handing each `delta` on as it lands.
    private static func read(_ request: URLRequest, into continuation: AsyncStream<Piece>.Continuation) async -> Read {
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 { return .expired }
            guard (200..<300).contains(status) else {
                // The body is the server's message ("Try again tomorrow", "a short break").
                var data = Data()
                for try await byte in bytes { data.append(byte) }
                return .failed(APIError.parse(data, status: status, requestID: nil).message)
            }
            var event = ""
            for try await line in bytes.lines {
                if line.hasPrefix("event:") {
                    event = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                } else if line.hasPrefix("data:") {
                    let data = (try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8))) as? JSON ?? [:]
                    switch event {
                    case "delta":
                        if let text = data["text"] as? String, !text.isEmpty { continuation.yield(.text(text)) }
                    case "done":
                        let safety = data["safety"] as? JSON
                        continuation.yield(.done(lines: CareSafety.lines(from: safety), crisis: safety?["crisis"] as? Bool ?? false))
                    case "error":
                        if let detail = data["detail"] as? String { continuation.yield(.trouble(detail)) }
                    default:
                        break
                    }
                }
            }
            return .ok
        } catch let error as APIError {
            return .failed(error.message)
        } catch {
            // Offline or the connection dropped: the caller's own wording is better than URLError's.
            return .failed(nil)
        }
    }

    /// `/v1/care/answer`: the whole answer at once, for callers that don't show it
    /// being written (a note's first read). The chat so far goes with it too.
    static func answer(_ question: String, history: [CareSafety.Turn] = [], profile: String?, topic: JSON? = nil) async -> Outcome {
        guard isReachable else { return .nothing }
        let body = payload(question: question, history: history, profile: profile, topic: topic)
        do {
            let reply = try await APIClient.shared.send("POST", "/v1/care/answer", body)
            let text = (reply["answer"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else { return .nothing }
            return .answer(text, lines: CareSafety.lines(from: reply["safety"] as? JSON))
        } catch let error as APIError {
            // 429 (too many questions, or the day's cap) and 503 (paused) are written for the person.
            return error.status == 429 || error.status == 503 ? .said(error.message) : .nothing
        } catch {
            return .nothing
        }
    }

    private static func payload(question: String, history: [CareSafety.Turn], profile: String?, topic: JSON?) -> JSON {
        var body: JSON = ["question": CareSafety.clipped(question, to: 2000)]
        // Only when the phone says where it is: better the server says so than guesses.
        if let region = CareSafety.region { body["region"] = region }
        if let profile { body["profile"] = CareSafety.trimProfile(profile) }
        if let topic { body["topic"] = topic }
        // The last 20 turns, oldest first, as the schema wants them.
        let turns = history.suffix(20).map { ["role": $0.fromCare ? "care" : "user", "text": CareSafety.clipped($0.text, to: 4000)] }
        if !turns.isEmpty { body["history"] = turns }
        return body
    }

    // MARK: The other routes

    /// `/v1/care/take`: a short take on one insight.
    static func take(on insight: String, profile: String?) async -> String? {
        var body: JSON = ["topic": ["id": "insight", "title": CareSafety.clipped(insight, to: 300), "summary": CareSafety.clipped(insight, to: 4000)]]
        if let profile { body["profile"] = CareSafety.trimProfile(profile) }
        return await text("/v1/care/take", body, key: "take")
    }

    /// `/v1/care/ideas`: goal, check or challenge ideas.
    static func ideas(kind: String, area: String?, profile: String, count: Int) async -> [String]? {
        guard isReachable else { return nil }
        var body: JSON = ["kind": kind, "profile": CareSafety.trimProfile(profile), "count": count]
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

    // MARK: Signing a streamed request

    /// A request for the streaming route, signed by `APIClient` like any other, and given four minutes rather than
    /// the usual thirty seconds: a long answer takes longer to write than a reply takes to come back.
    private static func signedRequest(_ path: String, body: JSON) -> URLRequest? {
        guard APIClient.shared.isSignedIn,
              var request = try? APIClient.shared.signedRequest(path: path, method: "POST"),
              let payload = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        request.timeoutInterval = 240
        request.httpBody = payload
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        return request
    }
}
