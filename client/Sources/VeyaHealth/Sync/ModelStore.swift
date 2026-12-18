import CoreData
import Foundation
import Observation
import SwiftData
import UIKit

/// Opens the SwiftData store, and never lets a store that can't be opened stop the app from launching.
///
/// Model changes so far are ones SwiftData migrates by itself (a new model, a new property with a default). If an
/// update ever brings one it can't (a renamed or retyped property), opening fails: the store is then moved aside to
/// Application Support/Recovered/<date>/ (kept, not deleted) and a fresh one is made. Everything the account has on
/// the server comes back with the next pull (`wasReset` makes SyncEngine pull from the start; a record missing here
/// is never deleted on the server for that). Only changes that hadn't gone up yet stay behind in the moved-aside
/// store. If even a fresh store can't be made (the iPhone is out of space), the app runs from memory for this launch.
///
/// Only damage moves it aside (`StoreFailure.classify`): a corrupt database, or one this version can't migrate. A
/// store that can't be read *just now* (before the iPhone's first unlock, out of space, locked or busy) is left
/// where it is, with its unsent changes, and this launch runs from memory (`opening == .temporary`): SyncEngine
/// doesn't sync it, so nothing in memory is taken for this iPhone's copy. The file is tried again whenever it may
/// have become readable (the iPhone unlocked, the app back in front: `reopen`); once it opens, the app moves onto it
/// and what was typed into memory meanwhile is dropped, as the toast said.
///
/// The plan for a change SwiftData can't migrate: freeze today's models as `SchemaV1: VersionedSchema` (a copy of
/// each @Model as it shipped), add `SchemaV2` with the change, and a `SchemaMigrationPlan` with a custom
/// `MigrationStage` between them, passed here as `migrationPlan`. It has to be done when that change is made (not
/// before): a plan that lists a version the installed store doesn't match won't open it.
@MainActor
enum ModelStore {
    /// How the store opened at this launch.
    enum Opening: Equatable, Sendable {
        /// From its file, as usual.
        case normal
        /// It was damaged: moved aside to `Recovered/` and started again (from a fresh file, or from memory when even
        /// that couldn't be made).
        case reset
        /// It couldn't be read just now: the file is left as it is and this launch runs from memory.
        case temporary

        /// After trying the file again (`reopen`): a launch running from memory runs from the file once it opens, and
        /// stays in memory while it still can't. Nothing else is tried again. Pure, for the tests.
        func afterRetry(opened: Bool) -> Opening {
            self == .temporary && opened ? .normal : self
        }
    }

    private(set) static var opening = Opening.normal
    /// The store couldn't be opened at this launch and was started again.
    static var wasReset: Bool { opening == .reset }
    /// This launch runs from memory, and the store's file (with its unsent changes) is untouched.
    static var isTemporary: Bool { opening == .temporary }
    private static var opened: ModelContainer?
    /// The file a temporary launch left alone.
    private static var unopenedURL: URL?
    /// What a temporary launch needs to try the file again.
    private static var unopenedSchema: Schema?
    private static var unopenedConfiguration: ModelConfiguration?
    /// The store in memory a temporary launch ran from, kept after the app moved onto the file: a view or task
    /// that still has one of its records can read it safely, and its saves are told apart (`isRetired`).
    private static var retired: [ModelContainer] = []
    private static var observers: [NSObjectProtocol] = []

    /// What the app's scene follows (VeyaHealthApp): the views are made again on the new container each time the app
    /// moves onto one (`reopen`), so none keeps a record from the old.
    @MainActor @Observable
    final class Live {
        fileprivate(set) var reopenings = 0
    }

    static let live = Live()

    /// The app's container for these models, made once (and again by `reopen`, after a launch that ran from memory).
    static func container(for types: [any PersistentModel.Type]) -> ModelContainer {
        if let opened { return opened }
        let schema = Schema(types)
        let configuration = ModelConfiguration(schema: schema)
        let container: ModelContainer
        do {
            container = try ModelContainer(for: schema, configurations: configuration)
        } catch {
            // Once more before giving up on it: a store that didn't open isn't always a store that can't.
            if let again = try? ModelContainer(for: schema, configurations: configuration) {
                opened = again
                return again
            }
            let failure = StoreFailure.classify(error, protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable,
                                                file: StoreFailure.check(configuration.url), lowOnSpace: lowOnSpace())
            let code = (error as NSError).code
            let domain = (error as NSError).domain
            let memory = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            switch failure {
            case .unavailable:
                Log.sync.fault("The store can't be read just now (\(domain, privacy: .public) \(code, privacy: .public)): running from memory, file left as it is")
                Diagnostics.report(area: "store", phase: "open-later", status: code, requestID: nil)
                opening = .temporary
                unopenedURL = configuration.url
                unopenedSchema = schema
                unopenedConfiguration = configuration
                container = try! ModelContainer(for: schema, configurations: memory)
                watchForReadable()
            case .damaged:
                Log.sync.fault("The store couldn't be opened (\(domain, privacy: .public) \(code, privacy: .public)): starting it again")
                Diagnostics.report(area: "store", phase: "open", status: code, requestID: nil)
                moveAside(configuration.url)
                opening = .reset
                if let fresh = try? ModelContainer(for: schema, configurations: configuration) {
                    container = fresh
                } else {
                    // Out of space or worse: this launch runs from memory, and the server fills it.
                    container = try! ModelContainer(for: schema, configurations: memory)
                }
            }
        }
        opened = container
        return container
    }

    /// Whether to try the file again now: only a launch running from memory, and only once protected data can be
    /// read (before that it can't open). Pure, for the tests.
    static func shouldRetry(_ opening: Opening, protectedDataAvailable: Bool) -> Bool {
        opening == .temporary && protectedDataAvailable
    }

    /// A launch running from memory: tries the file again each time it may have become readable. The commonest cause
    /// (a launch before the first unlock: a background refresh, a reminder's action) clears with the unlock.
    private static func watchForReadable() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [UIApplication.protectedDataDidBecomeAvailableNotification, UIApplication.willEnterForegroundNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { _ = reopen() }
            })
        }
    }

    /// Tries the file a launch running from memory left alone. When it opens, all at once on the main actor (no
    /// sync can run in between): the app moves onto it (`live`, which makes the scene's views again on it), sync
    /// lets go of the store in memory and opens the account again on the file, as at any launch
    /// (`SyncEngine.storeReopened`), and the medicine reminders are worked out again. Nothing in memory is kept or
    /// sent: while it ran, nothing was journaled. Returns whether the app moved onto the file.
    @discardableResult
    static func reopen() -> Bool {
        guard shouldRetry(opening, protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable),
              let schema = unopenedSchema, let configuration = unopenedConfiguration else { return false }
        let file: ModelContainer
        do {
            file = try ModelContainer(for: schema, configurations: configuration)
        } catch {
            let code = (error as NSError).code
            let domain = (error as NSError).domain
            Log.sync.notice("The store still can't be read (\(domain, privacy: .public) \(code, privacy: .public)): still running from memory")
            opening = opening.afterRetry(opened: false)
            return false
        }
        if let memory = opened { retired.append(memory) }
        opened = file
        opening = opening.afterRetry(opened: true)
        unopenedURL = nil
        unopenedSchema = nil
        unopenedConfiguration = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        Log.sync.info("The store can be read now: moving off memory")
        SyncEngine.shared.storeReopened()
        CareTakes.shared.attach(file)
        live.reopenings += 1
        // Skipped while running from memory; with the app in the background there's no window to do it.
        if SyncEngine.shared.isSignedIn {
            Task { await MedicationReminders.refreshAll(in: ModelStore.shared.mainContext) }
        }
        return true
    }

    /// A context from the store in memory the app has moved off (`reopen`): its saves aren't this iPhone's copy, so
    /// sync doesn't journal them and reminders aren't worked out from them.
    static func isRetired(_ context: ModelContext) -> Bool {
        retired.contains { $0.mainContext === context || $0 === context.container }
    }

    /// Deletes every store moved aside earlier (`Recovered/`): after signing out or deleting the account, no copy of
    /// its records stays on this iPhone.
    static func removeRecovered() {
        try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(path: "Recovered"))
    }

    /// Signing out or deleting the account in a launch that ran from memory: the store this launch couldn't read
    /// goes too (its records belong to the account leaving), so no copy stays on this iPhone.
    static func removeUnopened() {
        guard isTemporary, let url = unopenedURL else { return }
        for suffix in ["", "-shm", "-wal"] {
            try? FileManager.default.removeItem(at: URL(filePath: url.path() + suffix))
        }
    }

    /// Moves the store's files (the database and its -shm and -wal) to Recovered/<date>/.
    private static func moveAside(_ url: URL) {
        let folder = URL.applicationSupportDirectory.appending(path: "Recovered/\(Int(Date.now.timeIntervalSince1970))")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for suffix in ["", "-shm", "-wal"] {
            let file = URL(filePath: url.path() + suffix)
            guard FileManager.default.fileExists(atPath: file.path()) else { continue }
            try? FileManager.default.moveItem(at: file, to: folder.appending(path: file.lastPathComponent))
        }
    }

    /// Too little room left for SQLite to open (or migrate) the store.
    private static func lowOnSpace() -> Bool {
        guard let values = try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let free = values.volumeAvailableCapacityForImportantUsage else { return false }
        return free < 50_000_000
    }
}

/// Why the store didn't open, and so what's done about it (`ModelStore.container`).
enum StoreFailure: Equatable, Sendable {
    /// Corrupt, or a version this one can't migrate: moved aside and started again.
    case damaged
    /// Can't be read just now (before the first unlock, out of space, locked or busy): left as it is, and this launch
    /// runs from memory.
    case unavailable

    /// What reading the store's first bytes found.
    enum FileCheck: Equatable, Sendable {
        /// Readable, and a SQLite database (or not there, or empty).
        case fine
        /// It couldn't be read (file protection, permissions, a lock).
        case unreadable
        /// It reads, but it isn't a SQLite database.
        case notADatabase
    }

    /// Damage or not, from the error (with every error under it) and what the iPhone says now. Can't-read-now wins:
    /// protected data not available, a file that can't be read, or an error that means "not now" (out of space, no
    /// permission, locked, busy, an I/O error). Then corruption is damage (SQLite's corrupt or not-a-database, a file
    /// that isn't SQLite). An iPhone nearly out of space isn't. Anything else (a migration that failed, a model this
    /// version can't read, or an error SwiftData doesn't explain) is damage, as before. Pure, for the tests.
    static func classify(_ error: Error, protectedDataAvailable: Bool = true, file: FileCheck = .fine,
                         lowOnSpace: Bool = false) -> StoreFailure {
        guard protectedDataAvailable, file != .unreadable else { return .unavailable }
        let codes = Self.codes(in: error as NSError)
        if codes.contains(where: isNotNow) { return .unavailable }
        if file == .notADatabase || codes.contains(where: isCorrupt) { return .damaged }
        if lowOnSpace { return .unavailable }
        return .damaged
    }

    /// Reads the store's first 16 bytes: SQLite's header, unless the file is damaged or can't be read now.
    static func check(_ url: URL) -> FileCheck {
        guard FileManager.default.fileExists(atPath: url.path()) else { return .fine }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .unreadable }
        defer { try? handle.close() }
        // nil at the end of the file: an empty one.
        let head: Data
        do { head = try handle.read(upToCount: 16) ?? Data() } catch { return .unreadable }
        return head.isEmpty || head == Data("SQLite format 3\0".utf8) ? .fine : .notADatabase
    }

    private static let sqlite = "NSSQLiteErrorDomain"

    /// The error and everything under it (`NSUnderlyingError`, Core Data's `NSDetailedErrors`, and the SQLite code
    /// Core Data puts in `userInfo`), as (domain, code).
    private static func codes(in error: NSError, depth: Int = 0) -> [(String, Int)] {
        guard depth < 8 else { return [] }
        var found = [(error.domain, error.code)]
        if let code = error.userInfo[sqlite] as? Int { found.append((sqlite, code)) }
        if let exception = error.userInfo["NSUnderlyingException"] as? NSException,
           let code = exception.userInfo?[sqlite] as? Int {
            found.append((sqlite, code))
        }
        if let under = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            found += codes(in: under, depth: depth + 1)
        }
        for detail in error.userInfo[NSDetailedErrorsKey] as? [NSError] ?? [] {
            found += codes(in: detail, depth: depth + 1)
        }
        return found
    }

    /// An error that says the store can't be read or written now, not that it's damaged.
    private static func isNotNow(_ entry: (String, Int)) -> Bool {
        let (domain, code) = entry
        switch domain {
        case NSCocoaErrorDomain:
            return [NSFileLockingError, NSFileReadNoPermissionError, NSFileWriteNoPermissionError, NSFileWriteOutOfSpaceError,
                    NSFileWriteVolumeReadOnlyError, 134090 /* NSPersistentStoreTimeoutError */].contains(code)
        case NSPOSIXErrorDomain:
            return [EPERM, EACCES, ENOSPC, EDQUOT, EROFS, EBUSY, EAGAIN, EDEADLK, ENOLCK, EINTR, EIO, ENOMEM].map(Int.init).contains(code)
        case sqlite:
            // SQLite's primary code (the low byte of an extended one): busy, locked, out of memory, read-only,
            // interrupted, I/O error, full, can't open, locking protocol, not authorised.
            return [5, 6, 7, 8, 9, 10, 13, 14, 15, 23].contains(code & 0xFF)
        default:
            return false
        }
    }

    /// An error that says the database itself is damaged.
    private static func isCorrupt(_ entry: (String, Int)) -> Bool {
        let (domain, code) = entry
        switch domain {
        case NSCocoaErrorDomain: return code == NSFileReadCorruptFileError
        // SQLITE_CORRUPT, SQLITE_NOTADB.
        case sqlite: return [11, 26].contains(code & 0xFF)
        default: return false
        }
    }
}
