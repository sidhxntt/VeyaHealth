import Foundation
import SwiftData

/// Changes made on this iPhone that the server hasn't taken yet, each with the time it was made, kept in
/// Application Support so they survive a relaunch (see SyncEngine).
///
/// - A record is stamped when it's saved (`ModelContext.willSave`), not when it's pushed, so an old offline edit
///   loses to a newer one from another device.
/// - A deletion is a tombstone written when the record is deleted. Nothing is ever deleted on the server because a
///   record is missing here: a database that reads back empty can't wipe the account.
/// - The profile and settings are tracked key by key (`keys`), so two phones changing different fields both keep
///   theirs.
struct SyncJournal: Codable, Equatable {
    struct Entry: Codable, Equatable {
        /// When the change was made on this iPhone.
        var changedAt: Date
        var deleted = false
    }

    /// "kind/id" → the newest change not sent yet.
    private(set) var entries: [String: Entry] = [:]
    /// "profile/me" or "setting/me" → key → when it changed (a removed key too).
    private(set) var keys: [String: [String: Date]] = [:]

    var isEmpty: Bool { entries.isEmpty && keys.values.allSatisfy(\.isEmpty) }
    /// Changes not sent yet: records, plus one per changed profile or settings key.
    var count: Int { entries.count + keys.values.reduce(0) { $0 + $1.count } }

    func entry(_ key: String) -> Entry? { entries[key] }
    func changedKeys(_ record: String) -> [String: Date] { keys[record] ?? [:] }

    mutating func changed(_ key: String, at date: Date) {
        entries[key] = Entry(changedAt: date)
    }

    /// A record deleted here. `wasSent`: the server has it, so it needs a tombstone; one that never left this
    /// iPhone just goes.
    mutating func deleted(_ key: String, at date: Date, wasSent: Bool) {
        entries[key] = wasSent ? Entry(changedAt: date, deleted: true) : nil
    }

    /// Only when nothing changed since `changedAt` (an edit made while a push was out goes with the next one).
    mutating func sent(_ key: String, changedAt: Date) {
        if entries[key]?.changedAt == changedAt { entries[key] = nil }
    }

    /// Forgets a change: the record went back to what the server has, or it can't be sent.
    mutating func drop(_ key: String) { entries[key] = nil }

    mutating func keyChanged(_ record: String, _ key: String, at date: Date) {
        keys[record, default: [:]][key] = date
    }

    mutating func keySent(_ record: String, _ key: String, changedAt: Date) {
        if keys[record]?[key] == changedAt { keys[record]?[key] = nil }
    }

    mutating func dropKey(_ record: String, _ key: String) { keys[record]?[key] = nil }

    /// Keeps only the profile and settings: what's left after the local database had to be started again.
    mutating func dropRecords() { entries = [:] }

    // MARK: Storage

    private static var url: URL { URL.applicationSupportDirectory.appending(path: "sync-journal.json") }

    static func load() -> SyncJournal {
        guard let data = try? Data(contentsOf: url) else { return SyncJournal() }
        return (try? JSONDecoder().decode(SyncJournal.self, from: data)) ?? SyncJournal()
    }

    /// Throws when it can't be written (the iPhone is out of space).
    func save() throws {
        try FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: Self.url, options: .atomic)
    }

    static func delete() { try? FileManager.default.removeItem(at: url) }
}

/// Reads every record and works out its fingerprint off the main thread, for the once-a-launch check that finds
/// changes the journal never saw (made before this version, or by a path that doesn't save through the main
/// context). It reads only what's saved.
@ModelActor
actor SyncScanner {
    func fingerprints() -> [String: String] {
        SyncRecords.all(in: modelContext).mapValues { SyncRecords.fingerprint($0.payload) }
    }
}

/// What a push turned down for good (`skipped` in the server's reply), as the engine acts on it. Pure, for the tests.
enum SyncSkip: Equatable {
    /// The server doesn't know this kind yet, or the record is too large or malformed: held until the next launch
    /// (a server update may take it then).
    case holdUntilLaunch
    /// Too many deletions at once (an older app's guard on the server): kept, and sent again later.
    case keep

    static func action(for reason: String) -> SyncSkip {
        reason == "mass_delete" ? .keep : .holdUntilLaunch
    }
}
