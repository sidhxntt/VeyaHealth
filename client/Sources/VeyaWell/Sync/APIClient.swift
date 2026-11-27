import Foundation
import Security

typealias JSON = [String: Any]

/// An error the API sent back. `message` is written to be shown to the user as-is.
struct APIError: LocalizedError {
    var status: Int
    var message: String

    var errorDescription: String? { message }
    var isUnauthorized: Bool { status == 401 }
}

/// Talks to the VeyaWell backend (see server/README.md). Holds the signed-in session.
@MainActor
final class APIClient {
    static let shared = APIClient()

    /// From the `VeyaWellAPIURL` Info.plist key: localhost for the simulator, the Mac's LAN IP for a phone.
    let baseURL: URL
    private var session: Session?

    struct Session: Codable {
        var accessToken: String
        var refreshToken: String
        var userID: String
    }

    init() {
        let configured = (Bundle.main.object(forInfoDictionaryKey: "VeyaWellAPIURL") as? String) ?? ""
        baseURL = URL(string: configured.isEmpty ? "http://localhost:8000" : configured) ?? URL(string: "http://localhost:8000")!
        session = SessionStore.load()
    }

    var isSignedIn: Bool { session != nil }
    var userID: String? { session?.userID }

    // MARK: Requests

    /// Sends a request and returns the JSON body. Signs the request and refreshes an expired session once.
    @discardableResult
    func send(_ method: String, _ path: String, _ body: Any? = nil) async throws -> JSON {
        do {
            return try await perform(method, path, body)
        } catch let error as APIError where error.isUnauthorized && session != nil && !path.hasPrefix("/v1/auth/") {
            try await refresh()
            return try await perform(method, path, body)
        }
    }

    /// The raw bytes of a file the API serves (a document's page), signed like any request.
    func download(_ path: String) async throws -> Data {
        do {
            return try await fetch(request(path: path, method: "GET")).data
        } catch let error as APIError where error.isUnauthorized && session != nil {
            try await refresh()
            return try await fetch(request(path: path, method: "GET")).data
        }
    }

    /// A multipart form with one file (`POST /v1/documents`).
    @discardableResult
    func upload(_ path: String, fields: [String: String], file: Data, filename: String, mimeType: String) async throws -> JSON {
        func attempt() async throws -> JSON {
            let boundary = "veyawell-\(UUID().uuidString)"
            var body = Data()
            for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
                body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
            }
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\nContent-Type: \(mimeType)\r\n\r\n".utf8))
            body.append(file)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))
            var request = try request(path: path, method: "POST")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
            let data = try await fetch(request).data
            return (try? JSONSerialization.jsonObject(with: data)) as? JSON ?? [:]
        }
        do {
            return try await attempt()
        } catch let error as APIError where error.isUnauthorized && session != nil {
            try await refresh()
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
        do {
            return try await attempt()
        } catch let error as APIError where error.isUnauthorized && session != nil {
            try await refresh()
            return try await attempt()
        }
    }

    private func perform(_ method: String, _ path: String, _ body: Any?) async throws -> JSON {
        var request = try request(path: path, method: method)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let data = try await fetch(request).data
        return (try? JSONSerialization.jsonObject(with: data)) as? JSON ?? [:]
    }

    private func request(path: String, method: String) throws -> URLRequest {
        guard let url = URL(string: path, relativeTo: baseURL) else {
            throw APIError(status: 0, message: "Couldn't reach the server")
        }
        // Never from or into URLCache: it's health data, and a cached copy could be stale.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.httpMethod = method
        if let token = session?.accessToken {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func fetch(_ request: URLRequest) async throws -> (data: Data, status: Int) {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw APIError(status: status, message: Self.message(from: data, status: status))
        }
        return (data, status)
    }

    /// FastAPI sends `{"detail": "…"}`, or a list of field errors for a bad request.
    private static func message(from data: Data, status: Int) -> String {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? JSON
        if let detail = object?["detail"] as? String { return detail }
        if let first = (object?["detail"] as? [JSON])?.first, let text = first["msg"] as? String { return text }
        return "Something went wrong (\(status))"
    }

    // MARK: Session

    /// Development sign-in by email (`POST /v1/auth/dev`). The server only offers it outside production.
    func signIn(email: String, name: String?) async throws {
        var body: JSON = ["email": email]
        if let name { body["name"] = name }
        try begin(try await perform("POST", "/v1/auth/dev", body))
    }

    /// Ends this device's session on the server too, when it can.
    func signOut() async {
        if let refreshToken = session?.refreshToken {
            _ = try? await perform("POST", "/v1/auth/sign-out", ["refresh_token": refreshToken])
        }
        forget()
    }

    /// Drops the session here only.
    func forget() {
        session = nil
        SessionStore.save(nil)
    }

    private func refresh() async throws {
        guard let refreshToken = session?.refreshToken else { return }
        do {
            try begin(try await perform("POST", "/v1/auth/refresh", ["refresh_token": refreshToken]))
        } catch {
            // The refresh token was revoked or expired: start over.
            forget()
            throw error
        }
    }

    private func begin(_ reply: JSON) throws {
        guard let access = reply["access_token"] as? String, let refresh = reply["refresh_token"] as? String,
              let user = reply["user_id"] as? String else {
            throw APIError(status: 0, message: "Couldn't sign in")
        }
        session = Session(accessToken: access, refreshToken: refresh, userID: user)
        SessionStore.save(session)
    }
}

/// Keeps the session in the Keychain so it survives relaunches.
private enum SessionStore {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.invytt.veyawell",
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
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
}
