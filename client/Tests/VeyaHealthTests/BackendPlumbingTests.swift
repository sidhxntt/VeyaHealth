import Foundation
import Testing
@testable import VeyaHealth

/// The pure parts of talking to the backend: version checks, safe-to-log routes, error parsing, idempotency keys,
/// crash-report scrubbing and the saved sync state.
@MainActor
struct BackendPlumbingTests {
    // MARK: AppConfig

    @Test func versionComparison() {
        #expect(AppConfig.isOlder("1.0", than: "1.2"))
        #expect(AppConfig.isOlder("1.2", than: "1.10"))
        #expect(AppConfig.isOlder("1.9.9", than: "2"))
        #expect(AppConfig.isOlder("1.0.0", than: "1.0.1"))
        #expect(!AppConfig.isOlder("1.2", than: "1.2"))
        #expect(!AppConfig.isOlder("1.2.0", than: "1.2"))
        #expect(!AppConfig.isOlder("1.10", than: "1.2"))
        #expect(!AppConfig.isOlder("2.0", than: "1.99"))
        #expect(AppConfig.isOlder("1.2-beta", than: "1.3"))
    }

    @Test func configParsing() {
        let full = AppConfig.Snapshot.parse([
            "minimum_version": "1.2", "app_store_url": "https://apps.apple.com/app/id1",
            "features": ["care": false, "document_reading": true],
        ])
        #expect(full == AppConfig.Snapshot(minimumVersion: "1.2", appStoreURL: "https://apps.apple.com/app/id1", care: false, documentReading: true))

        // Nulls, blanks and anything missing: no minimum, everything on.
        let empty = AppConfig.Snapshot.parse(["minimum_version": NSNull(), "app_store_url": " ", "features": [:] as JSON])
        #expect(empty == AppConfig.Snapshot())
        #expect(AppConfig.Snapshot.parse([:]).care)
        #expect(AppConfig.Snapshot.parse([:]).documentReading)
    }

    @Test func configIsAskedAgainOnlyOnceItsOld() {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        #expect(AppConfig.isDue(loadedAt: nil, now: now))
        #expect(!AppConfig.isDue(loadedAt: now.addingTimeInterval(-60), now: now))
        #expect(!AppConfig.isDue(loadedAt: now.addingTimeInterval(-299), now: now))
        #expect(AppConfig.isDue(loadedAt: now.addingTimeInterval(-300), now: now))
        // The clock moved back past the last answer: ask.
        #expect(AppConfig.isDue(loadedAt: now.addingTimeInterval(60), now: now))
    }

    @Test func comingBackSoonAfterAPullOnlySends() {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        #expect(SyncEngine.pullDue(lastPull: nil, now: now))
        #expect(!SyncEngine.pullDue(lastPull: now.addingTimeInterval(-5), now: now))
        #expect(!SyncEngine.pullDue(lastPull: now.addingTimeInterval(-29), now: now))
        #expect(SyncEngine.pullDue(lastPull: now.addingTimeInterval(-30), now: now))
        #expect(SyncEngine.pullDue(lastPull: now.addingTimeInterval(120), now: now))
    }

    // MARK: Routes

    @Test func routesHideIds() {
        #expect(Log.route("/v1/documents/2f1c7b0e-5d1a-4c55-9a3f-0b8d2c1e9f00/file") == "/v1/documents/:id/file")
        #expect(Log.route("/v1/sync/pull?since=42&limit=1000") == "/v1/sync/pull")
        #expect(Log.route("/v1/devices/" + String(repeating: "ab12", count: 16)) == "/v1/devices/:id")
        #expect(Log.route("/v1/auth/sign-out") == "/v1/auth/sign-out")
        #expect(Log.route("/v1/me/link/apple") == "/v1/me/link/apple")
        #expect(Log.route("/v1/care/answer/stream") == "/v1/care/answer/stream")
        #expect(Log.route("/v1/documents/deadbeefcafe0") == "/v1/documents/:id")
        #expect(Log.route("/v1/app/config#x") == "/v1/app/config")
    }

    // MARK: Errors

    @Test func plainDetail() {
        let error = APIError.parse(Data(#"{"detail": "Care+ has answered a lot today. Try again tomorrow."}"#.utf8), status: 429, requestID: "abc12345")
        #expect(error.status == 429)
        #expect(error.message == "Care+ has answered a lot today. Try again tomorrow.")
        #expect(error.code == nil)
        #expect(!error.canMerge)
        #expect(error.requestID == "abc12345")
    }

    @Test func structuredDetail() {
        let body = #"{"detail": {"code": "apple_in_use", "message": "This Apple Account already has its own Veya Health account.", "can_merge": true}}"#
        let error = APIError.parse(Data(body.utf8), status: 409, requestID: nil)
        #expect(error.code == "apple_in_use")
        #expect(error.canMerge)
        #expect(error.message == "This Apple Account already has its own Veya Health account.")

        let failed = APIError.parse(Data(#"{"detail": {"code": "merge_failed", "message": "Couldn't merge."}}"#.utf8), status: 409, requestID: nil)
        #expect(failed.code == "merge_failed")
        #expect(!failed.canMerge)
    }

    @Test func validationAndUnknownBodies() {
        let list = APIError.parse(Data(#"{"detail": [{"loc": ["body", "nonce"], "msg": "Field required"}]}"#.utf8), status: 422, requestID: nil)
        #expect(list.message == "Field required")
        let html = APIError.parse(Data("<html>Bad gateway</html>".utf8), status: 502, requestID: "0123456789abcdef")
        #expect(html.message == "Something went wrong (502) (ref 01234567)")
    }

    // MARK: Idempotency

    @Test func keysLastUntilTheWriteSettles() {
        var keys = IdempotencyKeys()
        let first = keys.key(for: "POST /v1/documents a-0")
        #expect(keys.key(for: "POST /v1/documents a-0") == first)
        #expect(keys.key(for: "POST /v1/documents a-1") != first)

        // Offline, a server fault, or the same key still running: the retry reuses it.
        keys.finish("POST /v1/documents a-0", error: URLError(.notConnectedToInternet))
        keys.finish("POST /v1/documents a-0", error: APIError(status: 503, message: ""))
        keys.finish("POST /v1/documents a-0", error: APIError(status: 409, message: ""))
        #expect(keys.key(for: "POST /v1/documents a-0") == first)

        // Turned down: a new key next time. Through: likewise.
        keys.finish("POST /v1/documents a-0", error: APIError(status: 422, message: ""))
        #expect(keys.key(for: "POST /v1/documents a-0") != first)
        let second = keys.key(for: "POST /v1/documents a-1")
        keys.finish("POST /v1/documents a-1", error: nil)
        #expect(keys.key(for: "POST /v1/documents a-1") != second)
    }

    @Test func syncStateFromAnOlderVersion() throws {
        // Saved before Idempotency-Keys were kept: still loads, with what the server has intact.
        let old = #"{"userID": "u1", "cursor": 42, "sent": {"note/1": "abc"}, "pages": {"f-0": "d1"}}"#
        let state = try JSONDecoder().decode(SyncState.self, from: Data(old.utf8))
        #expect(state.userID == "u1")
        #expect(state.cursor == 42)
        #expect(state.sent == ["note/1": "abc"])
        #expect(state.pages == ["f-0": "d1"])
        #expect(state.keys.isEmpty)

        var withKey = state
        let key = withKey.keys.key(for: "POST /v1/sync/push x")
        let again = try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(withKey))
        var reloaded = again.keys
        #expect(reloaded.key(for: "POST /v1/sync/push x") == key)
    }

    // MARK: Crash reports

    @Test func sentryStartsOnlyWithADSN() {
        #expect(!Diagnostics.shouldStart(dsn: nil, isDebug: false, isSimulator: false, debugEnabled: false))
        #expect(!Diagnostics.shouldStart(dsn: "  ", isDebug: false, isSimulator: false, debugEnabled: true))
        #expect(Diagnostics.shouldStart(dsn: "https://k@o1.ingest.sentry.io/1", isDebug: false, isSimulator: false, debugEnabled: false))
        #expect(!Diagnostics.shouldStart(dsn: "https://k@o1.ingest.sentry.io/1", isDebug: true, isSimulator: false, debugEnabled: false))
        #expect(!Diagnostics.shouldStart(dsn: "https://k@o1.ingest.sentry.io/1", isDebug: false, isSimulator: true, debugEnabled: false))
        #expect(Diagnostics.shouldStart(dsn: "https://k@o1.ingest.sentry.io/1", isDebug: true, isSimulator: true, debugEnabled: true))
    }

    @Test func breadcrumbsAreScrubbed() throws {
        let http = try #require(Diagnostics.scrub(Diagnostics.Crumb(
            category: "http", type: "http", message: "GET something",
            data: ["url": "https://api.example.com/v1/documents/2f1c7b0e-5d1a/file?token=x", "method": "GET",
                   "status_code": 200, "request_body_size": 10])))
        #expect(http.message == nil)
        #expect(http.data?["url"] as? String == "/v1/documents/:id/file")
        #expect(http.data?["method"] as? String == "GET")
        #expect(http.data?["request_body_size"] == nil)

        #expect(Diagnostics.scrub(Diagnostics.Crumb(category: "touch", type: nil, message: "Delete", data: nil)) == nil)
        #expect(Diagnostics.scrub(Diagnostics.Crumb(category: "navigation", type: nil, message: nil, data: ["screen": "MensHealthView"])) == nil)
        #expect(Diagnostics.scrub(Diagnostics.Crumb(category: "console", type: nil, message: "hi", data: nil)) == nil)

        let barcode = Diagnostics.route(of: "https://world.openfoodfacts.org/api/v2/product/8901234567890.json")
        #expect(barcode == "/api/:id/product/:id")

        let event = Diagnostics.scrub(Diagnostics.EventParts(message: "HbA1c 7.2", extra: ["note": "x"],
                                                             context: ["device": ["model": "iPhone"], "state": ["a": 1]], serverName: "phone"))
        #expect(event.message == nil)
        #expect(event.extra == nil)
        #expect(event.serverName == nil)
        #expect(event.context?.keys.sorted() == ["device"])
    }
}
