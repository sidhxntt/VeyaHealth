import Foundation
import SwiftData
import Testing
@testable import VeyaHealth

/// Sessions and sync: the change journal, per-key settings, what the server's replies mean, and the SwiftData
/// behaviour the journal relies on (a save says what it's about to delete, while it can still be read).
@MainActor
struct SessionsSyncTests {
    // MARK: Journal

    @Test func journalKeepsAnEditMadeWhileAPushWasOut() {
        var journal = SyncJournal()
        let first = Date(timeIntervalSince1970: 1_000)
        let second = Date(timeIntervalSince1970: 2_000)
        journal.changed("symptom_note/a", at: first)
        // Edited again while the push of `first` was out: the server's yes to `first` doesn't clear it.
        journal.changed("symptom_note/a", at: second)
        journal.sent("symptom_note/a", changedAt: first)
        #expect(journal.entry("symptom_note/a")?.changedAt == second)
        journal.sent("symptom_note/a", changedAt: second)
        #expect(journal.isEmpty)
    }

    @Test func deletionsAreTombstonesOnlyForWhatTheServerHas() {
        var journal = SyncJournal()
        let now = Date(timeIntervalSince1970: 5_000)
        journal.changed("dose_log/new", at: now)
        // Made and deleted before it ever went up: nothing to tell the server.
        journal.deleted("dose_log/new", at: now, wasSent: false)
        #expect(journal.entry("dose_log/new") == nil)
        journal.deleted("dose_log/old", at: now, wasSent: true)
        #expect(journal.entry("dose_log/old") == SyncJournal.Entry(changedAt: now, deleted: true))
        #expect(journal.count == 1)
    }

    @Test func settingsKeysAreTrackedOneByOne() {
        var journal = SyncJournal()
        let at = Date(timeIntervalSince1970: 7_000)
        journal.keyChanged("setting/me", "notify.sound", at: at)
        journal.keyChanged("setting/me", "diet", at: at)
        #expect(journal.count == 2)
        journal.keySent("setting/me", "diet", changedAt: at)
        #expect(Set(journal.changedKeys("setting/me").keys) == ["notify.sound"])
        journal.dropRecords()
        #expect(journal.count == 1)
    }

    @Test func journalSurvivesEncoding() throws {
        var journal = SyncJournal()
        journal.changed("medication/m", at: Date(timeIntervalSince1970: 1))
        journal.keyChanged("profile/me", "profile.name", at: Date(timeIntervalSince1970: 2))
        let back = try JSONDecoder().decode(SyncJournal.self, from: JSONEncoder().encode(journal))
        #expect(back == journal)
    }

    // MARK: Profile and settings

    @Test func changedKeysFindSetChangedAndRemoved() {
        let before = SyncDefaults.prints(["a": 1, "b": "x", "gone": true])
        let now = SyncDefaults.prints(["a": 1, "b": "y", "new": [1, 2]])
        #expect(SyncDefaults.changedKeys(now, from: before) == ["b", "gone", "new"])
        #expect(SyncDefaults.changedKeys(now, from: now).isEmpty)
    }

    @Test func anotherAccountAsksBeforeRemovingUnsentChanges() {
        typealias Kept = SyncEngine.KeptCopy
        // Signed out by the server with 12 changes kept, then in with Google instead of Apple: a new account.
        #expect(Kept.check(kept: "apple-account", signingIn: "google-account", unsent: 12) == .wouldRemove(unsent: 12))
        // The same account again keeps them; so does the account the kept one was merged into.
        #expect(Kept.check(kept: "apple-account", signingIn: "apple-account", unsent: 12) == .proceed)
        #expect(Kept.check(kept: "apple-account", signingIn: "survivor", merged: ["apple-account"], unsent: 12) == .proceed)
        // Nothing unsent, or no copy kept here: nothing to lose, so nothing to ask.
        #expect(Kept.check(kept: "apple-account", signingIn: "google-account", unsent: 0) == .proceed)
        #expect(Kept.check(kept: nil, signingIn: "google-account", unsent: 12) == .proceed)
        #expect(Kept.check(kept: "apple-account", signingIn: nil, unsent: 12) == .proceed)
    }

    @Test func aFreshInstallSendsNothingBeforeItHasTheAccount() {
        // Regression: a new phone's empty profile and settings must never go up as removals.
        let fresh = SyncEngine.keysToSend(changed: ["profile.name", "onboarding.done"], here: [], server: nil, pulledOnce: false)
        #expect(fresh.send.isEmpty && fresh.drop.isEmpty)
    }

    @Test func onlyRemovalsOfWhatTheServerHasGoUp() {
        let server = SyncDefaults.prints(["onboarding.done": true, "profile.name": "Sid"])
        let decided = SyncEngine.keysToSend(changed: ["onboarding.done", "never.there", "profile.name"], here: ["profile.name"],
                                            server: server, pulledOnce: true)
        // A key removed here that the server has goes up as a removal; one it never had is just forgotten.
        #expect(decided.send == ["onboarding.done", "profile.name"])
        #expect(decided.drop == ["never.there"])
        #expect(SyncEngine.keysToSend(changed: ["gone"], here: [], server: nil, pulledOnce: true).drop == ["gone"])
    }

    @Test func aStateFromBeforeTheFlagCountsAsPulledOnlyWithACursor() throws {
        let pulled = try JSONDecoder().decode(SyncState.self, from: Data(#"{"userID":"u","cursor":5}"#.utf8))
        let never = try JSONDecoder().decode(SyncState.self, from: Data(#"{"userID":"u","cursor":0}"#.utf8))
        #expect(pulled.pulledOnce && !never.pulledOnce)
        #expect(!SyncState(userID: "u").pulledOnce)
    }

    // MARK: Server replies

    @Test func skippedRecordsAreHeldOrKept() {
        #expect(SyncSkip.action(for: "unknown_kind") == .holdUntilLaunch)
        #expect(SyncSkip.action(for: "too_large") == .holdUntilLaunch)
        #expect(SyncSkip.action(for: "invalid") == .holdUntilLaunch)
        #expect(SyncSkip.action(for: "mass_delete") == .keep)
    }

    @Test func kindsLearnedAfterAnUpdate() {
        #expect(SyncEngine.learnedKinds(["dose_log", "metric_day", "from_the_future"]) == ["dose_log", "metric_day"])
        #expect(SyncEngine.learnedKinds(["from_the_future"]).isEmpty)
    }

    @Test func keysSplitBackIntoKindAndID() {
        let key = SyncEngine.key(.doseLog, "A/B")
        #expect(key == "dose_log/A/B")
        #expect(SyncEngine.split(key)?.0 == .doseLog)
        #expect(SyncEngine.split(key)?.1 == "A/B")
        #expect(SyncEngine.split("nope/x") == nil)
    }

    @Test func retryAfterReadsSecondsAndDates() {
        #expect(APIClient.retryAfter("12") == 12)
        #expect(APIClient.retryAfter(" ") == nil)
        #expect(APIClient.retryAfter(nil) == nil)
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        #expect(APIClient.retryAfter("Tue, 14 Nov 2023 22:13:50 GMT", now: now) == 30)
    }

    @Test func outOfSpaceIsRecognisedHoweverItsSaid() {
        #expect(SyncEngine.isOutOfSpace(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)))
        #expect(SyncEngine.isOutOfSpace(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))))
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: 134_030, userInfo: [NSUnderlyingErrorKey: NSError(domain: "NSSQLiteErrorDomain", code: 13)])
        #expect(SyncEngine.isOutOfSpace(wrapped))
        #expect(!SyncEngine.isOutOfSpace(NSError(domain: NSCocoaErrorDomain, code: 1)))
    }

    @Test func offlineWordingIsForPeople() {
        let offline = SyncEngine.describe(URLError(.notConnectedToInternet))
        #expect(offline.contains("offline"))
        #expect(!offline.contains("make up"))
        #expect(SyncEngine.isUnreachable(APIError(status: 503, message: "")))
        #expect(!SyncEngine.isUnreachable(APIError(status: 401, message: "")))
    }

    @Test func oldSyncStateStillReads() throws {
        let old = Data(#"{"userID":"u1","cursor":42,"sent":{"symptom_note/a":"f"}}"#.utf8)
        let state = try JSONDecoder().decode(SyncState.self, from: old)
        #expect(state.userID == "u1" && state.cursor == 42 && state.sent["symptom_note/a"] == "f")
        #expect(state.keyPrints.isEmpty && state.unknownKinds.isEmpty && state.lastSync == nil)
    }

    // MARK: SwiftData

    private func container() throws -> ModelContainer {
        try ModelContainer(for: Schema(ModelStore.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    @Test func aSaveSaysWhatItDeletesWhileItCanStillBeRead() throws {
        let context = ModelContext(try container())
        let note = SymptomNote(text: "Headache", styleID: 0, font: .handwritten, category: .general)
        context.insert(note)
        try context.save()
        let id = note.syncID

        nonisolated(unsafe) var deleted: [String] = []
        let observer = NotificationCenter.default.addObserver(forName: ModelContext.willSave, object: context, queue: nil) { note in
            nonisolated(unsafe) let saving = note.object as? ModelContext
            MainActor.assumeIsolated {
                deleted = saving?.deletedModelsArray.compactMap { SyncRecords.item(for: $0)?.id } ?? []
            }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        context.delete(note)
        try context.save()
        #expect(deleted == [id])
    }

    @Test func deletingAMedicineNamesTheLogsItTakesAlong() throws {
        let context = ModelContext(try container())
        let medication = Medication(draft: MedicationDraft())
        context.insert(medication)
        let dose = DoseLog(day: Day.today, minute: 480, takenAt: .now, skipped: false)
        context.insert(dose)
        dose.medication = medication
        try context.save()
        #expect(SyncRecords.cascade(of: medication) == ["dose_log/\(dose.syncID)"])
        #expect(SyncRecords.item(for: dose)?.kind == .doseLog)
        #expect(SyncRecords.item(.medication, medication.syncID, in: context)?.id == medication.syncID)
        #expect(SyncRecords.item(.medication, "missing", in: context) == nil)
    }

    @Test func settingsChangedWhileNothingWatchedStillGoUp() {
        // Changed while sync was paused (or before the app could journal it): measured against the server's copy.
        let server = ["units": "a", "name": "b"]
        let here = ["units": "c", "name": "b"]
        let seen = SyncEngine.watchFrom(server: server, here: here)
        #expect(SyncDefaults.changedKeys(here, from: seen) == ["units"])
        // Nothing known from the server yet: start from what's here, as before.
        #expect(SyncEngine.watchFrom(server: nil, here: here) == here)
        #expect(SyncEngine.watchFrom(server: [:], here: here) == here)
    }
}
