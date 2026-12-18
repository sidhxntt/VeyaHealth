import Foundation
import SwiftData

/// Day stamps written before day keys (see `Day`), brought over: once for what's on the phone (`DayMigration`),
/// and for every record that arrives from the server (`Day.normalize(record:kind:)`), since a phone still on an
/// older version can push the old form at any time.
extension Day {
    /// Payload fields that held local midnight, by sync kind (`SyncKind.rawValue`).
    static let stampFields: [String: [String]] = [
        "medication": ["startDate"],
        "dose_log": ["day"],
        "goal_log": ["day"],
        "personal_challenge": ["startDate", "bonusRunStart"],
        "challenge_log": ["date"],
        "workout_plan": ["startDate"],
        "workout_log": ["day"],
        "score_snapshot": ["day"],
        "cycle_entry": ["day"],
    ]

    /// Payload fields that held the moment something was logged and now hold its day. Food used to keep the time
    /// it was eaten in `day`; the day it belongs to is that moment's date here.
    static let momentFields: [String: [String]] = [
        "food_entry": ["day"],
    ]

    /// A server record's payload with its day fields as keys. Pure: the same payload in gives the same payload
    /// out, and one already in the new form comes back unchanged. SyncRecords.apply calls it on every record.
    static func normalize(record raw: JSON, kind: String, calendar: Calendar = Day.calendar) -> JSON {
        var out = raw
        for field in stampFields[kind] ?? [] {
            if let date = WireDate.date(raw[field]) { out[field] = WireDate.string(normalize(date, calendar: calendar)) }
        }
        for field in momentFields[kind] ?? [] {
            if let date = WireDate.date(raw[field]) { out[field] = WireDate.string(normalizeMoment(date, calendar: calendar)) }
        }
        return out
    }
}

/// Converts what's on the phone, once per store: it runs when the store opens, before any sync, so everything it
/// sees was written by an older version, and then marks itself done. That's what makes a local midnight that looks
/// like a key (UTC+12) safe to read as the stamp it is (`Day.normalizeStored`). Run again from a zone west of
/// UTC+12, a key is left alone, so it changes nothing; it isn't run again (only tests `force` it).
@MainActor
enum DayMigration {
    static let doneKey = "day.keysMigrated"

    /// Returns how many values it changed.
    @discardableResult
    static func run(in context: ModelContext, calendar: Calendar = Day.calendar, force: Bool = false) -> Int {
        guard force || !UserDefaults.standard.bool(forKey: doneKey) else { return 0 }
        var changed = 0
        // Each returns the new value, or nil when it's already right (so untouched records stay untouched).
        func stamp(_ date: Date) -> Date? {
            let key = Day.normalizeStored(date, calendar: calendar)
            guard key != date else { return nil }
            changed += 1
            return key
        }
        func moment(_ date: Date) -> Date? {
            let key = Day.calendar(like: calendar).startOfDay(for: date) == date
                ? Day.key(of: date, calendar: calendar) : Day.normalizeMoment(date, calendar: calendar)
            guard key != date else { return nil }
            changed += 1
            return key
        }
        func each<T: PersistentModel>(_ type: T.Type, _ body: (T) -> Void) {
            for item in (try? context.fetch(FetchDescriptor<T>())) ?? [] { body(item) }
        }
        each(Medication.self) { m in if let key = stamp(m.startDate) { m.startDate = key } }
        each(DoseLog.self) { m in if let key = stamp(m.day) { m.day = key } }
        each(GoalLog.self) { m in if let key = stamp(m.day) { m.day = key } }
        each(PersonalChallenge.self) { m in
            if let key = stamp(m.startDate) { m.startDate = key }
            if let start = m.bonusRunStart, let key = stamp(start) { m.bonusRunStart = key }
        }
        each(ChallengeLog.self) { m in if let key = stamp(m.date) { m.date = key } }
        each(WorkoutPlan.self) { m in if let key = stamp(m.startDate) { m.startDate = key } }
        each(WorkoutLog.self) { m in if let key = stamp(m.day) { m.day = key } }
        each(ScoreSnapshot.self) { m in if let key = stamp(m.day) { m.day = key } }
        each(CycleEntry.self) { m in if let key = stamp(m.day) { m.day = key } }
        each(FoodEntry.self) { m in if let key = moment(m.day) { m.day = key } }
        if changed > 0 { try? context.save() }
        UserDefaults.standard.set(true, forKey: doneKey)
        return changed
    }
}
