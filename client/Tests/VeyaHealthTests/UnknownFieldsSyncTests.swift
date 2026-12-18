import Foundation
import SwiftData
import Testing
@testable import VeyaHealth

/// A newer app's fields in a record this version edits (SyncUnknown): kept from the pull, sent back under this
/// version's own fields, replaced by each pull, and taken in once an update teaches this version the field.
@MainActor
struct UnknownFieldsSyncTests {
    private func context() throws -> ModelContext {
        ModelContext(try ModelContainer(for: Schema(ModelStore.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true)))
    }

    /// What a newer app might have written: this version's fields plus two it doesn't know.
    private let newer: JSON = ["kg": 70.0, "sourceRaw": "manual", "externalID": "", "hydration": 0.6, "scaleV2": ["model": "S3"]]

    private func pushed(_ id: String, in context: ModelContext) -> JSON {
        SyncRecords.item(.weightEntry, id, in: context)?.payload ?? [:]
    }

    @Test func anUnknownFieldGoesBackWithALocalEdit() throws {
        let context = try context()
        SyncRecords.apply(kind: .weightEntry, id: "w1", payload: newer, in: context)
        try context.save()
        let entry = try #require(try context.fetch(FetchDescriptor<WeightEntry>()).first)
        entry.kg = 71.5
        try context.save()
        let out = pushed("w1", in: context)
        #expect(out["hydration"] as? Double == 0.6)
        #expect((out["scaleV2"] as? JSON)?["model"] as? String == "S3")
        // The known field edited here wins over the pulled value.
        #expect(out["kg"] as? Double == 71.5)
        #expect(out["sourceRaw"] as? String == "manual")
    }

    @Test func ownFieldsWinOverKeptOnes() {
        let kept = SyncUnknown.text(["kg": 70.0, "hydration": 0.6], own: ["day": "x"])
        let merged = SyncUnknown.merge(["kg": 72.0], kept)
        #expect(merged["kg"] as? Double == 72.0)
        #expect(merged["hydration"] as? Double == 0.6)
        // A key this version writes itself is never kept.
        #expect(SyncUnknown.fields(SyncUnknown.text(newer, own: SyncRecords.payload(WeightEntry(day: .now, kg: 0)))).keys.sorted() == ["hydration", "scaleV2"])
        #expect(SyncUnknown.text(["kg": 1.0], own: ["kg": 2.0]).isEmpty)
    }

    @Test func everyKindKeepsUnknownFields() throws {
        let context = try context()
        for kind in SyncKind.allCases where kind != .profile && kind != .setting {
            let applied = SyncRecords.apply(kind: kind, id: "r-\(kind.rawValue)", payload: ["futureField": 7], in: context)
            #expect(applied?["futureField"] as? Int == 7, "\(kind.rawValue) dropped it on apply")
            #expect(SyncRecords.item(kind, "r-\(kind.rawValue)", in: context)?.payload["futureField"] as? Int == 7,
                    "\(kind.rawValue) dropped it on push")
        }
    }

    @Test func theServersEchoNeitherDoublesNorChangesIt() throws {
        let context = try context()
        let applied = try #require(SyncRecords.apply(kind: .weightEntry, id: "w1", payload: newer, in: context))
        let entry = try #require(try context.fetch(FetchDescriptor<WeightEntry>()).first)
        let kept = entry.syncUnknown
        // What's sent reads back to the same fingerprint, so a pull right after a push isn't a change.
        #expect(SyncRecords.fingerprint(applied) == SyncRecords.fingerprint(pushed("w1", in: context)))
        let echoed = try #require(SyncRecords.apply(kind: .weightEntry, id: "w1", payload: pushed("w1", in: context), in: context))
        #expect(entry.syncUnknown == kept)
        #expect(SyncRecords.fingerprint(echoed) == SyncRecords.fingerprint(applied))
    }

    @Test func aNewerPullOrARecreatedRecordDropsStaleFields() throws {
        let context = try context()
        SyncRecords.apply(kind: .weightEntry, id: "w1", payload: newer, in: context)
        // The newer app removed `scaleV2`: what was kept is replaced, not added to.
        var next = newer
        next["scaleV2"] = nil
        SyncRecords.apply(kind: .weightEntry, id: "w1", payload: next, in: context)
        #expect(pushed("w1", in: context)["scaleV2"] == nil)
        #expect(pushed("w1", in: context)["hydration"] as? Double == 0.6)
        // Deleted, then made again under the same id by an older app: nothing from before comes back.
        SyncRecords.apply(kind: .weightEntry, id: "w1", payload: nil, in: context)
        try context.save()
        SyncRecords.apply(kind: .weightEntry, id: "w1", payload: ["kg": 60.0], in: context)
        #expect(pushed("w1", in: context)["hydration"] == nil)
        #expect(try context.fetch(FetchDescriptor<WeightEntry>()).map(\.syncUnknown) == [""])
    }

    @Test func aFieldLearnedInAnUpdateIsTakenIn() throws {
        let context = try context()
        SyncRecords.apply(kind: .weightEntry, id: "w1", payload: ["kg": 70.0], in: context)
        let entry = try #require(try context.fetch(FetchDescriptor<WeightEntry>()).first)
        // As an older version kept it: `waistCm` was unknown to it, and this version writes it.
        entry.syncUnknown = SyncUnknown.text(["waistCm": 81.0, "hydration": 0.6], own: [:])
        try context.save()
        #expect(SyncRecords.learned(in: context) == ["weight_entry/w1"])
        SyncRecords.adoptLearned(.weightEntry, "w1", in: context)
        #expect(entry.waistCm == 81.0)
        #expect(SyncUnknown.fields(entry.syncUnknown).keys.sorted() == ["hydration"])
        #expect(SyncRecords.learned(in: context).isEmpty)
    }

    @Test func aRecordWithNothingUnknownIsUnchanged() throws {
        let context = try context()
        let entry = WeightEntry(day: .now, kg: 65)
        context.insert(entry)
        #expect(entry.syncUnknown.isEmpty)
        #expect(SyncRecords.fingerprint(pushed(entry.syncID, in: context)) == SyncRecords.fingerprint(SyncRecords.payload(entry)))
    }
}
