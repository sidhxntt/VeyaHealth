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
/// watches for saves: each change goes into the journal (SyncJournal) with the time
/// it was made, deletions as tombstones written when they happen, and a moment later
/// the journal's changes are pushed. A record is never deleted on the server because
/// it's missing here. Document pages travel through /v1/documents, one upload per
/// page. The app's views don't know the server exists.
///
/// Offline: SwiftData is this iPhone's copy of the account, so there's no separate
/// offline cache. An account opened on this iPhone before opens straight from that
/// copy and catches up with the server in the background, once it can be reached.
/// Changes not sent yet are in the journal (Application Support), so they survive a
/// relaunch; each write keeps its Idempotency-Key (`SyncState.keys`) until it gets
/// through.
@MainActor
@Observable
final class SyncEngine {
    static let shared = SyncEngine()

    enum Phase: Equatable {
        case signedOut, loading, ready
        case failed(String)
    }

    private(set) var phase: Phase = .signedOut
    /// The server ended the session while the app was open (signed out elsewhere, the account merged or deleted on
    /// another iPhone). This iPhone's copy and its unsent changes are kept for when the same account signs in again.
    private(set) var sessionEnded = false
    /// Counts catch-ups after opening from this iPhone's copy, so the app can rebuild what it works out from the
    /// records once the server's changes are in.
    private(set) var catchUps = 0

    /// The demo account the backend seeds (`make up` / `make seed`). Outside production the server signs
    /// anyone in by email at /v1/auth/dev; debug builds offer it as "Use the demo account" (and `make dev`).
    static let demoEmail = "demo@veyahealth.app"

    /// How someone signs in.
    enum SignInMethod {
        case apple, google
        /// Development only: the seeded demo account (`/v1/auth/dev` doesn't exist in production).
        case demo
    }

    @ObservationIgnored private let api = APIClient.shared
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var state = SyncState()
    /// The watch samples were asked for again this launch (`MetricsData.needsSamples`): once is enough.
    @ObservationIgnored private var askedForSamples = false
    /// Changes made here that the server hasn't taken yet, each stamped when it was made.
    @ObservationIgnored private var journal = SyncJournal.load()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var again = false
    /// When this iPhone last pulled (`refresh` skips a pull this soon after it).
    @ObservationIgnored private var pulledAt: Date?
    /// The launch check (`reconcile`) has run since the account opened.
    @ObservationIgnored private var reconciled = false
    /// Records the server turned down this launch (a kind it doesn't know yet, too large): sent again next launch.
    @ObservationIgnored private var held: Set<String> = []
    /// The profile and settings as last seen here ("profile/me" → key → print), to stamp each key as it changes.
    @ObservationIgnored private var seenKeys: [String: [String: String]] = [:]
    /// iOS's extra time for the push started on going to the background.
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    /// Keys for writes that aren't sync's own (deleting the account): in memory only.
    @ObservationIgnored private var keys = IdempotencyKeys()
    /// The HTTP status (and request id) of a failed write this save that's worth a crash report
    /// (`Diagnostics.worthReporting`), reported once until a save goes through.
    @ObservationIgnored private var failedStatus: Int?
    @ObservationIgnored private var failedRequestID: String?
    @ObservationIgnored private var reportedSave = false
    /// A save on this iPhone failed this launch, and the person was told.
    @ObservationIgnored private var toldSaveFailure = false
    @ObservationIgnored private var toldStorage = false
    @ObservationIgnored private var toldTooLarge = false

    /// The ways to sign in to this account ("apple", "google"), from `GET /v1/me`; nil until loaded.
    private(set) var providers: Set<String>?
    /// A link that found its own Veya Health account, to send again with `merge: true` once you say so.
    @ObservationIgnored private var pendingMerge: PendingLink?

    var isSignedIn: Bool { api.isSignedIn }
    /// Changes made here that haven't reached the server yet.
    var unsyncedCount: Int { journal.count }

    init() {
        NotificationCenter.default.addObserver(forName: APIClient.sessionEnded, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.endedElsewhere() }
        }
    }

    // MARK: - Start

    /// Signs in with Apple, Google or (development) the demo account. Throws `CancellationError` when the
    /// provider's sheet is closed. `start` then loads the account.
    func signIn(_ method: SignInMethod) async throws {
        switch method {
        case .apple: try await api.signIn(apple: try await AppleSignIn().run())
        case .google: try await api.signIn(google: try await GoogleSignIn().run())
        case .demo: try await api.signIn(email: Self.demoEmail, name: nil)
        }
    }

    /// Opens the signed-in account. Safe to call again (retry). An account this iPhone already has opens at once
    /// from its copy, and catches up with the server in the background; a first sign-in here waits for the pull.
    /// With no session, or one the server no longer accepts, it ends `.signedOut` and the app shows sign-in.
    func start(in context: ModelContext) async {
        guard phase != .loading, phase != .ready else { return }
        // A sign-in that began in a view made on the store in memory the app has since moved off
        // (`ModelStore.reopen`) opens the account on the file, never on that store.
        let context = ModelStore.isRetired(context) ? ModelStore.shared.mainContext : context
        self.context = context
        guard api.isSignedIn else {
            phase = .signedOut
            return
        }
        sessionEnded = false
        phase = .loading
        do {
            let fromCopy = try await load(in: context)
            guard api.isSignedIn else {
                phase = .signedOut
                return
            }
            phase = .ready
            if mode == .paused {
                // Running from memory: nothing is watched, journaled or sent this launch (`LaunchMode.paused`).
                tellPaused()
            } else {
                watch()
                if fromCopy { Task { await self.catchUp() } }
            }
        } catch let error as APIError where error.isUnauthorized {
            Log.auth.info("Saved session refused; signing out")
            api.forget()
            phase = .signedOut
        } catch {
            Log.sync.error("Load failed: \(Self.summary(error), privacy: .public)")
            if let error = error as? APIError, Diagnostics.worthReporting(status: error.status) {
                Diagnostics.report(area: "sync", phase: "load", status: error.status, requestID: error.requestID)
            }
            phase = .failed(Self.describe(error))
        }
    }

    /// Sends what changed here, then picks up what changed elsewhere. For coming back to the app. Within
    /// `pullGap` of the last pull it only sends (Veya Money does the same): flicking out to another app and back
    /// shouldn't cost a pull each time, and anything changed elsewhere meanwhile comes with the next one.
    func refresh() async {
        checkStorage()
        await api.checkAppleCredential()
        guard phase == .ready else { return }
        guard mode.syncs else {
            tellPaused()
            return
        }
        pushTask?.cancel()
        await sync(pull: Self.pullDue(lastPull: pulledAt))
    }

    /// How soon after a pull coming back to the app pulls again.
    static let pullGap: TimeInterval = 30

    /// Whether coming back to the app should pull: never pulled yet, `pullGap` or more since, or the clock was
    /// moved back past the last pull. Pure, for the tests.
    static func pullDue(lastPull: Date?, now: Date = .now) -> Bool {
        guard let lastPull else { return true }
        let gap = now.timeIntervalSince(lastPull)
        return gap >= pullGap || gap < 0
    }

    /// Sends what's waiting, for up to `timeout`, and returns how many changes still haven't reached the server
    /// (offline, or the server can't be reached), so signing out can warn first.
    func pushBeforeSignOut(timeout: Duration = .seconds(8)) async -> Int {
        guard phase == .ready else { return journal.count }
        pushTask?.cancel()
        let work = Task {
            // A push already under way finishes first, then one more sends anything left.
            while self.busy { try? await Task.sleep(for: .milliseconds(200)) }
            await self.sync(pull: false)
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await work.value }
            group.addTask { try? await Task.sleep(for: timeout) }
            await group.next()
            group.cancelAll()
        }
        return journal.count
    }

    /// Ends the session and clears this device's copy of the account. Changes that haven't gone up are lost with
    /// it (`pushBeforeSignOut` asks first). Offline, the server hears about the sign-out the next time it can.
    func signOut() async {
        pushTask?.cancel()
        stopWatching()
        phase = .signedOut
        sessionEnded = false
        let deviceToken = PushNotifications.shared.token
        await PushNotifications.shared.unregister()
        await api.signOut(deviceToken: deviceToken)
        clearLocal()
        LocalNotifications.removeAll()
    }

    /// Deletes the account on the server (and everything in it), then this device's copy.
    /// Throws (and changes nothing here) when the server couldn't do it.
    func deleteAccount() async throws {
        pushTask?.cancel()
        let what = "DELETE /v1/me"
        do {
            try await api.send("DELETE", "/v1/me", idempotencyKey: keys.key(for: what))
            keys.finish(what, error: nil)
        } catch {
            keys.finish(what, error: error)
            throw error
        }
        stopWatching()
        phase = .signedOut
        PushNotifications.shared.forget()
        api.forget()
        clearLocal()
        LocalNotifications.removeAll()
    }

    /// "Delete all my data", keeping the account: a tombstone for every record, made now (the caller then removes
    /// everything here, and clearing the profile and settings keys removes them from the account too).
    func markEverythingDeleted(in context: ModelContext) {
        let now = Day.now
        let here = SyncRecords.all(in: context).keys
        for key in Set(state.sent.keys).union(here) where !Self.isDefaultsRecord(key) {
            journal.deleted(key, at: now, wasSent: state.sent[key] != nil)
        }
        saveJournal()
    }

    /// The server ended the session while the app was open: stop syncing and go back to sign-in, keeping this
    /// iPhone's copy (and its unsent changes) for when the same account signs in again.
    private func endedElsewhere() {
        guard phase == .ready || phase == .loading else { return }
        Log.auth.info("Session ended by the server; keeping this iPhone's copy")
        pushTask?.cancel()
        stopWatching()
        saveState()
        saveJournal()
        providers = nil
        sessionEnded = true
        phase = .signedOut
        // Nothing about the person shows on a signed-out phone; signing in again schedules the reminders again.
        LocalNotifications.removeAll()
    }

    /// What opening the signed-in account would do to a copy kept on this iPhone (`endedElsewhere`).
    enum KeptCopy: Equatable {
        case proceed
        /// Another account is signing in, and `unsent` changes kept here for the old one would be removed by `load`.
        case wouldRemove(unsent: Int)

        /// `kept`: the account this iPhone's copy belongs to. `signingIn`: the account that just signed in, and
        /// `merged` the accounts merged into it (their changes belong to it, so `load` keeps them). Pure, for the tests.
        static func check(kept: String?, signingIn: String?, merged: [String] = [], unsent: Int) -> KeptCopy {
            guard let kept, let signingIn, unsent > 0, kept != signingIn, !merged.contains(kept) else { return .proceed }
            return .wouldRemove(unsent: unsent)
        }
    }

    /// Checked after signing in and before `start`: a different account opening here clears this iPhone's copy,
    /// unsent changes and all (signed in with Google when the kept account was Apple's, say).
    var keptCopy: KeptCopy {
        guard phase != .loading, phase != .ready else { return .proceed }
        return KeptCopy.check(kept: SyncState.load()?.userID, signingIn: api.userID, merged: api.mergedIDs, unsent: journal.count)
    }

    /// What sync does this launch, by how the store opened (`ModelStore.opening`).
    enum LaunchMode: Equatable {
        /// Syncs as usual.
        case normal
        /// The store was damaged and started again: the journal's records went with it (dropped), and everything is
        /// pulled from the start.
        case refill
        /// The store couldn't be read just now, and this launch runs from memory with its file untouched. Nothing
        /// syncs: no push, no pull, no launch scan, no journaling. The journal's unsent changes are about records in
        /// that file, and the empty store in memory isn't this iPhone's copy (every record would look missing).
        case paused

        init(_ opening: ModelStore.Opening) {
            switch opening {
            case .normal: self = .normal
            case .reset: self = .refill
            case .temporary: self = .paused
            }
        }

        /// Pushes, pulls, the launch scan and the journal run.
        var syncs: Bool { self != .paused }
    }

    private var mode: LaunchMode { LaunchMode(ModelStore.opening) }

    /// Opening the account's saved state: a refill pulls from the start and drops the journal's records (the
    /// profile and settings keys stay); otherwise both are left as they are. Returns whether the journal changed.
    /// Pure, for the tests.
    static func prepare(_ state: inout SyncState, _ journal: inout SyncJournal, for mode: LaunchMode) -> Bool {
        guard mode == .refill else { return false }
        state.cursor = 0
        journal.dropRecords()
        return true
    }

    /// Records the server has (`sent`) that are missing `here` with no change waiting: pulled again, never deleted
    /// on the server. None when paused: the store in memory is empty, not this iPhone's copy. Pure, for the tests.
    static func missingHere(sent: [String: String], here: [String: String], journal: SyncJournal, mode: LaunchMode) -> [String] {
        guard mode.syncs else { return [] }
        return sent.keys.filter { here[$0] == nil && journal.entry($0) == nil && !isDefaultsRecord($0) }
    }

    /// Opening another account needs a store to fill, and this launch is running from memory.
    struct StoreUnavailable: LocalizedError {
        var errorDescription: String? {
            "Veya Health couldn\u{2019}t open its data just now. Close the app and open it again, then sign in."
        }
    }

    /// A launch running from memory (`LaunchMode.paused`): said when the account opens and on every return.
    private func tellPaused() {
        Toasts.shared.error("Couldn\u{2019}t open your data just now",
                            "Changes you make won\u{2019}t be kept until you close Veya Health and open it again.", id: "store-paused")
    }

    /// The store's file opened after this launch ran from memory (`ModelStore.reopen`, on the main actor, before
    /// the app's views are made again on it). The account was opened on the store in memory: it's closed here, and
    /// the rebuilt app opens it again on the file (`start`), which watches, reconciles and syncs as at any launch.
    /// Nothing from memory goes up: nothing was journaled while paused, and the context in memory is let go of
    /// before any sync can run again (each one checks `phase` and `context`). The journal and the saved state are
    /// the file's, untouched, so they're kept.
    func storeReopened() {
        let failed = if case .failed = phase { true } else { false }
        pushTask?.cancel()
        stopWatching()
        context = nil
        pulledAt = nil
        reconciled = false
        held = []
        seenKeys = [:]
        phase = .signedOut
        Toasts.shared.remove("store-paused")
        // Paused, opening fails only for want of a store to fill (`StoreUnavailable`): that toast is out of date.
        if failed { Toasts.shared.remove("signin") }
    }

    /// Ends a sign-in that hasn't opened (`keptCopy` asked, and the person went back), leaving this iPhone's copy
    /// as it is for the account it belongs to.
    func cancelSignIn() async {
        guard phase != .loading, phase != .ready else { return }
        Log.auth.info("Sign-in to another account cancelled; keeping this iPhone's copy")
        await api.signOut(deviceToken: nil)
    }

    static func describe(_ error: Error) -> String {
        if let error = error as? APIError { return error.message }
        if let error = error as? URLError {
            switch error.code {
            case .cancelled:
                return "The request was cancelled"
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                return "You\u{2019}re offline. Check your connection and try again."
            case .timedOut:
                return "Veya Health is taking too long to answer. Try again in a moment."
            default:
                #if DEBUG
                return "Can't reach the server. Is the backend running? (make up)"
                #else
                return "Can\u{2019}t reach Veya Health right now. Try again in a moment."
                #endif
            }
        }
        return error.localizedDescription
    }

    /// What went wrong, safe to log: an HTTP status and code, or a URLError's number. Never a message.
    static func summary(_ error: Error) -> String {
        if let error = error as? APIError { return "HTTP \(error.status) \(error.code ?? "-"), request \(error.requestID ?? "-")" }
        if let error = error as? URLError { return "URLError \(error.code.rawValue)" }
        return "\((error as NSError).domain) \((error as NSError).code)"
    }

    /// The server couldn't be reached or couldn't answer: offline, a timeout, or a server fault.
    static func isUnreachable(_ error: Error) -> Bool {
        if let error = error as? URLError { return error.code != .cancelled }
        if let error = error as? APIError { return error.status >= 500 || error.status == 0 }
        return false
    }

    // MARK: - Sign-in methods

    /// Which sign-in to link to this account.
    enum LinkProvider {
        case apple, google
    }

    private enum PendingLink {
        case apple(AppleSignIn.Result)
        case google(GoogleSignIn.Result)
    }

    /// Linking a sign-in that already has its own Veya Health account. `merge()` moves that account into this one.
    struct MergeNeeded: LocalizedError {
        var errorDescription: String?
    }

    /// Reads the ways to sign in to this account (`providers`).
    func loadAccount() async {
        guard api.isSignedIn, let me = try? await api.me() else { return }
        providers = Set(me["providers"] as? [String] ?? [])
    }

    /// Attaches Sign in with Apple or Google to this account, so it opens this account on another iPhone.
    /// Throws `CancellationError` when the sheet is closed, and `MergeNeeded` when that sign-in has its own
    /// account (then `merge()` or `cancelMerge()`).
    func link(_ provider: LinkProvider) async throws {
        switch provider {
        case .apple: try await linking(.apple(try await AppleSignIn().run()))
        case .google: try await linking(.google(try await GoogleSignIn().run()))
        }
        Log.auth.info("Linked \(provider == .apple ? "Apple" : "Google", privacy: .public) to the account")
    }

    /// Moves the other account (its records, settings and sign-ins) into this one, which deletes it, then pulls
    /// everything again so its records show here.
    func merge() async throws {
        guard let pending = pendingMerge else { return }
        try await linking(pending, merge: true)
        pendingMerge = nil
        Log.auth.info("Merged another account into this one")
        // A lot is new, some of it from before the cursor: pull everything.
        state.cursor = 0
        saveState()
        await refresh()
    }

    func cancelMerge() {
        pendingMerge = nil
    }

    private func linking(_ pending: PendingLink, merge: Bool = false) async throws {
        let reply: JSON
        do {
            switch pending {
            case let .apple(result): reply = try await api.link(apple: result, merge: merge)
            case let .google(result): reply = try await api.link(google: result, merge: merge)
            }
        } catch let error as APIError where error.status == 409 && error.canMerge && !merge {
            pendingMerge = pending
            throw MergeNeeded(errorDescription: error.message)
        }
        if let list = reply["providers"] as? [String] { providers = Set(list) }
    }

    // MARK: - Load

    /// Opens the signed-in account. Returns true when it opened from this iPhone's copy (the server is caught up
    /// with in the background), false when it pulled first (the account is new to this iPhone).
    private func load(in context: ModelContext) async throws -> Bool {
        guard let userID = api.userID else { return false }
        let saved = SyncState.load()
        let sameAccount = saved?.userID == userID
        // This iPhone's account was merged into the one signing in: its changes belong here now.
        let mergedHere = saved?.userID.map(api.mergedIDs.contains) ?? false
        if let saved, sameAccount || mergedHere {
            state = saved
            // Running from memory, the store's file untouched: the saved state and the journal stay exactly as they
            // are (nothing dropped, nothing pulled, nothing saved), for the next launch to sync against the file.
            if mode == .paused { return true }
            if state.lastSync == nil { state.lastSync = SyncState.savedAt }
            if mergedHere {
                Log.sync.info("This iPhone's account was merged into this one: keeping its changes, pulling everything")
                state.userID = userID
                state.cursor = 0
            }
            // The store had to be started again: pull everything (nothing is deleted on the server for it).
            if Self.prepare(&state, &journal, for: mode) { saveJournal() }
            saveState()
            if saved.cursor > 0 { return true }
        } else {
            // Another account (or none) needs a store to fill: not in a launch running from memory, whose file
            // (and the other account's unsent changes in it) is left as it is.
            guard mode != .paused else { throw StoreUnavailable() }
            // Another account (or none) was on this device: start from its records only.
            clearLocal(keepSession: true)
            state = SyncState(userID: userID)
        }
        try await pull(in: context)
        Task { await self.api.sendPendingSignOuts() }
        return false
    }

    /// After opening from this iPhone's copy: sends what changed here, then pulls. When the server can't be
    /// reached, a toast says this iPhone's copy is showing, with Retry.
    private func catchUp() async {
        await api.sendPendingSignOuts()
        await api.checkAppleCredential()
        checkStorage()
        await sync(pull: true)
        catchUps += 1
    }

    /// Pulls now, throwing when the server can't be reached (the server toast's Retry).
    func pullNow() async throws {
        guard let context else { return }
        try await pull(in: context)
    }

    private func pull(in context: ModelContext) async throws {
        // The demo account's watch samples, when they're gone or only partly here: those two kinds from the start
        // (the same pull a newly learned kind gets). Once a launch, so an account with none isn't asked each time.
        let samples = !askedForSamples && MetricsData.shared.needsSamples
        if samples {
            askedForSamples = true
            state.unknownKinds.formUnion(["metric_day", "metrics"])
        }
        try await pullLearnedKinds(in: context)
        if samples { MetricsData.shared.samplesAsked() }
        var changes: [JSON] = []
        var since = state.cursor
        while true {
            let page = try await api.send("GET", "/v1/sync/pull?since=\(since)&limit=1000")
            changes += page["changes"] as? [JSON] ?? []
            since = page["cursor"] as? Int ?? since
            if (page["has_more"] as? Bool) != true { break }
        }
        take(changes, in: context)
        state.cursor = since
        state.lastSync = .now
        pulledAt = .now
        // This iPhone has the account's copy now: from here on, what changes here is the person's doing.
        state.pulledOnce = true
        saveState()
        await downloadPages(in: context)
    }

    /// Kinds an older version of this app skipped (it didn't know them) and this one knows: pulled again from the
    /// start, once.
    private func pullLearnedKinds(in context: ModelContext) async throws {
        let learned = Self.learnedKinds(state.unknownKinds)
        guard !learned.isEmpty else { return }
        let only = learned.map { "kind=\($0)" }.joined(separator: "&")
        var changes: [JSON] = []
        var since = 0
        while true {
            let page = try await api.send("GET", "/v1/sync/pull?since=\(since)&limit=1000&\(only)")
            changes += page["changes"] as? [JSON] ?? []
            since = page["cursor"] as? Int ?? since
            if (page["has_more"] as? Bool) != true { break }
        }
        Log.sync.info("Pulled \(changes.count, privacy: .public) record(s) of kinds this version learned")
        take(changes, in: context)
        state.unknownKinds.subtract(learned)
    }

    /// The skipped kinds this version knows. Pure, for the tests.
    static func learnedKinds(_ skipped: Set<String>) -> [String] {
        skipped.filter { SyncKind(rawValue: $0) != nil || ["metric_day", "metrics"].contains($0) }.sorted()
    }

    /// Applies pulled changes, parents before the logs that point at them.
    private func take(_ changes: [JSON], in context: ModelContext) {
        let order = Dictionary(uniqueKeysWithValues: SyncKind.allCases.enumerated().map { ($1.rawValue, $0) })
        let sorted = changes.sorted {
            (order[$0["kind"] as? String ?? ""] ?? 99, $0["seq"] as? Int ?? 0) < (order[$1["kind"] as? String ?? ""] ?? 99, $1["seq"] as? Int ?? 0)
        }
        var metrics = false
        for change in sorted {
            guard let raw = change["kind"] as? String, let id = change["id"] as? String else { continue }
            let payload = (change["deleted"] as? Bool) == true ? nil : change["payload"] as? JSON
            // Watch metrics are read-only here: kept apart, never pushed back.
            if MetricsData.shared.apply(kind: raw, id: id, payload: payload) {
                metrics = true
                continue
            }
            guard let kind = SyncKind(rawValue: raw) else {
                // A newer app's kind: pulled again once this app learns it (after an update).
                state.unknownKinds.insert(raw)
                continue
            }
            take(kind, id, payload, in: context)
        }
        if metrics { MetricsData.shared.save() }
        saveContext(context)
    }

    /// The server's copy of one record, unless this iPhone has a change to it that hasn't gone up: that goes
    /// first, and the server keeps whichever was made later (sending its own back if that's the one).
    private func take(_ kind: SyncKind, _ id: String, _ payload: JSON?, in context: ModelContext) {
        if kind == .profile || kind == .setting {
            applyDefaults(kind, payload)
            return
        }
        let key = Self.key(kind, id)
        guard journal.entry(key) == nil else { return }
        record(kind, id, applied: SyncRecords.apply(kind: kind, id: id, payload: payload, in: context))
    }

    /// The server's profile or settings, key by key: keys changed here that haven't gone up yet stay as they are.
    private func applyDefaults(_ kind: SyncKind, _ payload: JSON?) {
        let record = Self.key(kind, SyncDefaults.id)
        let pending = Set(journal.changedKeys(record).keys)
        SyncDefaults.apply(kind, payload, keeping: pending)
        let here = SyncDefaults.prints(SyncDefaults.values(for: kind))
        let server = SyncDefaults.prints((payload ?? [:]).filter { !($0.value is NSNull) })
        var prints: [String: String] = [:]
        for key in SyncDefaults.keys(for: kind) {
            prints[key] = pending.contains(key) ? server[key] : here[key]
        }
        state.keyPrints[record] = prints
        seenKeys[record] = here
    }

    /// What the server now has for one record, as this device encodes it.
    private func record(_ kind: SyncKind, _ id: String, applied payload: JSON?) {
        state.sent[Self.key(kind, id)] = payload.map(SyncRecords.fingerprint)
    }

    // MARK: - Watch

    /// Where watching the profile and settings starts: what the server last had, when known, so a key changed
    /// while nothing was watching shows as a change; otherwise what's here now.
    nonisolated static func watchFrom(server: [String: String]?, here: [String: String]) -> [String: String] {
        if let server, !server.isEmpty { return server }
        return here
    }

    private func watch() {
        guard observers.isEmpty else { return }
        for kind in [SyncKind.profile, .setting] {
            let record = Self.key(kind, SyncDefaults.id)
            // From what the server last had, not from what's here now: a key changed while nothing was watching (a
            // launch run from memory, `LaunchMode.paused`, or the app closed before it was journaled) is then
            // journaled below like any other change.
            seenKeys[record] = Self.watchFrom(server: state.keyPrints[record], here: SyncDefaults.prints(SyncDefaults.values(for: kind)))
        }
        journalKeys()
        let center = NotificationCenter.default
        // Each change is stamped as it's saved: before the save, while a deleted record can still be read.
        observers.append(center.addObserver(forName: ModelContext.willSave, object: nil, queue: nil) { [weak self] note in
            // Posted on the saving context's thread: the main context's, the only one that saves.
            guard Thread.isMainThread else { return }
            nonisolated(unsafe) let context = note.object as? ModelContext
            MainActor.assumeIsolated {
                guard let context else { return }
                self?.journalChanges(in: context)
            }
        })
        observers.append(center.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.schedulePush() }
        })
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.journalKeys() else { return }
                self.schedulePush()
            }
        })
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pushInBackground() }
        })
    }

    private func stopWatching() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    /// Writes this save's changes to the journal, each stamped now: what was inserted or changed (unless it's back
    /// to what the server has, as after a pull) and what was deleted, with the logs a deletion takes along.
    private func journalChanges(in context: ModelContext) {
        // A late save into the store in memory the app has moved off (`ModelStore.reopen`) isn't this iPhone's copy.
        guard phase == .ready, mode.syncs, !ModelStore.isRetired(context) else { return }
        // By the server-checked clock (`Day.now`): a phone whose clock was set back would otherwise stamp its
        // changes older than the server's copy, and every edit would be undone as "a newer copy".
        if journal.record(SyncJournal.Changes(of: context), at: Day.now, sent: state.sent) { saveJournal() }
    }

    /// A save made while sync isn't watching: Taken or Skip on a dose reminder, in a launch in the background
    /// (`MedicationReminders.respond`). Its changes go into the journal stamped `date`, the time of the tap, so the
    /// next sync sends them with that time and not the last sync's (which an older change from another phone would
    /// beat). While sync is watching, the save was journaled as it happened (`journalChanges`).
    func journalSave(_ changes: SyncJournal.Changes, at date: Date) {
        // Running from memory: that save isn't in the store's file, so it isn't a change to send.
        guard phase != .ready, mode.syncs, !changes.isEmpty else { return }
        // Not opened this launch: what the server has is in the saved state.
        let sent = state.userID == nil ? SyncState.load()?.sent ?? [:] : state.sent
        if journal.record(changes, at: date, sent: sent) { saveJournal() }
    }

    /// Stamps each profile or settings key that changed since last seen. Returns whether any did.
    @discardableResult
    private func journalKeys() -> Bool {
        // Before the account's copy is here (a fresh install, a new phone), empty values aren't changes.
        guard phase == .ready, mode.syncs, state.pulledOnce else { return false }
        let now = Day.now
        var changed = false
        for kind in [SyncKind.profile, .setting] {
            let record = Self.key(kind, SyncDefaults.id)
            let prints = SyncDefaults.prints(SyncDefaults.values(for: kind))
            for key in SyncDefaults.changedKeys(prints, from: seenKeys[record] ?? [:]) {
                if let server = state.keyPrints[record], prints[key] == server[key] {
                    journal.dropKey(record, key)
                } else {
                    journal.keyChanged(record, key, at: now)
                }
                changed = true
            }
            seenKeys[record] = prints
        }
        if changed { saveJournal() }
        return changed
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

    /// Going to the background: the push asks iOS for time to finish, so it isn't cut off halfway.
    private func pushInBackground() {
        pushTask?.cancel()
        endBackgroundTask()
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Veya Health sync") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
        Task {
            await self.sync(pull: false)
            self.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// One at a time; a change mid-sync queues another round.
    private func sync(pull shouldPull: Bool) async {
        // Too old for the backend (AppConfig): changes stay here and go up once the app is updated. Running from
        // memory (`LaunchMode.paused`): nothing goes either way, so the empty store isn't sent as this iPhone's copy.
        guard phase == .ready, mode.syncs, let context, !AppConfig.shared.updateRequired else { return }
        if busy {
            again = true
            if shouldPull { againPull = true }
            return
        }
        busy = true
        let failures = await push(in: context)
        if shouldPull && phase == .ready {
            do {
                try await pull(in: context)
                Toasts.shared.remove("server")
            } catch {
                Log.sync.notice("Pull failed: \(Self.summary(error), privacy: .public)")
                if let error = error as? APIError, Diagnostics.worthReporting(status: error.status) {
                    Diagnostics.report(area: "sync", phase: "load", status: error.status, requestID: error.requestID)
                }
                if phase == .ready, Self.isUnreachable(error) {
                    // The server can't be reached: a toast with Retry (DESIGN.md › Toasts).
                    Toasts.shared.error("Can\u{2019}t reach Veya Health", "You\u{2019}re seeing what\u{2019}s on this iPhone. " + Self.describe(error),
                                        id: "server", action: "Retry", then: ("Back online", "Everything\u{2019}s up to date")) {
                        try await SyncEngine.shared.pullNow()
                    }
                }
            }
        }
        busy = false
        // A server fault or a malformed write is worth a crash report, once until a save goes through.
        if let status = failedStatus {
            if !reportedSave { Diagnostics.report(area: "sync", phase: "save", status: status, requestID: failedRequestID) }
            reportedSave = true
        } else if failures == 0 {
            reportedSave = false
        }
        if failures > 0 && phase == .ready {
            Log.sync.notice("\(failures, privacy: .public) change(s) didn't reach the server; they'll go with the next save")
            Toasts.shared.warning("Saved on this iPhone", "It goes to your account once Veya Health can be reached.", id: "sync-save")
        }
        if again {
            again = false
            let pullToo = againPull
            againPull = false
            await sync(pull: pullToo)
        }
    }

    @ObservationIgnored private var againPull = false

    // MARK: - Push

    /// One change going up, and what to note once the server has it.
    private struct Outgoing {
        let key: String
        let body: JSON
        /// The record's fingerprint, or for the profile and settings the digest of what's sent.
        let fingerprint: String
        let deleted: Bool
        let changedAt: Date
        /// The profile or settings: each key sent → its print (nil: removed) and when it changed.
        var keys: [String: (print: String?, changedAt: Date)] = [:]
    }

    /// Sends the journal's changes. Returns how many batches failed.
    private func push(in context: ModelContext) async -> Int {
        failedStatus = nil
        failedRequestID = nil
        saveContext(context)
        if !reconciled { await reconcile(in: context) }
        journalKeys()

        var changes: [Outgoing] = []
        for (key, entry) in journal.entries where !held.contains(key) {
            guard let split = Self.split(key), split.0 != .profile, split.0 != .setting else {
                journal.drop(key)
                continue
            }
            let (kind, id) = split
            if entry.deleted {
                let body: JSON = ["kind": kind.rawValue, "id": id, "updated_at": WireDate.string(entry.changedAt), "deleted": true]
                changes.append(Outgoing(key: key, body: body, fingerprint: "deleted", deleted: true, changedAt: entry.changedAt))
            } else if let item = SyncRecords.item(kind, id, in: context) {
                let fingerprint = SyncRecords.fingerprint(item.payload)
                if state.sent[key] == fingerprint {
                    journal.drop(key)
                    continue
                }
                let body: JSON = ["kind": kind.rawValue, "id": id, "updated_at": WireDate.string(entry.changedAt), "payload": item.payload]
                changes.append(Outgoing(key: key, body: body, fingerprint: fingerprint, deleted: false, changedAt: entry.changedAt))
            } else {
                // Changed, then gone without a deletion being seen: nothing is deleted on the server for that.
                Log.sync.notice("A changed record is missing here; leaving the server's copy alone")
                journal.drop(key)
            }
        }
        for kind in [SyncKind.profile, .setting] {
            let record = Self.key(kind, SyncDefaults.id)
            let values = SyncDefaults.values(for: kind)
            let decided = Self.keysToSend(changed: Set(journal.changedKeys(record).keys), here: Set(values.keys),
                                          server: state.keyPrints[record], pulledOnce: state.pulledOnce)
            for key in decided.drop { journal.dropKey(record, key) }
            let changed = journal.changedKeys(record).filter { decided.send.contains($0.key) }
            guard !changed.isEmpty, !held.contains(record), let newest = changed.values.max() else { continue }
            let prints = SyncDefaults.prints(values)
            var payload: JSON = [:]
            var times: JSON = [:]
            var sent: [String: (print: String?, changedAt: Date)] = [:]
            for (key, at) in changed {
                payload[key] = values[key] ?? NSNull()
                times[key] = WireDate.string(at)
                sent[key] = (prints[key], at)
            }
            let body: JSON = ["kind": kind.rawValue, "id": SyncDefaults.id, "updated_at": WireDate.string(newest), "payload": payload, "key_times": times]
            changes.append(Outgoing(key: record, body: body, fingerprint: SyncRecords.fingerprint(payload), deleted: false, changedAt: newest, keys: sent))
        }

        var failures = 0
        for start in stride(from: 0, to: changes.count, by: 500) {
            failures += await send(Array(changes[start..<min(start + 500, changes.count)]), in: context)
        }
        saveContext(context)
        failures += await uploadPages(in: context)
        saveState()
        saveJournal()
        return failures
    }

    /// Sends one batch. One the server finds too big to take (413) goes again in halves, so a single large
    /// record can't hold up the rest; one too big on its own is kept here until the next launch. Returns how
    /// many sends failed.
    private func send(_ batch: [Outgoing], in context: ModelContext) async -> Int {
        // The same batch keeps its key until it gets through (named by what it changes).
        let what = "POST /v1/sync/push " + Self.digest(batch.map { "\($0.key)=\($0.fingerprint)" }.sorted().joined(separator: "\n"))
        do {
            // Every deletion here was made by someone deleting something (never worked out from a record
            // being missing), so the server's guard against many at once doesn't hold them back.
            let reply = try await api.send("POST", "/v1/sync/push", ["changes": batch.map(\.body), "explicit_deletes": true],
                                           idempotencyKey: state.keys.key(for: what))
            state.keys.finish(what, error: nil)
            state.lastSync = .now
            var notTaken: Set<String> = []
            // A newer copy is on the server (another device): take it.
            for entry in reply["rejected"] as? [JSON] ?? [] {
                guard let server = entry["current"] as? JSON, let raw = server["kind"] as? String,
                      let kind = SyncKind(rawValue: raw), let id = server["id"] as? String,
                      let outgoing = batch.first(where: { $0.key == Self.key(kind, id) }) else { continue }
                notTaken.insert(outgoing.key)
                let payload = (server["deleted"] as? Bool) == true ? nil : server["payload"] as? JSON
                takeRejected(outgoing, kind: kind, id: id, payload: payload, in: context)
            }
            // What the server couldn't take: the rest of the batch still went.
            for skip in reply["skipped"] as? [JSON] ?? [] {
                let key = "\(skip["kind"] as? String ?? "")/\(skip["id"] as? String ?? "")"
                let reason = skip["reason"] as? String ?? ""
                notTaken.insert(key)
                Log.sync.notice("The server skipped a record: \(reason, privacy: .public)")
                if SyncSkip.action(for: reason) == .holdUntilLaunch { held.insert(key) }
                if reason == "too_large" { tellTooLarge() }
            }
            for change in batch where !notTaken.contains(change.key) {
                noteSent(change)
            }
            return 0
        } catch let error as APIError where error.status == 413 {
            state.keys.finish(what, error: error)
            guard batch.count > 1 else {
                held.insert(batch[0].key)
                tellTooLarge()
                return 0
            }
            let half = batch.count / 2
            let first = await send(Array(batch[..<half]), in: context)
            return first + (await send(Array(batch[half...]), in: context))
        } catch {
            state.keys.finish(what, error: error)
            Log.sync.notice("Push failed: \(Self.summary(error), privacy: .public)")
            noteFailure(error)
            return 1
        }
    }

    private func tellTooLarge() {
        guard !toldTooLarge else { return }
        toldTooLarge = true
        Toasts.shared.warning("One entry is too large to sync", "It\u{2019}s kept on this iPhone. Everything else is in your account.", id: "sync-large")
    }

    /// The server has this change now.
    private func noteSent(_ change: Outgoing) {
        if change.keys.isEmpty {
            state.sent[change.key] = change.deleted ? nil : change.fingerprint
            journal.sent(change.key, changedAt: change.changedAt)
        } else {
            for (key, sent) in change.keys {
                state.keyPrints[change.key, default: [:]][key] = sent.print
                journal.keySent(change.key, key, changedAt: sent.changedAt)
            }
        }
    }

    /// The server kept a newer copy: take it, unless this iPhone changed the record again while the push was out
    /// (that goes next time, against the server's copy).
    private func takeRejected(_ outgoing: Outgoing, kind: SyncKind, id: String, payload: JSON?, in context: ModelContext) {
        Toasts.shared.info("Updated from your other device", "A newer copy replaced a change here.", id: "sync-newer")
        if kind == .profile || kind == .setting {
            for (key, sent) in outgoing.keys { journal.keySent(outgoing.key, key, changedAt: sent.changedAt) }
            applyDefaults(kind, payload)
            return
        }
        guard journal.entry(outgoing.key)?.changedAt == outgoing.changedAt else { return }
        journal.drop(outgoing.key)
        record(kind, id, applied: SyncRecords.apply(kind: kind, id: id, payload: payload, in: context))
    }

    /// Once a launch, reading off the main thread: finds changes the journal never saw (made before this version,
    /// or saved some other way) and journals them. A record the server has that's missing here is never deleted on
    /// the server for that: everything is pulled again instead, which fills it back in.
    private func reconcile(in context: ModelContext) async {
        // Only against the account's copy: before the first pull, everything here would look changed; running from
        // memory, every record would look missing.
        guard state.pulledOnce, mode.syncs else { return }
        reconciled = true
        let scanner = SyncScanner(modelContainer: context.container)
        // Fields kept for a newer app that this version now writes itself (it was updated): taken in first, so
        // they go up as they are and not as the new property's default (SyncUnknown).
        let learned = await scanner.learned()
        for key in learned {
            if let (kind, id) = Self.split(key) { SyncRecords.adoptLearned(kind, id, in: context) }
        }
        if !learned.isEmpty { saveContext(context) }
        let prints = await scanner.fingerprints()
        // When those changes were made isn't known: after the last sync, so a newer edit from another device wins.
        let stamp = state.lastSync ?? SyncState.savedAt ?? .now
        for (key, print) in prints where state.sent[key] != print && journal.entry(key) == nil {
            journal.changed(key, at: stamp)
        }
        let missing = Self.missingHere(sent: state.sent, here: prints, journal: journal, mode: mode)
        if !missing.isEmpty {
            Log.sync.notice("\(missing.count, privacy: .public) record(s) the server has are missing here: pulling everything again, deleting nothing")
            for key in missing { state.sent[key] = nil }
            state.cursor = 0
        }
        // Before per-key sync: if the profile or settings match what the server had, start from there; otherwise
        // every key goes up, stamped like the rest.
        for kind in [SyncKind.profile, .setting] {
            let record = Self.key(kind, SyncDefaults.id)
            guard state.keyPrints[record] == nil else { continue }
            let values = SyncDefaults.values(for: kind)
            if state.sent[record] == SyncRecords.fingerprint(values) {
                state.keyPrints[record] = SyncDefaults.prints(values)
            } else {
                state.keyPrints[record] = [:]
                for key in values.keys { journal.keyChanged(record, key, at: stamp) }
            }
        }
        saveJournal()
        saveState()
    }

    /// Which changed profile or settings keys go up: none before this iPhone has had the account's copy (a fresh
    /// install's empty values aren't the person's changes), and never the removal of a key the server doesn't have.
    /// `drop`: keys to forget. Pure, for the tests.
    static func keysToSend(changed: Set<String>, here: Set<String>, server: [String: String]?, pulledOnce: Bool)
        -> (send: Set<String>, drop: Set<String>) {
        guard pulledOnce else { return ([], []) }
        let drop = changed.filter { !here.contains($0) && server?[$0] == nil }
        return (changed.subtracting(drop), drop)
    }

    static func key(_ kind: SyncKind, _ id: String) -> String { "\(kind.rawValue)/\(id)" }

    /// "kind/id" back into its parts (nil for a kind this version doesn't know).
    static func split(_ key: String) -> (SyncKind, String)? {
        let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2, let kind = SyncKind(rawValue: parts[0]) else { return nil }
        return (kind, parts[1])
    }

    private static func isDefaultsRecord(_ key: String) -> Bool {
        key.hasPrefix(SyncKind.profile.rawValue + "/") || key.hasPrefix(SyncKind.setting.rawValue + "/")
    }

    // MARK: - Saving here

    private func saveContext(_ context: ModelContext) {
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch {
            reportSaveFailure(error)
        }
    }

    private func saveState() {
        state.save { error in
            Task { @MainActor in SyncEngine.shared.reportSaveFailure(error) }
        }
    }

    private func saveJournal() {
        do {
            try journal.save()
        } catch {
            reportSaveFailure(error)
        }
    }

    /// A save on this iPhone failed, most often because it's out of space. Said once a launch.
    func reportSaveFailure(_ error: Error) {
        Log.sync.error("Save failed: \(Self.summary(error), privacy: .public)")
        guard !toldSaveFailure else { return }
        toldSaveFailure = true
        if Self.isOutOfSpace(error) {
            Toasts.shared.error("Your iPhone is out of space", "New entries can\u{2019}t be kept until you free up some space.", id: "save-failed")
        } else {
            Toasts.shared.error("Couldn\u{2019}t save on this iPhone", "Your latest change may not be kept. Try it again in a moment.", id: "save-failed")
        }
    }

    /// Out of space, however the error says it (a file write, POSIX, SQLite's "database or disk is full").
    static func isOutOfSpace(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError { return true }
        if error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC) { return true }
        if error.domain == "NSSQLiteErrorDomain" && error.code == 13 { return true }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? Error { return isOutOfSpace(underlying) }
        return false
    }

    /// Warns once a launch when the iPhone is nearly full, before saves start failing.
    private func checkStorage() {
        guard !toldStorage,
              let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let free = values.volumeAvailableCapacityForImportantUsage, free < 150_000_000 else { return }
        toldStorage = true
        Toasts.shared.warning("Your iPhone is almost full", "Free up some space so new entries keep saving.", id: "storage")
    }

    // MARK: - Document pages

    /// Each page is its own upload, named "<fileID>-<page>" and sent with its document (`group`), its place, the
    /// page count and (a page from a PDF) its own text, so the server reads a document's pages together and any device can fetch them. The server reads
    /// only documents this iPhone couldn't (`awaitingServer`); the others are just kept there, never read again.
    private func uploadPages(in context: ModelContext) async -> Int {
        let fetched = try? context.fetch(FetchDescriptor<MedicalDocument>())
        let documents = fetched ?? []
        // A page is deleted on the server only when this iPhone can say which documents it has: never when that
        // read failed, and never before the first pull after the store was started again (an empty store isn't
        // "every document deleted").
        let canDelete = fetched != nil && !(ModelStore.wasReset && pulledAt == nil)
        var failures = 0
        var wanted: Set<String> = []
        for document in documents where !document.isProcessing {
            let firstID = "\(document.fileID.uuidString)-0"
            let hadFirst = state.pages[firstID] != nil
            var sentLate = false
            for index in 0..<document.pageCount {
                let clientID = "\(document.fileID.uuidString)-\(index)"
                wanted.insert(clientID)
                guard state.pages[clientID] == nil, let data = DocumentStore.pageData(for: document.fileID, index: index) else { continue }
                do {
                    if let id = try await uploadPage(data, index: index, of: document, read: document.awaitingServer) {
                        state.pages[clientID] = id
                        if index > 0, hadFirst { sentLate = true }
                    }
                } catch {
                    Log.sync.notice("Page upload failed: \(Self.summary(error), privacy: .public)")
                    noteFailure(error)
                    failures += 1
                }
            }
            // A page that went up after the server had read the document: the server reads it again with that
            // page, and this iPhone waits for that reading (`collectReadings`) unless its values were set by hand.
            if sentLate, !document.awaitingServer, !document.valuesEdited, let first = state.pages[firstID],
               let row = try? await api.send("GET", "/v1/documents/\(first)"), (row["status"] as? String) == "processing" {
                document.awaitingServer = true
            }
        }
        // Pages of documents deleted here.
        for (clientID, serverID) in state.pages where canDelete && !wanted.contains(clientID) {
            let fileID = String(clientID.prefix(36))
            guard !documents.contains(where: { $0.fileID.uuidString == fileID }) else { continue }
            let what = "DELETE /v1/documents/\(serverID)"
            do {
                try await api.send("DELETE", "/v1/documents/\(serverID)", idempotencyKey: state.keys.key(for: what))
                state.keys.finish(what, error: nil)
                state.pages[clientID] = nil
            } catch let error as APIError where error.status == 404 {
                state.keys.finish(what, error: error)
                state.pages[clientID] = nil
            } catch {
                state.keys.finish(what, error: error)
                noteFailure(error)
                failures += 1
            }
        }
        return failures
    }

    /// What the backend made of a document (`readOnServer`).
    enum ServerReading {
        /// What it read (`Extracted` in server/app/schemas/documents.py).
        case read(JSON)
        /// Not read yet, or the server couldn't be reached: the document waits (`awaitingServer`) and the reading
        /// is fetched later (`collectReadings`), or asked for again with the next sync.
        case waiting
        /// It couldn't read it either, and says why.
        case failed(String)
        /// Reading on the server is switched off (`features.document_reading`).
        case off
    }

    /// Has the backend read a document this iPhone couldn't find values in: uploads its pages together (the same
    /// uploads sync would make), asks for a reading if they were only kept before, and waits up to a minute.
    func readOnServer(_ document: MedicalDocument) async -> ServerReading {
        guard AppConfig.shared.documentReading else { return .off }
        guard phase == .ready else { return .waiting }
        let fileID = document.fileID
        // The first page went up just now: a "failed" that follows is this reading's own, not an old one to try again.
        var sentFirst = false
        for index in 0..<document.pageCount {
            let clientID = "\(fileID.uuidString)-\(index)"
            guard state.pages[clientID] == nil, let data = DocumentStore.pageData(for: fileID, index: index) else { continue }
            do {
                if let id = try await uploadPage(data, index: index, of: document, read: true) {
                    state.pages[clientID] = id
                    if index == 0 { sentFirst = true }
                }
            } catch let error as APIError where index == 0 && (400..<500).contains(error.status) && ![401, 408, 409, 429].contains(error.status) {
                state.save()
                return .failed(error.message)
            } catch {
                Log.sync.notice("Page upload failed: \(Self.summary(error), privacy: .public)")
            }
        }
        state.save()
        guard let first = state.pages["\(fileID.uuidString)-0"] else { return .waiting }
        // The worker reads it in seconds without a model, longer with one (and waits a moment for every page).
        var asked = false
        for _ in 0..<40 {
            guard let row = try? await api.send("GET", "/v1/documents/\(first)") else { return .waiting }
            switch row["status"] as? String {
            case "ready":
                return (row["extracted"] as? JSON).map(ServerReading.read) ?? .failed(DocumentProcessor.unreadable)
            case "failed" where asked || sentFirst:
                return .failed(row["error"] as? String ?? DocumentProcessor.unreadable)
            case "failed", "stored":
                // Kept without being read, or read before and failed (Try again): read it now, once.
                guard !asked else { return .waiting }
                asked = true
                _ = try? await api.send("POST", "/v1/documents/\(first)/retry")
            default:
                try? await Task.sleep(for: .milliseconds(1500))
            }
        }
        return .waiting
    }

    /// Fills in readings that finished after the app stopped waiting (`awaitingServer`), for the "ready" push:
    /// `collectReadings(in:)` also runs after every pull (launch, coming back to the app, Retry).
    func collectReadings() async {
        guard phase == .ready, let context else { return }
        await collectReadings(in: context)
    }

    private func collectReadings(in context: ModelContext) async {
        let waiting = ((try? context.fetch(FetchDescriptor<MedicalDocument>(predicate: #Predicate { $0.awaitingServer }))) ?? [])
            .filter { !$0.isProcessing }
        for document in waiting {
            // Not uploaded yet: it goes up (to be read) with the next sync.
            guard let id = state.pages["\(document.fileID.uuidString)-0"] else { continue }
            do {
                let row = try await api.send("GET", "/v1/documents/\(id)")
                switch row["status"] as? String {
                case "ready":
                    guard let read = row["extracted"] as? JSON else { continue }
                    DocumentProcessor.apply(read, to: document, in: context)
                    DocumentProcessor.markCopy(document, in: context)
                case "failed":
                    document.awaitingServer = false
                    if !DocumentProcessor.hasValues(document) {
                        document.readFailure = row["error"] as? String ?? DocumentProcessor.unreadable
                    }
                case "stored":
                    // Sent before this iPhone knew it needed the server's reading.
                    _ = try? await api.send("POST", "/v1/documents/\(id)/retry")
                default:
                    continue
                }
            } catch let error as APIError where error.status == 404 {
                // Gone from the server: uploaded again with the next sync.
                for index in 0..<document.pageCount { state.pages["\(document.fileID.uuidString)-\(index)"] = nil }
            } catch {
                continue
            }
        }
        if context.hasChanges { try? context.save() }
        state.save()
    }

    /// Uploads one page of a document, with an Idempotency-Key kept until it gets through (so a retry, even after a
    /// relaunch, can't make a second copy; the server also returns the page it already has for the same name).
    /// `read`: whether the server should read the document. Returns the server's id for the page.
    private func uploadPage(_ data: Data, index: Int, of document: MedicalDocument, read: Bool) async throws -> String? {
        let clientID = "\(document.fileID.uuidString)-\(index)"
        let what = "POST /v1/documents \(clientID)"
        var fields = [
            "kind": document.kind.serverKind, "client_id": clientID, "group": document.fileID.uuidString,
            "page": String(index), "page_count": String(document.pageCount), "read": read ? "true" : "false",
        ]
        // A page drawn from a PDF goes with that page's own text, which the server reads instead of guessing by OCR.
        if let text = DocumentStore.pageText(for: document.fileID, index: index) { fields["text"] = String(text.prefix(60_000)) }
        do {
            let reply = try await api.upload("/v1/documents", fields: fields, file: data, filename: "page-\(index).jpg",
                                             mimeType: "image/jpeg", idempotencyKey: state.keys.key(for: what))
            state.keys.finish(what, error: nil)
            return reply["id"] as? String
        } catch {
            state.keys.finish(what, error: error)
            throw error
        }
    }

    /// Keeps the first failure this save that's worth a crash report.
    private func noteFailure(_ error: Error) {
        guard failedStatus == nil, let error = error as? APIError, Diagnostics.worthReporting(status: error.status) else { return }
        failedStatus = error.status
        failedRequestID = error.requestID
    }

    /// Fetches the pages this device doesn't have yet (a new iPhone), each on its own, so one page missing on the
    /// server doesn't keep the others away. Then fills in readings that finished meanwhile and restarts any reading
    /// cut short (the app closed or crashed mid-reading).
    private func downloadPages(in context: ModelContext) async {
        let documents = ((try? context.fetch(FetchDescriptor<MedicalDocument>())) ?? []).filter { $0.pageCount > 0 }
        let missing = documents.filter { document in
            (0..<document.pageCount).contains { !DocumentStore.hasPage(for: document.fileID, index: $0) }
        }
        // Brief: only each page's id is needed here, never its reading (which the server would decrypt, for every page).
        if !missing.isEmpty || state.pages.isEmpty, let rows = try? await api.list("/v1/documents?brief=true") {
            for row in rows {
                if let clientID = row["client_id"] as? String, let id = row["id"] as? String { state.pages[clientID] = id }
            }
            for document in missing {
                for index in 0..<document.pageCount where !DocumentStore.hasPage(for: document.fileID, index: index) {
                    guard let id = state.pages["\(document.fileID.uuidString)-\(index)"],
                          let data = try? await api.download("/v1/documents/\(id)/file"), UIImage(data: data) != nil else { continue }
                    DocumentStore.save(page: data, index: index, for: document.fileID)
                }
            }
            state.save()
        }
        await collectReadings(in: context)
        DocumentProcessor.resumeUnfinished(in: context)
    }

    // MARK: - Local data

    private func clearLocal(keepSession: Bool = false) {
        pulledAt = nil
        if let context { SyncRecords.deleteAll(in: context) }
        SyncDefaults.clear()
        MetricsData.shared.clear()
        CareTakes.shared.clear()
        SyncState.delete()
        SyncJournal.delete()
        ModelStore.removeRecovered()
        // Running from memory: the records are in the file this launch couldn't read, so it goes too.
        ModelStore.removeUnopened()
        state = SyncState(userID: keepSession ? api.userID : nil)
        journal = SyncJournal()
        held = []
        seenKeys = [:]
        reconciled = false
        providers = nil
        pendingMerge = nil
    }

    private static func digest(_ text: String) -> String { digest(Data(text.utf8)) }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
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
    /// Writes that haven't got through yet → their Idempotency-Key, so a retry after a relaunch reuses it.
    var keys = IdempotencyKeys()
    /// The profile and settings as the server has them, key by key ("profile/me" → key → print).
    var keyPrints: [String: [String: String]] = [:]
    /// Kinds pulled that this version didn't know: pulled again from the start once an update knows them.
    var unknownKinds: Set<String> = []
    /// When the server last answered a push or a pull.
    var lastSync: Date?
    /// A full pull of this account has been applied here: until then nothing here counts as a change.
    var pulledOnce = false

    enum CodingKeys: String, CodingKey {
        case userID, cursor, sent, pages, keys, keyPrints, unknownKinds, lastSync, pulledOnce
    }

    private static var url: URL { URL.applicationSupportDirectory.appending(path: "sync-state.json") }
    /// Writes in order, off the main thread: with years of records, `sent` is large.
    private static let writer = DispatchQueue(label: "in.veyastudio.veyahealth.sync-state", qos: .utility)

    static func load() -> SyncState? {
        writer.sync {}
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SyncState.self, from: data)
    }

    /// When the state was last written: the last sync, for a state saved before `lastSync` existed.
    static var savedAt: Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path()))?[.modificationDate] as? Date
    }

    /// Encoded now, written on a background queue in order. `failed` hears about a write that didn't land.
    func save(failed: @escaping @Sendable (Error) -> Void = { _ in }) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        let url = Self.url
        Self.writer.async {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
            } catch {
                failed(error)
            }
        }
    }

    static func delete() {
        let url = Self.url
        writer.async { try? FileManager.default.removeItem(at: url) }
    }
}

extension SyncState {
    /// Reads a state saved by any version: a field an older one didn't write starts empty, so an update never
    /// loses the record of what the server has (which would send everything again).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(userID: try c.decodeIfPresent(String.self, forKey: .userID))
        cursor = try c.decodeIfPresent(Int.self, forKey: .cursor) ?? 0
        sent = try c.decodeIfPresent([String: String].self, forKey: .sent) ?? [:]
        pages = try c.decodeIfPresent([String: String].self, forKey: .pages) ?? [:]
        keys = (try? c.decodeIfPresent(IdempotencyKeys.self, forKey: .keys)) ?? IdempotencyKeys()
        keyPrints = (try? c.decodeIfPresent([String: [String: String]].self, forKey: .keyPrints)) ?? [:]
        unknownKinds = (try? c.decodeIfPresent(Set<String>.self, forKey: .unknownKinds)) ?? []
        lastSync = try? c.decodeIfPresent(Date.self, forKey: .lastSync)
        // Saved before this flag: a state that has pulled has a cursor.
        pulledOnce = (try? c.decodeIfPresent(Bool.self, forKey: .pulledOnce)) ?? (cursor > 0)
    }
}

extension DocumentKind {
    /// The backend's name for it.
    var serverKind: String { self == .prescription ? "prescription" : "lab_report" }
}
