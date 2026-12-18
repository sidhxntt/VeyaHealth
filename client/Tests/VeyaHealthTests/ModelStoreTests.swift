import CoreData
import Foundation
import Testing
@testable import VeyaHealth

/// A store that won't open: damage is moved aside and started again; a store that can't be read just now is left
/// where it is and the launch runs from memory, with sync paused so its unsent changes survive.
@MainActor
struct ModelStoreTests {
    private func error(_ domain: String, _ code: Int, under: NSError? = nil, info: [String: Any] = [:]) -> NSError {
        var userInfo = info
        if let under { userInfo[NSUnderlyingErrorKey] = under }
        return NSError(domain: domain, code: code, userInfo: userInfo)
    }

    // MARK: Damage: moved aside

    @Test func corruptionAndFailedMigrationsAreDamage() {
        #expect(StoreFailure.classify(error("NSSQLiteErrorDomain", 11)) == .damaged)
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSMigrationError)) == .damaged)
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSPersistentStoreIncompatibleVersionHashError)) == .damaged)
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSFileReadCorruptFileError)) == .damaged)
        // Core Data's way of saying it: a generic open error with SQLite's "not a database" under it, or in userInfo.
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSPersistentStoreOpenError, under: error("NSSQLiteErrorDomain", 26))) == .damaged)
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSPersistentStoreOpenError, info: ["NSSQLiteErrorDomain": 11])) == .damaged)
        // A file that reads but isn't SQLite.
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSPersistentStoreOpenError), file: .notADatabase) == .damaged)
        // Corruption is damage even on a nearly full iPhone.
        #expect(StoreFailure.classify(error("NSSQLiteErrorDomain", 11), lowOnSpace: true) == .damaged)
    }

    @Test func anUnexplainedErrorIsDamageAsBefore() {
        // SwiftData often says no more than this: with the iPhone unlocked, room to spare and the file readable,
        // it's a model this version can't open.
        #expect(StoreFailure.classify(error("SwiftData.SwiftDataError", 1)) == .damaged)
    }

    // MARK: Not damage: run from memory, file left alone

    @Test func beforeTheFirstUnlockIsNotDamage() {
        // Whatever the error says, nothing can be judged while protected data can't be read.
        #expect(StoreFailure.classify(error("NSSQLiteErrorDomain", 11), protectedDataAvailable: false) == .unavailable)
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSMigrationError), protectedDataAvailable: false) == .unavailable)
        #expect(StoreFailure.classify(error("SwiftData.SwiftDataError", 1), file: .unreadable) == .unavailable)
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSPersistentStoreOpenError, under: error(NSCocoaErrorDomain, NSFileReadNoPermissionError))) == .unavailable)
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSPersistentStoreOpenError, under: error(NSPOSIXErrorDomain, Int(EPERM)))) == .unavailable)
        // SQLITE_AUTH, SQLITE_CANTOPEN, and SQLITE_IOERR_READ (an extended code: 10 | 1 << 8).
        #expect(StoreFailure.classify(error("NSSQLiteErrorDomain", 23)) == .unavailable)
        #expect(StoreFailure.classify(error("NSSQLiteErrorDomain", 14)) == .unavailable)
        #expect(StoreFailure.classify(error("NSSQLiteErrorDomain", 266)) == .unavailable)
    }

    @Test func outOfSpaceIsNotDamage() {
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSFileWriteOutOfSpaceError)) == .unavailable)
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSMigrationError, under: error(NSPOSIXErrorDomain, Int(ENOSPC)))) == .unavailable)
        #expect(StoreFailure.classify(error("NSSQLiteErrorDomain", 13)) == .unavailable)
        // A migration that failed on a nearly full iPhone: tried again once there's room.
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSMigrationError), lowOnSpace: true) == .unavailable)
    }

    @Test func aLockedOrBusyFileIsNotDamage() {
        #expect(StoreFailure.classify(error("NSSQLiteErrorDomain", 5)) == .unavailable)
        #expect(StoreFailure.classify(error("NSSQLiteErrorDomain", 6)) == .unavailable)
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSFileLockingError)) == .unavailable)
        #expect(StoreFailure.classify(error(NSCocoaErrorDomain, NSPersistentStoreOpenError, under: error(NSPOSIXErrorDomain, Int(EBUSY)))) == .unavailable)
        // Core Data's list of errors, one of them a busy database.
        let detailed = error(NSCocoaErrorDomain, NSPersistentStoreOpenError, info: [NSDetailedErrorsKey: [error("NSSQLiteErrorDomain", 5)]])
        #expect(StoreFailure.classify(detailed) == .unavailable)
    }

    @Test func theFileCheckReadsSQLitesHeader() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "store-check-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let good = folder.appending(path: "good.store")
        try (Data("SQLite format 3\0".utf8) + Data(repeating: 0, count: 84)).write(to: good)
        let bad = folder.appending(path: "bad.store")
        try Data(repeating: 0x41, count: 100).write(to: bad)
        let empty = folder.appending(path: "empty.store")
        try Data().write(to: empty)
        #expect(StoreFailure.check(good) == .fine)
        #expect(StoreFailure.check(bad) == .notADatabase)
        #expect(StoreFailure.check(empty) == .fine)
        #expect(StoreFailure.check(folder.appending(path: "missing.store")) == .fine)
    }

    // MARK: Sync, by how the store opened

    @Test func eachOpeningHasItsLaunchMode() {
        #expect(SyncEngine.LaunchMode(.normal) == .normal)
        #expect(SyncEngine.LaunchMode(.reset) == .refill)
        #expect(SyncEngine.LaunchMode(.temporary) == .paused)
        #expect(SyncEngine.LaunchMode(.normal).syncs && SyncEngine.LaunchMode(.reset).syncs)
        #expect(!SyncEngine.LaunchMode(.temporary).syncs)
    }

    @Test func runningFromMemoryKeepsTheJournal() {
        let at = Date(timeIntervalSince1970: 1_000)
        var journal = SyncJournal()
        journal.changed("symptom_note/a", at: at)
        journal.deleted("dose_log/b", at: at, wasSent: true)
        journal.keyChanged("profile/me", "profile.name", at: at)
        var state = SyncState(userID: "u1")
        state.cursor = 42

        var pausedState = state
        var pausedJournal = journal
        #expect(!SyncEngine.prepare(&pausedState, &pausedJournal, for: .paused))
        #expect(pausedJournal == journal)
        #expect(pausedState.cursor == 42)

        // A damaged store that was started again: its records' changes went with it, the keys stay.
        var refillState = state
        var refillJournal = journal
        #expect(SyncEngine.prepare(&refillState, &refillJournal, for: .refill))
        #expect(refillJournal.entry("symptom_note/a") == nil && refillJournal.entry("dose_log/b") == nil)
        #expect(refillJournal.count == 1)
        #expect(refillState.cursor == 0)
    }

    @Test func runningFromMemorySeesNothingMissing() {
        // The server has three records; the store in memory is empty.
        let sent = ["symptom_note/a": "p1", "medication/m": "p2", "profile/me": "p3"]
        let empty: [String: String] = [:]
        #expect(SyncEngine.missingHere(sent: sent, here: empty, journal: SyncJournal(), mode: .paused).isEmpty)
        // From the file, the same would be pulled again (never deleted); the profile is never "missing".
        let missing = SyncEngine.missingHere(sent: sent, here: empty, journal: SyncJournal(), mode: .normal)
        #expect(Set(missing) == ["symptom_note/a", "medication/m"])
        var journal = SyncJournal()
        journal.changed("medication/m", at: .now)
        #expect(SyncEngine.missingHere(sent: sent, here: ["symptom_note/a": "p1"], journal: journal, mode: .normal).isEmpty)
    }

    // MARK: Trying the file again (`ModelStore.reopen`)

    @Test func runningFromMemoryMovesToTheFileOnceItOpens() {
        #expect(ModelStore.Opening.temporary.afterRetry(opened: true) == .normal)
        // Still can't be read: still from memory, until the next try.
        #expect(ModelStore.Opening.temporary.afterRetry(opened: false) == .temporary)
        // Only a launch from memory is tried again.
        for opened in [true, false] {
            #expect(ModelStore.Opening.normal.afterRetry(opened: opened) == .normal)
            #expect(ModelStore.Opening.reset.afterRetry(opened: opened) == .reset)
        }
    }

    @Test func onlyMemoryIsTriedAgainOnceProtectedDataCanBeRead() {
        #expect(ModelStore.shouldRetry(.temporary, protectedDataAvailable: true))
        // Before the first unlock the file can't open: not tried.
        #expect(!ModelStore.shouldRetry(.temporary, protectedDataAvailable: false))
        #expect(!ModelStore.shouldRetry(.normal, protectedDataAvailable: true))
        #expect(!ModelStore.shouldRetry(.reset, protectedDataAvailable: true))
    }

    @Test func syncStartsOnceTheFileOpensAndStaysPausedOtherwise() {
        let sent = ["symptom_note/a": "p1", "medication/m": "p2"]
        let empty: [String: String] = [:]

        let opened = SyncEngine.LaunchMode(ModelStore.Opening.temporary.afterRetry(opened: true))
        #expect(opened == .normal)
        #expect(opened.syncs)
        // From the file, the launch scan runs as at any launch (pulling back what's missing, deleting nothing).
        #expect(Set(SyncEngine.missingHere(sent: sent, here: empty, journal: SyncJournal(), mode: opened)) == ["symptom_note/a", "medication/m"])

        let still = SyncEngine.LaunchMode(ModelStore.Opening.temporary.afterRetry(opened: false))
        #expect(still == .paused)
        #expect(!still.syncs)
        // Still in memory: nothing scanned, and the journal and cursor stay exactly as they are.
        #expect(SyncEngine.missingHere(sent: sent, here: empty, journal: SyncJournal(), mode: still).isEmpty)
        var journal = SyncJournal()
        journal.changed("symptom_note/a", at: Date(timeIntervalSince1970: 1_000))
        var state = SyncState(userID: "u1")
        state.cursor = 7
        let before = journal
        #expect(!SyncEngine.prepare(&state, &journal, for: still))
        #expect(!SyncEngine.prepare(&state, &journal, for: opened))
        #expect(journal == before && state.cursor == 7)
    }
}
