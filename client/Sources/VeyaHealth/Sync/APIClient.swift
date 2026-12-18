import AuthenticationServices
import Foundation
import Security
import UIKit

typealias JSON = [String: Any]

/// An error the API sent back. `message` is written to be shown to the user as-is.
struct APIError: LocalizedError {
    var status: Int
    var message: String
    /// The server's fixed word for a structured error (`{"detail": {"code": …}}`), such as "apple_in_use".
    var code: String? = nil
    /// Linking a sign-in that already has its own Veya Health account: it can be merged into this one.
    var canMerge = false
    /// The request's id (`X-Request-Id`), the same one the backend logs and tags its Sentry events with.
    var requestID: String? = nil
    /// Seconds the server asked to wait before trying again (`Retry-After` on a 429 or 503).
    var retryAfter: TimeInterval? = nil

    var errorDescription: String? { message }
    var isUnauthorized: Bool { status == 401 }

    /// FastAPI's error body: `{"detail": "…"}`, `{"detail": {"code", "message", "can_merge"}}`, or a list of
    /// field errors for a bad request. A server fault gets the request's reference, so a report can be matched
    /// to the backend's logs. Pure, for the tests.
    static func parse(_ data: Data, status: Int, requestID: String?) -> APIError {
        let detail = ((try? JSONSerialization.jsonObject(with: data)) as? JSON)?["detail"]
        var error = APIError(status: status, message: "Something went wrong (\(status))", requestID: requestID)
        if let text = detail as? String, !text.isEmpty {
            error.message = text
        } else if let object = detail as? JSON {
            if let text = object["message"] as? String, !text.isEmpty { error.message = text }
            error.code = object["code"] as? String
            error.canMerge = object["can_merge"] as? Bool ?? false
        } else if let first = (detail as? [JSON])?.first, let text = first["msg"] as? String, !text.isEmpty {
            // The server's field checks are written for developers ("String should have at most 2000 characters").
            error.message = text.contains("at most") ? "That\u{2019}s too long to send. Try a shorter message." : text
        }
        if status >= 500, let requestID {
            error.message += " (ref \(requestID.prefix(8)))"
        }
        return error
    }
}

/// Talks to the Veya Health backend (see server/README.md). Holds the signed-in session.
///
/// The session ends only when the server says so: a 401 from `/v1/auth/refresh` (signed out elsewhere, expired,
/// revoked). No connection, a timeout or a server fault keeps it, so the app carries on from this iPhone's copy.
/// Requests that find the access token expired at the same moment share one refresh. When the session does end,
/// `sessionEnded` is posted and the app goes back to sign-in, keeping what's on this iPhone.
@MainActor
final class APIClient {
    static let shared = APIClient()

    /// Posted when the server ended the session (or the Apple ID's access was removed in iOS Settings).
    static let sessionEnded = Notification.Name("APIClient.sessionEnded")

    /// "27.1" (major.minor), sent as `X-iOS-Version` with every request.
    static let iosVersion: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion)"
    }()

    /// A new id for one request (`X-Request-Id`): a UUID's 32 hex digits.
    static func newRequestID() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    /// From the `VeyaHealthAPIURL` Info.plist key: localhost for the simulator, the Mac's LAN IP for a phone.
    let baseURL: URL
    private var session: Session?

    struct Session: Codable {
        var accessToken: String
        var refreshToken: String
        var userID: String
        /// Accounts merged into this one (`merged_ids`): changes left here for one of them belong to this account.
        var mergedIDs: [String]? = nil
        /// Sign in with Apple's user id, to notice Apple ID access being removed in iOS Settings.
        var appleUserID: String? = nil
    }

    /// One refresh at a time: requests that find the token expired together wait for the same one.
    private var refreshing: Task<Void, Error>?

    init() {
        let configured = (Bundle.main.object(forInfoDictionaryKey: "VeyaHealthAPIURL") as? String) ?? ""
        baseURL = URL(string: configured.isEmpty ? "http://localhost:8000" : configured) ?? URL(string: "http://localhost:8000")!
        session = SessionStore.load()
        if Self.isFreshInstall(hasSession: session != nil) {
            // Deleted and installed again: the Keychain kept the session, but this is a new start (the intro, then
            // sign-in). The server is told to end the old one.
            if let old = session { PendingSignOuts.add(refreshToken: old.refreshToken, deviceToken: nil) }
            Log.auth.info("Fresh install with a saved session: starting signed out")
            session = nil
            SessionStore.save(nil)
        }
        UserDefaults.standard.set(true, forKey: Self.installKey)
    }

    static let installKey = "install.marker"

    /// No install marker and nothing else of the app's in UserDefaults or Application Support: installed again
    /// (an update keeps both). Signed in before the marker existed? Then the sync state or the settings are there.
    private static func isFreshInstall(hasSession: Bool) -> Bool {
        guard hasSession, !UserDefaults.standard.bool(forKey: installKey) else { return false }
        let support = URL.applicationSupportDirectory
        let traces = ["sync-state.json", "sync-journal.json", "default.store"]
        if traces.contains(where: { FileManager.default.fileExists(atPath: support.appending(path: $0).path()) }) { return false }
        return UserDefaults.standard.object(forKey: "onboarding.done") == nil
    }

    var isSignedIn: Bool { session != nil }
    var userID: String? { session?.userID }
    var mergedIDs: [String] { session?.mergedIDs ?? [] }

    // MARK: Requests

    /// Sends a request and returns the JSON body. Signs the request and refreshes an expired session once.
    /// A write sent again with the same `idempotencyKey` (after a dropped connection) gets the first answer
    /// back instead of happening twice (see `IdempotencyKeys`).
    @discardableResult
    func send(_ method: String, _ path: String, _ body: Any? = nil, idempotencyKey: String? = nil) async throws -> JSON {
        let used = session?.accessToken
        do {
            return try await perform(method, path, body, idempotencyKey: idempotencyKey)
        } catch let error as APIError where error.isUnauthorized && session != nil && !path.hasPrefix("/v1/auth/") {
            try await renew(after: used, error)
            return try await perform(method, path, body, idempotencyKey: idempotencyKey)
        }
    }

    /// The raw bytes of a file the API serves (a document's page), signed like any request.
    func download(_ path: String) async throws -> Data {
        let used = session?.accessToken
        do {
            return try await fetch(request(path: path, method: "GET")).data
        } catch let error as APIError where error.isUnauthorized && session != nil {
            try await renew(after: used, error)
            return try await fetch(request(path: path, method: "GET")).data
        }
    }

    /// A multipart form with one file (`POST /v1/documents`). `idempotencyKey` as for `send`.
    @discardableResult
    func upload(_ path: String, fields: [String: String], file: Data, filename: String, mimeType: String,
                idempotencyKey: String? = nil) async throws -> JSON {
        func attempt() async throws -> JSON {
            let boundary = "veyahealth-\(UUID().uuidString)"
            var body = Data()
            for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
                body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
            }
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8))
            body.append(file)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))
            var request = try request(path: path, method: "POST", idempotencyKey: idempotencyKey)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
            let data = try await fetch(request).data
            return (try? JSONSerialization.jsonObject(with: data)) as? JSON ?? [:]
        }
        let used = session?.accessToken
        do {
            return try await attempt()
        } catch let error as APIError where error.isUnauthorized && session != nil {
            try await renew(after: used, error)
            return try await attempt()
        }
    }

    /// The same, for a reply that's a JSON list (`GET /v1/documents`).
    func list(_ path: String) async throws -> [JSON] {
        func attempt() async throws -> [JSON] {
            var request = try request(path: path, method: "GET")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            return (try? JSONSerialization.jsonObject(with: try await fetch(request).data)) as? [JSON] ?? []
        }
        let used = session?.accessToken
        do {
            return try await attempt()
        } catch let error as APIError where error.isUnauthorized && session != nil {
            try await renew(after: used, error)
            return try await attempt()
        }
    }

    @discardableResult
    private func perform(_ method: String, _ path: String, _ body: Any?, idempotencyKey: String? = nil, authorized: Bool = true) async throws -> JSON {
        var request = try request(path: path, method: method, idempotencyKey: idempotencyKey)
        if !authorized { request.setValue(nil, forHTTPHeaderField: "Authorization") }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data = try await fetch(request).data
        return (try? JSONSerialization.jsonObject(with: data)) as? JSON ?? [:]
    }

    /// A request signed and labelled like every other (session, request id, iOS version, time zone), for a caller
    /// that sends it itself: Care+'s streamed answer reads Server-Sent Events as they arrive.
    func signedRequest(path: String, method: String, idempotencyKey: String? = nil) throws -> URLRequest {
        try request(path: path, method: method, idempotencyKey: idempotencyKey)
    }

    private func request(path: String, method: String, idempotencyKey: String? = nil) throws -> URLRequest {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw APIError(status: 0, message: "Couldn't reach the server")
        }
        // Never from or into URLCache: it's health data, and a cached copy could be stale.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = method
        if let token = session?.accessToken {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let idempotencyKey { request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key") }
        // Counted by iOS version on the server (`veyahealth_app_opens_total{ios}`).
        request.setValue(Self.iosVersion, forHTTPHeaderField: "X-iOS-Version")
        // Care+'s daily cap is counted in the person's own day.
        request.setValue(TimeZone.current.identifier, forHTTPHeaderField: "X-Time-Zone")
        return request
    }

    /// Until when the server asked for a pause (`Retry-After` on a 429 or 503), by part of the API ("v1/care",
    /// "v1/documents"): a limit reached on one never holds up the others (sync, refreshing the session). A 503 for
    /// the whole server (database or queue down) is kept under "". Never longer than `longestQuiet`, whatever the server asked.
    private var quietUntil: [String: Date] = [:]
    /// The longest pause waited out in place; a longer one fails the request (sync tries again later).
    private static let longestWait: TimeInterval = 10
    private static let longestQuiet: TimeInterval = 60

    /// The part of the API a request is for: its path's first two parts.
    private static func area(_ request: URLRequest) -> String {
        (request.url?.path ?? "").split(separator: "/").prefix(2).joined(separator: "/")
    }

    /// Sends it, honouring the server's `Retry-After`: a short pause is waited out and the request sent once more;
    /// during a long one, requests to that part of the API fail at once instead of hammering the server.
    private func fetch(_ request: URLRequest) async throws -> (data: Data, status: Int) {
        let area = Self.area(request)
        try await waitIfAsked(area)
        do {
            return try await fetchOnce(request)
        } catch let error as APIError where error.status == 429 || error.status == 503 {
            let wait = error.retryAfter ?? (error.status == 429 ? 10 : 5)
            // Only the server's own outage (database or queue down: a 503 with Retry-After 30) holds up every part;
            // Care+ switched off, or sign-in keys out of reach, is a 503 for that part alone.
            let key = error.status == 503 && (error.retryAfter ?? 0) >= 30 ? "" : area
            let until = Date.now.addingTimeInterval(min(wait, Self.longestQuiet))
            quietUntil[key] = until
            guard wait <= Self.longestWait else { throw error }
            try await Task.sleep(for: .seconds(wait))
            // Unless another request has since been asked for a longer pause.
            if quietUntil[key] == until { quietUntil[key] = nil }
            return try await fetchOnce(request)
        }
    }

    private func waitIfAsked(_ area: String) async throws {
        for key in ["", area] {
            guard let until = quietUntil[key] else { continue }
            let left = until.timeIntervalSinceNow
            guard left > 0 else {
                quietUntil[key] = nil
                continue
            }
            guard left <= Self.longestWait else {
                throw APIError(status: 429, message: "Veya Health is busy right now. Try again in a moment.", retryAfter: left)
            }
            try await Task.sleep(for: .seconds(left))
        }
    }

    /// `Retry-After` as seconds: a number, or an HTTP date. Pure, for the tests.
    static func retryAfter(_ header: String?, now: Date = .now) -> TimeInterval? {
        guard let header = header?.trimmingCharacters(in: .whitespaces), !header.isEmpty else { return nil }
        if let seconds = TimeInterval(header) { return max(0, seconds) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: header).map { max(0, $0.timeIntervalSince(now)) }
    }

    /// Sends it and logs it under `Log.network`: method, route (ids replaced), status, time and the request id.
    /// Never the body, the query, a header or a token.
    private func fetchOnce(_ request: URLRequest) async throws -> (data: Data, status: Int) {
        var request = request
        // Our own id for the request: the backend keeps it (and sends it back), so a failure can be matched to
        // its log line and Sentry event even when no reply came back.
        let sentID = Self.newRequestID()
        request.setValue(sentID, forHTTPHeaderField: "X-Request-Id")
        let method = request.httpMethod ?? "GET"
        let route = Log.route(request.url?.path(percentEncoded: true) ?? "")
        let started = ContinuousClock.now
        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            let code = (error as? URLError)?.code.rawValue ?? 0
            Log.network.notice("\(method, privacy: .public) \(route, privacy: .public) didn't get through (URLError \(code, privacy: .public)) after \(Log.ms(since: started), privacy: .public) ms, request \(sentID, privacy: .public)")
            throw error
        }
        let http = response as? HTTPURLResponse
        // The server's clock, so "today" can't be faked by changing the phone's date (see `Day`).
        Day.noteServerDate(http?.value(forHTTPHeaderField: "Date"))
        let status = http?.statusCode ?? 0
        let requestID = http?.value(forHTTPHeaderField: "X-Request-Id") ?? sentID
        let ms = Log.ms(since: started)
        guard (200..<300).contains(status) else {
            var error = APIError.parse(data, status: status, requestID: requestID)
            error.retryAfter = Self.retryAfter(http?.value(forHTTPHeaderField: "Retry-After"))
            // The code ("apple_in_use") is a fixed word; the message can say anything, so it isn't logged.
            let code = error.code ?? "-"
            if status >= 500 {
                Log.network.error("\(method, privacy: .public) \(route, privacy: .public) → \(status, privacy: .public) \(code, privacy: .public) in \(ms, privacy: .public) ms, request \(requestID, privacy: .public)")
            } else {
                Log.network.notice("\(method, privacy: .public) \(route, privacy: .public) → \(status, privacy: .public) \(code, privacy: .public) in \(ms, privacy: .public) ms, request \(requestID, privacy: .public)")
            }
            throw error
        }
        Log.network.debug("\(method, privacy: .public) \(route, privacy: .public) → \(status, privacy: .public) in \(ms, privacy: .public) ms, request \(requestID, privacy: .public)")
        return (data, status)
    }

    // MARK: Session

    /// Sign in with Apple (`POST /v1/auth/apple`): the identity token, the raw nonce its hash was made from, and the
    /// name Apple shares the first time only.
    func signIn(apple: AppleSignIn.Result) async throws {
        var body: JSON = ["identity_token": apple.identityToken, "nonce": apple.nonce, "device_name": Self.deviceName]
        // Apple's one-time code: the server swaps it for a refresh token, so deleting the account can revoke
        // the Sign in with Apple link (App Store rule 5.1.1(v)).
        if let code = apple.authorizationCode, !code.isEmpty { body["authorization_code"] = code }
        if let name = apple.name, !name.isEmpty { body["name"] = name }
        try begin(try await perform("POST", "/v1/auth/apple", body), appleUserID: apple.user)
        Log.auth.info("Signed in with Apple")
    }

    /// Sign in with Google (`POST /v1/auth/google`): Google's ID token and the nonce it carries.
    func signIn(google: GoogleSignIn.Result) async throws {
        try begin(try await perform("POST", "/v1/auth/google", ["id_token": google.idToken, "nonce": google.nonce, "device_name": Self.deviceName]))
        Log.auth.info("Signed in with Google")
    }

    /// Development sign-in by email (`POST /v1/auth/dev`). The server only offers it outside production.
    func signIn(email: String, name: String?) async throws {
        var body: JSON = ["email": email]
        if let name { body["name"] = name }
        try begin(try await perform("POST", "/v1/auth/dev", body))
        Log.auth.info("Signed in to the demo account")
    }

    // MARK: Account

    /// The account (`GET /v1/me`): id, email, display name and the ways to sign in to it (`providers`).
    func me() async throws -> JSON {
        try await send("GET", "/v1/me")
    }

    /// Attaches Sign in with Apple to this account (`POST /v1/me/link/apple`), so it opens this account on
    /// another iPhone. `merge`: the Apple Account already has its own Veya Health account, and you said to move
    /// it into this one. Returns the account (as `me()`). No Idempotency-Key: the merge resend must not get
    /// the first reply (the 409) back.
    func link(apple: AppleSignIn.Result, merge: Bool = false) async throws -> JSON {
        var body: JSON = ["identity_token": apple.identityToken, "nonce": apple.nonce]
        if let code = apple.authorizationCode, !code.isEmpty { body["authorization_code"] = code }
        if merge { body["merge"] = true }
        return try await send("POST", "/v1/me/link/apple", body)
    }

    /// The same for Google (`POST /v1/me/link/google`).
    func link(google: GoogleSignIn.Result, merge: Bool = false) async throws -> JSON {
        var body: JSON = ["id_token": google.idToken, "nonce": google.nonce]
        if merge { body["merge"] = true }
        return try await send("POST", "/v1/me/link/google", body)
    }

    /// The session's device, as the account's sign-ins list it ("iPhone").
    private static var deviceName: String { UIDevice.current.model }

    /// Ends this device's session, and on the server too: right away when it can be reached, otherwise the next
    /// time the app can (`sendPendingSignOuts`). `deviceToken`: this phone's push token, so pushes stop with it.
    func signOut(deviceToken: String?) async {
        guard let refreshToken = session?.refreshToken else { return forget() }
        forget()
        do {
            try await tellServerSignedOut(refreshToken: refreshToken, deviceToken: deviceToken)
        } catch let error where !IdempotencyKeys.turnedDown(error) {
            Log.auth.notice("Signed out offline: the server is told next time")
            PendingSignOuts.add(refreshToken: refreshToken, deviceToken: deviceToken)
        } catch {}
    }

    /// Sign-outs the server hasn't heard about yet (made offline, or a reinstall's old session): sent at launch.
    func sendPendingSignOuts() async {
        for pending in PendingSignOuts.all {
            do {
                try await tellServerSignedOut(refreshToken: pending.refreshToken, deviceToken: pending.deviceToken)
                PendingSignOuts.remove(pending.refreshToken)
            } catch where IdempotencyKeys.turnedDown(error) {
                PendingSignOuts.remove(pending.refreshToken)
            } catch {
                return
            }
        }
    }

    private func tellServerSignedOut(refreshToken: String, deviceToken: String?) async throws {
        var body: JSON = ["refresh_token": refreshToken]
        if let deviceToken { body["device_token"] = deviceToken }
        try await perform("POST", "/v1/auth/sign-out", body, authorized: false)
    }

    /// Drops the session here only.
    func forget() {
        session = nil
        SessionStore.save(nil)
        Diagnostics.setUser(nil)
    }

    /// The server ended the session: drop it here and tell the app (it goes back to sign-in, keeping this
    /// iPhone's copy for when the same account signs in again).
    private func endSession() {
        guard session != nil else { return }
        forget()
        NotificationCenter.default.post(name: Self.sessionEnded, object: nil)
    }

    /// A fresh access token after `error` (a 401) on a request signed with `used`. Another request may already
    /// have refreshed: then this one just goes again. Only a definite 401 from the refresh ends the session;
    /// anything else (offline, a timeout, a server fault) throws and keeps it.
    private func renew(after used: String?, _ error: APIError) async throws {
        if let current = session?.accessToken, current != used { return }
        if let refreshing {
            try await refreshing.value
            return
        }
        guard let refreshToken = session?.refreshToken else { throw error }
        let task = Task { @MainActor in
            do {
                try self.begin(try await self.perform("POST", "/v1/auth/refresh", ["refresh_token": refreshToken], authorized: false),
                               appleUserID: self.session?.appleUserID)
            } catch let failure as APIError where failure.isUnauthorized {
                Log.auth.info("The server ended the session")
                self.endSession()
                throw failure
            }
        }
        refreshing = task
        defer { refreshing = nil }
        try await task.value
    }

    private func begin(_ reply: JSON, appleUserID: String? = nil) throws {
        guard let access = reply["access_token"] as? String, let refresh = reply["refresh_token"] as? String,
              let user = reply["user_id"] as? String else {
            throw APIError(status: 0, message: "Couldn't sign in")
        }
        let merged = (reply["merged_ids"] as? [String]) ?? []
        session = Session(accessToken: access, refreshToken: refresh, userID: user, mergedIDs: merged, appleUserID: appleUserID)
        SessionStore.save(session)
        // The account id is an opaque UUID: the only thing crash reports know about the person.
        Diagnostics.setUser(user)
    }

    /// Signed in with Apple and the Apple ID's access to Veya Health was removed (iOS Settings › Apple Account ›
    /// Sign in with Apple): the session ends as if the server had ended it. Checked at launch and on coming back.
    func checkAppleCredential() async {
        guard let appleUserID = session?.appleUserID else { return }
        let state = try? await ASAuthorizationAppleIDProvider().credentialState(forUserID: appleUserID)
        guard state == .revoked, let refreshToken = session?.refreshToken else { return }
        Log.auth.info("Apple ID access removed in Settings: signing out")
        PendingSignOuts.add(refreshToken: refreshToken, deviceToken: nil)
        endSession()
        await sendPendingSignOuts()
    }
}

/// Sign-outs the server hasn't heard about yet, in the Keychain with the session: each one's refresh token (so the
/// server can end it) and the phone's push token (so pushes stop).
enum PendingSignOuts {
    struct Pending: Codable, Equatable {
        var refreshToken: String
        var deviceToken: String?
    }

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "in.veyastudio.veyahealth",
            kSecAttrAccount as String: "pending-sign-outs",
        ]
    }

    static var all: [Pending] {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return [] }
        return (try? JSONDecoder().decode([Pending].self, from: data)) ?? []
    }

    static func add(refreshToken: String, deviceToken: String?) {
        var list = all.filter { $0.refreshToken != refreshToken }
        list.append(Pending(refreshToken: refreshToken, deviceToken: deviceToken))
        // The newest few: an old one the server never heard about has expired by then anyway.
        save(Array(list.suffix(5)))
    }

    static func remove(_ refreshToken: String) {
        save(all.filter { $0.refreshToken != refreshToken })
    }

    private static func save(_ list: [Pending]) {
        SecItemDelete(query as CFDictionary)
        guard !list.isEmpty, let data = try? JSONEncoder().encode(list) else { return }
        var item = query
        item[kSecValueData as String] = data
        // This iPhone only: a new iPhone set up from a backup signs in afresh, instead of bringing a stale session
        // whose first use would end the sign-in on both phones.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}

/// Keeps the session in the Keychain so it survives relaunches.
private enum SessionStore {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "in.veyastudio.veyahealth",
            kSecAttrAccount as String: "session",
        ]
    }

    static func load() -> APIClient.Session? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(APIClient.Session.self, from: data)
    }

    static func save(_ session: APIClient.Session?) {
        SecItemDelete(query as CFDictionary)
        guard let session, let data = try? JSONEncoder().encode(session) else { return }
        var item = query
        item[kSecValueData as String] = data
        // This iPhone only: a new iPhone set up from a backup signs in afresh, instead of bringing a stale session
        // whose first use would end the sign-in on both phones.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}
