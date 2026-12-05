import Foundation
import SwiftData

/// One dose of a medicine in a day: its stable id (`Medication.slotIDs`) and its time now, in minutes after
/// midnight.
struct DoseSlotTime: Hashable, Sendable {
    let id: String
    let minute: Int
}

// MARK: - Slots

/// A dose's logs follow its slot, not its clock time. Change 8:00 AM to 9:00 AM and the dose keeps its id, so a
/// dose taken at 8 this morning still shows as taken. Medicines saved before slots have no ids stored: each
/// dose's id is "t<minute>" of its time then, which is also what its older logs (no `slotID`) point at. The
/// first time edit writes those ids down before the times move.
extension Medication {
    /// Today's doses, in the order of `times`.
    var slots: [DoseSlotTime] {
        times.indices.map { DoseSlotTime(id: slotID(at: $0), minute: times[$0]) }
    }

    func slotID(at index: Int) -> String {
        index < slotIDs.count && !slotIDs[index].isEmpty ? slotIDs[index] : Medication.legacySlotID(times[index])
    }

    func slot(id: String) -> DoseSlotTime? {
        slots.first { $0.id == id }
    }

    /// The id a dose at `minute` had before slots: older logs carry only their minute.
    static func legacySlotID(_ minute: Int) -> String { "t\(minute)" }

    /// Ids for a new medicine's times: "t<minute>", the same on every phone (a phone that never got the ids
    /// works them out the same way), with "-2", "-3" for a time listed twice.
    static func newSlotIDs(for times: [Int]) -> [String] {
        var used = Set<String>()
        return times.map { minute in
            var id = legacySlotID(minute)
            var n = 2
            while used.contains(id) {
                id = "\(legacySlotID(minute))-\(n)"
                n += 1
            }
            used.insert(id)
            return id
        }
    }

    /// Changes the dose times. Each entry is a dose's id (nil for a dose being added) and its new time; a dose
    /// left out is removed, and its logs stay in the history without counting against a new dose.
    func setSlots(_ new: [(id: String?, minute: Int)]) {
        let ordered = new.sorted { $0.minute < $1.minute }
        times = ordered.map(\.minute)
        // A new dose gets an id no dose has had, so a removed dose's old logs never attach to it.
        slotIDs = ordered.map { $0.id ?? "s" + UUID().uuidString.prefix(8).lowercased() }
    }

    // MARK: Logs

    /// Logs on `date` that belong to `slot` (not counting ones deleted but not saved yet).
    func logs(for slot: DoseSlotTime, on date: Date) -> [DoseLog] {
        let others = Set(slots.map(\.id)).subtracting([slot.id])
        return logs(on: date).filter { !$0.isDeleted && Medication.matches(logSlot: $0.slotID, logMinute: $0.minute, slot: slot, otherSlotIDs: others) }
    }

    /// The log that counts for `slot` on `date` (see `preferred`).
    func log(for slot: DoseSlotTime, on date: Date) -> DoseLog? {
        Medication.preferred(logs(for: slot, on: date))
    }

    /// Whether a log belongs to `slot`: logged against its id; or, for an older log or one from a phone that
    /// doesn't know slots, logged at the time the slot had when its id was made, or at its time now, unless
    /// that time names another slot.
    static func matches(logSlot: String?, logMinute: Int, slot: DoseSlotTime, otherSlotIDs: Set<String>) -> Bool {
        if let logSlot { return logSlot == slot.id }
        let legacy = legacySlotID(logMinute)
        if legacy == slot.id { return true }
        return logMinute == slot.minute && !otherSlotIDs.contains(legacy)
    }

    /// One dose logged on two phones offline leaves two logs. The one that counts, the same on every phone:
    /// taken over skipped, then the earliest taken, then the lower id.
    static func preferred(_ logs: [DoseLog]) -> DoseLog? {
        logs.min { comesFirst(($0.takenAt, $0.syncID), ($1.takenAt, $1.syncID)) }
    }

    static func comesFirst(_ a: (takenAt: Date?, id: String), _ b: (takenAt: Date?, id: String)) -> Bool {
        switch (a.takenAt, b.takenAt) {
        case let (x?, y?) where x != y: return x < y
        case (.some, nil): return true
        case (nil, .some): return false
        default: return a.id < b.id
        }
    }

    /// Marks a dose taken or skipped and returns its log. With `toggle` (a tap in the app), marking a dose
    /// the way it already is clears it, and returns nil.
    @discardableResult
    func mark(_ slot: DoseSlotTime, on date: Date, taken: Bool, at now: Date = .now, toggle: Bool, in context: ModelContext) -> DoseLog? {
        let existing = logs(for: slot, on: date)
        if let log = Medication.preferred(existing) {
            for extra in existing where extra !== log { context.delete(extra) }
            let alreadySo = taken ? log.takenAt != nil : log.skipped
            if alreadySo {
                if toggle {
                    context.delete(log)
                    return nil
                }
                return log
            }
            log.takenAt = taken ? now : nil
            log.skipped = !taken
            log.slotID = slot.id
            return log
        }
        let log = DoseLog(day: date, minute: slot.minute, takenAt: taken ? now : nil, skipped: !taken)
        log.slotID = slot.id
        log.medication = self
        context.insert(log)
        return log
    }

    /// Deletes the extra logs of doses logged twice (on two phones offline), keeping the `preferred` one. Every
    /// phone keeps the same one, so the deletions they sync agree. Returns how many went.
    @discardableResult
    static func removeDuplicateLogs(in context: ModelContext) -> Int {
        let medications = (try? context.fetch(FetchDescriptor<Medication>())) ?? []
        var removed = 0
        for medication in medications where medication.schedule != .asNeeded {
            let slots = medication.slots
            let ids = Set(slots.map(\.id))
            for day in Set(medication.logs.map(\.day)) {
                let logs = medication.logs(on: day).filter { !$0.isDeleted }
                guard logs.count > 1 else { continue }
                for slot in slots {
                    let mine = logs.filter { matches(logSlot: $0.slotID, logMinute: $0.minute, slot: slot, otherSlotIDs: ids.subtracting([slot.id])) }
                    guard mine.count > 1, let keep = preferred(mine) else { continue }
                    for log in mine where log !== keep {
                        context.delete(log)
                        removed += 1
                    }
                }
            }
        }
        return removed
    }
}

// MARK: - Taking it now, and stopping

extension Medication {
    /// Taken now: not stopped, and its course (if it has a set number of days) hasn't ended.
    var isActive: Bool {
        if archivedAt != nil { return false }
        guard durationDays > 0 else { return true }
        return Day.today < Day.adding(durationDays, to: Day.key(for: startDate))
    }

    /// Stops it: no more reminders and nothing due from today, while its dose history stays. The course also
    /// ends today, so a phone on an older version (which doesn't know `archivedAt`) stops reminding too.
    func archive(at now: Date = Day.now) {
        archivedAt = now
        remindersOn = false
        let days = Day.distance(from: Day.key(for: startDate), to: Day.key(for: now))
        if durationDays == 0 || durationDays > days { durationDays = max(days, 1) }
    }

    /// Taking it again, ongoing from today's schedule. Reminders come back on if it has dose times.
    func resume() {
        archivedAt = nil
        durationDays = 0
        remindersOn = schedule != .asNeeded && !times.isEmpty
    }

    /// As-needed doses taken on `date`.
    func takenCount(on date: Date) -> Int {
        logs(on: date).filter { $0.takenAt != nil }.count
    }

    /// "Only when needed" with a daily maximum that's been reached on `date`.
    func reachedMaximum(on date: Date) -> Bool {
        maxPerDay > 0 && takenCount(on: date) >= maxPerDay
    }

    /// Another medicine being taken now with the same name, or one name inside the other ("Vitamin D" and
    /// "Vitamin D3": one starts with the other), so adding it again warns about a double dose.
    static func duplicate(of name: String, among medications: [Medication]) -> Medication? {
        medications.first { $0.isActive && namesMatch($0.name, name) }
    }

    static func namesMatch(_ a: String, _ b: String) -> Bool {
        func clean(_ text: String) -> String {
            text.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        let x = clean(a), y = clean(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        if x == y { return true }
        let (short, long) = x.count < y.count ? (x, y) : (y, x)
        return short.count >= 4 && long.hasPrefix(short)
    }
}

// MARK: - Sync

/// The fields added after the first release, in the medicine's and the log's sync payloads (SyncRecords merges
/// them in, and applies them back). They live here so the model and its wire format change together. A phone
/// on an older version keeps working without them: dose ids fall back to "t<minute>", and a stopped medicine's
/// course ends the day it was stopped.
extension Medication {
    var syncExtras: JSON {
        ["slotIDs": slotIDs, "maxPerDay": maxPerDay, "intervalHours": intervalHours, "archivedAt": WireDate.optional(archivedAt)]
    }

    func applySyncExtras(_ p: Payload) {
        slotIDs = p.strings("slotIDs", slotIDs)
        maxPerDay = p.int("maxPerDay", maxPerDay)
        intervalHours = p.int("intervalHours", intervalHours)
        archivedAt = p.optionalDate("archivedAt", archivedAt)
    }
}

extension DoseLog {
    var syncExtras: JSON { ["slotID": slotID ?? NSNull()] }

    func applySyncExtras(_ p: Payload) {
        slotID = p.optionalString("slotID", slotID)
    }
}
