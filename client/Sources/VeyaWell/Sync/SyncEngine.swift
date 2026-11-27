import CryptoKit
import Foundation
import Observation
import SwiftData
import UIKit

/// Keeps the SwiftData store (and the profile and settings in UserDefaults) in step
/// with the backend.
///
/// On sign-in it pulls the account's records from /v1/sync and fills the store; a
/// different account than last time starts from an empty store. After that it
/// watches for saves: a moment after anything changes it works out what differs
/// from what the server last saw and pushes just that. Document pages travel
/// through /v1/documents, one upload per page. The app's views don't know the
/// server exists.
@MainActor
@Observable
final class SyncEngine {
    static let shared = SyncEngine()

    enum Phase: Equatable {
        case signedOut, loading, ready
        case failed(String)
    }

    private(set) var phase: Phase = .signedOut

    /// The demo account the backend seeds (`make up` / `make seed`). Outside
    /// production the server signs anyone in by email at /v1/auth/dev, so the
    /// prototype's Apple and Google buttons use this until real sign-in is wired.
    /// TODO(apple-signin) TODO(google): replace with the real sign-ins (/v1/auth/apple, /v1/auth/google).
    static let demoEmail = "demo@veyawell.app"

    @ObservationIgnored private let api = APIClient.shared
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var state = SyncState()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var again = false

    var isSignedIn: Bool { api.isSignedIn }

    // MARK: - Start

    /// Signs in to the demo account if needed, then loads. Safe to call again (retry).
    func start(in context: ModelContext) async {
        guard phase != .loading else { return }
        self.context = context
        phase = .loading
        do {
            if !api.isSignedIn { try await api.signIn(email: Self.demoEmail, name: nil) }
            do {
                try await load()
            } catch let error as APIError where error.isUnauthorized {
                // The saved session is no longer valid (database reset, signed out elsewhere).
                api.forget()
                try await api.signIn(email: Self.demoEmail, name: nil)
                try await load()
            }
            phase = .ready
            watch()
        } catch {
            phase = .failed(Self.describe(error))
        }
    }

    /// Sends what changed here, then picks up what changed elsewhere. For coming back to the app.
    func refresh() async {
        guard phase == .ready else { return }
        pushTask?.cancel()
        await sync(pull: true)
    }

    /// Sends anything unsaved, ends the session and clears this device's copy of the account.
    func signOut() async {
        pushTask?.cancel()
        if phase == .ready { await sync(pull: false) }
        stopWatching()
        phase = .signedOut
        await api.signOut()
        clearLocal()
    }

    /// Deletes the account on the server (and everything in it), then this device's copy.
    /// Throws (and changes nothing here) when the server couldn't do it.
    func deleteAccount() async throws {
        pushTask?.cancel()
        try await api.send("DELETE", "/v1/me")
        stopWatching()
        phase = .signedOut
        api.forget()
        clearLocal()
    }

    static func describe(_ error: Error) -> String {
        if let error = error as? APIError { return error.message }
        if let error = error as? URLError {
            return error.code == .cancelled ? "The request was cancelled" : "Can't reach the server. Is the backend running? (make up)"
        }
        return error.localizedDescription
    }

    // MARK: - Load

    private func load() async throws {
        guard let context, let userID = api.userID else { return }
        let saved = SyncState.load()
        if saved?.userID == userID, let saved {
            state = saved
            // Changes made here while the app was closed or offline go first.
            _ = await push(in: context)
        } else {
            // Another account (or none) was on this device: start from its records only.
            clearLocal(keepSession: true)
            state = SyncState(userID: userID)
        }
        try await pull(in: context)
    }

    /// Pulls now, throwing when the server can't be reached (the server toast's Retry).
    func pullNow() async throws {
        guard let context else { return }
        try await pull(in: context)
    }

    private func pull(in context: ModelContext) async throws {
        var changes: [JSON] = []
        var since = state.cursor
        while true {
            let page = try await api.send("GET", "/v1/sync/pull?since=\(since)&limit=1000")
            changes += page["changes"] as? [JSON] ?? []
            since = page["cursor"] as? Int ?? since
            if (page["has_more"] as? Bool) != true { break }
        }
        // Parents before the logs that point at them.
        let order = Dictionary(uniqueKeysWithValues: SyncKind.allCases.enumerated().map { ($1.rawValue, $0) })
        changes.sort { (order[$0["kind"] as? String ?? ""] ?? 99, $0["seq"] as? Int ?? 0) < (order[$1["kind"] as? String ?? ""] ?? 99, $1["seq"] as? Int ?? 0) }
        var metrics = false
        for change in changes {
            guard let raw = change["kind"] as? String, let id = change["id"] as? String else { continue }
            let payload = (change["deleted"] as? Bool) == true ? nil : change["payload"] as? JSON
            // Watch metrics are read-only here: kept apart, never pushed back.
            if MetricsData.shared.apply(kind: raw, id: id, payload: payload) {
                metrics = true
                continue
            }
            guard let kind = SyncKind(rawValue: raw) else { continue }
            record(kind, id, applied: apply(kind, id, payload, in: context))
        }
        if metrics { MetricsData.shared.save() }
        if context.hasChanges { try? context.save() }
        state.cursor = since
        state.save()
        await downloadPages(in: context)
    }

    private func apply(_ kind: SyncKind, _ id: String, _ payload: JSON?, in context: ModelContext) -> JSON? {
        switch kind {
        case .profile, .setting: SyncDefaults.apply(kind, payload)
        default: SyncRecords.apply(kind: kind, id: id, payload: payload, in: context)
        }
    }

    /// What the server now has for one record, as this device encodes it.
    private func record(_ kind: SyncKind, _ id: String, applied payload: JSON?) {
        let key = "\(kind.rawValue)/\(id)"
        state.sent[key] = payload.map(Self.fingerprint)
    }

    // MARK: - Watch

    private func watch() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedulePush() }
        })
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedulePush() }
        })
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pushTask?.cancel()
                Task { await self.sync(pull: false) }
            }
        })
    }

    private func stopWatching() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func schedulePush() {
        guard phase == .ready else { return }
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            // Its own task: a later save cancels the wait above, never requests in flight
            // (it queues another round instead, see `sync`).
            Task { await self?.sync(pull: false) }
        }
    }

    /// One at a time; a change mid-sync queues another round.
    private func sync(pull shouldPull: Bool) async {
        guard phase == .ready, let context else { return }
        if busy { again = true; return }
        busy = true
        let failures = await push(in: context)
        if shouldPull {
            do {
                try await pull(in: context)
            } catch {
                print("[sync] pull failed: \(Self.describe(error))")
                // The server can't be reached: a toast with Retry (DESIGN.md › Toasts).
                Toasts.shared.error("Can't reach the server", Self.describe(error), id: "server", action: "Retry",
                                    then: ("Back online", "Everything's up to date")) {
                    try await SyncEngine.shared.pullNow()
                }
            }
        }
        busy = false
        if failures > 0 {
            print("[sync] \(failures) change(s) didn't reach the server; they'll go with the next save")
            Toasts.shared.warning("Some changes weren't saved", "They'll go with the next one.", id: "sync-save")
        }
        if again {
            again = false
            await sync(pull: false)
        }
    }

    // MARK: - Push

    /// Sends every record that differs from what the server last saw. Returns how many batches failed.
    private func push(in context: ModelContext) async -> Int {
        if context.hasChanges { try? context.save() }
        var current: [String: SyncRecords.Item] = SyncRecords.all(in: context)
        for item in SyncDefaults.records() { current["\(item.kind.rawValue)/\(item.id)"] = item }

        let now = WireDate.string(.now)
        var changes: [(key: String, body: JSON, fingerprint: String?)] = []
        for (key, item) in current {
            let fingerprint = Self.fingerprint(item.payload)
            if state.sent[key] != fingerprint {
                changes.append((key, ["kind": item.kind.rawValue, "id": item.id, "updated_at": now, "payload": item.payload], fingerprint))
            }
        }
        for key in state.sent.keys where current[key] == nil {
            let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
            changes.append((key, ["kind": parts[0], "id": parts[1], "updated_at": now, "deleted": true], nil))
        }

        var failures = 0
        for start in stride(from: 0, to: changes.count, by: 500) {
            let batch = Array(changes[start..<min(start + 500, changes.count)])
            do {
                let reply = try await api.send("POST", "/v1/sync/push", ["changes": batch.map(\.body)])
                var rejected: Set<String> = []
                // A newer copy is on the server (another device): take it.
                for entry in reply["rejected"] as? [JSON] ?? [] {
                    guard let server = entry["current"] as? JSON, let raw = server["kind"] as? String,
                          let kind = SyncKind(rawValue: raw), let id = server["id"] as? String else { continue }
                    rejected.insert("\(raw)/\(id)")
                    Toasts.shared.info("Updated from your other device", "A newer copy replaced a change here.", id: "sync-newer")
                    let payload = (server["deleted"] as? Bool) == true ? nil : server["payload"] as? JSON
                    record(kind, id, applied: apply(kind, id, payload, in: context))
                }
                for change in batch where !rejected.contains(change.key) {
                    state.sent[change.key] = change.fingerprint
                }
            } catch {
                print("[sync] push failed: \(Self.describe(error))")
                failures += 1
            }
        }
        if context.hasChanges { try? context.save() }
        failures += await uploadPages(in: context)
        state.save()
        return failures
    }

    // MARK: - Document pages

    /// Each page is its own upload, named "<fileID>-<page>", so any device can fetch it.
    private func uploadPages(in context: ModelContext) async -> Int {
        let documents = (try? context.fetch(FetchDescriptor<MedicalDocument>())) ?? []
        var failures = 0
        var wanted: Set<String> = []
        for document in documents where !document.isProcessing {
            let pages = DocumentStore.pageData(for: document.fileID, count: document.pageCount)
            for (index, data) in pages.enumerated() {
                let clientID = "\(document.fileID.uuidString)-\(index)"
                wanted.insert(clientID)
                guard state.pages[clientID] == nil else { continue }
                do {
                    let reply = try await api.upload("/v1/documents", fields: ["kind": document.kind.serverKind, "client_id": clientID],
                                                     file: data, filename: "page-\(index).jpg", mimeType: "image/jpeg")
                    if let id = reply["id"] as? String { state.pages[clientID] = id }
                } catch {
                    print("[sync] page upload failed: \(Self.describe(error))")
                    failures += 1
                }
            }
        }
        // Pages of documents deleted here.
        for (clientID, serverID) in state.pages where !wanted.contains(clientID) {
            let fileID = String(clientID.prefix(36))
            guard !documents.contains(where: { $0.fileID.uuidString == fileID }) else { continue }
            do {
                try await api.send("DELETE", "/v1/documents/\(serverID)")
                state.pages[clientID] = nil
            } catch let error as APIError where error.status == 404 {
                state.pages[clientID] = nil
            } catch {
                failures += 1
            }
        }
        return failures
    }

    /// Has the backend read a just-captured document, for when this iPhone can't
    /// summarise it: uploads its pages (the same uploads sync would make) and waits
    /// for the first page to be read. Returns the server's `extracted`, or nil.
    func readOnServer(_ document: MedicalDocument) async -> JSON? {
        guard phase == .ready else { return nil }
        let pages = DocumentStore.pageData(for: document.fileID, count: document.pageCount)
        var first: String?
        for (index, data) in pages.enumerated() {
            let clientID = "\(document.fileID.uuidString)-\(index)"
            if state.pages[clientID] == nil {
                guard let reply = try? await api.upload("/v1/documents", fields: ["kind": document.kind.serverKind, "client_id": clientID],
                                                        file: data, filename: "page-\(index).jpg", mimeType: "image/jpeg"),
                      let id = reply["id"] as? String else { continue }
                state.pages[clientID] = id
            }
            if index == 0 { first = state.pages[clientID] }
        }
        state.save()
        guard let first else { return nil }
        // The worker reads it in seconds without a model, longer with one.
        for _ in 0..<40 {
            guard let row = try? await api.send("GET", "/v1/documents/\(first)") else { return nil }
            switch row["status"] as? String {
            case "ready": return row["extracted"] as? JSON
            case "failed": return nil
            default: try? await Task.sleep(for: .milliseconds(1500))
            }
        }
        return nil
    }

    /// Fetches the pages of any document this device doesn't have the images for yet.
    private func downloadPages(in context: ModelContext) async {
        let documents = ((try? context.fetch(FetchDescriptor<MedicalDocument>())) ?? []).filter { $0.pageCount > 0 }
        let missing = documents.filter { DocumentStore.page(for: $0.fileID, index: 0) == nil }
        guard !missing.isEmpty || state.pages.isEmpty else { return }
        guard let rows = try? await api.list("/v1/documents") else { return }
        for row in rows {
            if let clientID = row["client_id"] as? String, let id = row["id"] as? String { state.pages[clientID] = id }
        }
        for document in missing {
            var pages: [UIImage] = []
            for index in 0..<document.pageCount {
                guard let id = state.pages["\(document.fileID.uuidString)-\(index)"],
                      let data = try? await api.download("/v1/documents/\(id)/file"), let image = UIImage(data: data) else { break }
                pages.append(image)
            }
            if pages.count == document.pageCount { try? DocumentStore.save(pages: pages, for: document.fileID) }
        }
        state.save()
    }

    // MARK: - Local data

    private func clearLocal(keepSession: Bool = false) {
        if let context { SyncRecords.deleteAll(in: context) }
        SyncDefaults.clear()
        MetricsData.shared.clear()
        CareTakes.shared.clear()
        SyncState.delete()
        state = SyncState(userID: keepSession ? api.userID : nil)
    }

    private static func fingerprint(_ payload: JSON) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// What this device last saw of the account, kept in Application Support so it survives relaunches.
struct SyncState: Codable {
    var userID: String?
    /// The last pull's cursor.
    var cursor = 0
    /// "kind/id" → fingerprint of what the server has.
    var sent: [String: String] = [:]
    /// Uploaded page ("<fileID>-<page>") → the server's document id.
    var pages: [String: String] = [:]

    private static var url: URL { URL.applicationSupportDirectory.appending(path: "sync-state.json") }

    static func load() -> SyncState? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SyncState.self, from: data)
    }

    func save() {
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(self).write(to: Self.url, options: .atomic)
    }

    static func delete() { try? FileManager.default.removeItem(at: url) }
}

extension DocumentKind {
    /// The backend's name for it.
    var serverKind: String { self == .prescription ? "prescription" : "lab_report" }
}
