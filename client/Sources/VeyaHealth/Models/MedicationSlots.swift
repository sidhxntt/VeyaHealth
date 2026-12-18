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

    /// Logs on `date` (a day key) that belong to `slot` (not counting ones deleted but not saved yet).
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

    /// Marks the dose at `slot` on the day `date` (a key) taken or skipped, and returns its log. With `toggle` (a tap in the app), marking a dose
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
        guard let last = courseLastDay else { return true }
        return Day.today <= last
    }

    /// Stops it: no more reminders and nothing due from today, while its dose history stays. Its course is kept
    /// (`stoppedCourseDays`) for "Take it again", and `durationDays` ends today, so a phone on an older version
    /// (which doesn't know `archivedAt`) stops reminding too.
    func archive(at now: Date = Day.now) {
        if archivedAt == nil { stoppedCourseDays = durationDays }
        archivedAt = now
        remindersOn = false
        let days = Day.distance(from: Day.key(fromKey: startDate), to: Day.key(of: now))
        if durationDays == 0 || durationDays > days { durationDays = max(days, 1) }
    }

    /// Taking it again. An ongoing medicine carries on ongoing. A course carries on with the doses it had left
    /// when it was stopped, from the next one due now, so it still ends after its full number; one that had
    /// finished runs its course again in full. Nothing is due in the break, nor in any earlier one (`breaks`), and
    /// the end has already moved on for those. Reminders come back on if it has dose times.
    func resume(at now: Date = Day.now) {
        let here = DosePoint(now)
        let stopped = archivedAt
        let days = stopped == nil ? durationDays : stoppedCourseDays
        archivedAt = nil
        stoppedCourseDays = 0
        remindersOn = schedule != .asNeeded && !times.isEmpty
        durationDays = days
        guard days > 0, let end = courseEnd else {
            durationDays = 0
            if let stopped { addBreak(from: stopped, until: now) }
            return
        }
        // The break: from the stop (or the course's end, when it had finished) to now.
        let from = min(stopped.map { DosePoint($0) } ?? end, here)
        var left = courseDoses(from: from, to: end)
        if left == 0 { left = courseDoses(from: courseStart, to: end) }
        addBreak(from: stopped.map { min($0, now) } ?? Day.time(from.minute, on: from.day), until: now)
        guard left > 0 else { return }
        setCourseEnd(courseEnd(holding: left, from: here))
    }

    /// Adds a break to the list (taking in one only `pausedFrom`/`pausedUntil` held), and writes it there too as
    /// the last one, for phones on an older version. An empty one (nothing was stopped) is left out.
    private func addBreak(from: Date, until: Date) {
        guard from < until else { return }
        let all = breaks + [(from: from, until: until)]
        pauseTimes = all.flatMap { [$0.from.timeIntervalSince1970, $0.until.timeIntervalSince1970] }
        pausedFrom = from
        pausedUntil = until
    }

    /// The days of its course still to take from `today` (a key) to its last dose: days with a dose in the course
    /// and not in a break. nil when ongoing, 0 once it's stopped or done.
    func courseDaysLeft(from today: Date = Day.today) -> Int? {
        guard let end = courseEnd else { return nil }
        guard archivedAt == nil else { return 0 }
        let pauses = self.pauses
        var count = 0
        var day = max(Day.key(fromKey: today), Day.key(fromKey: startDate))
        while day <= end.day {
            let any = countsDay(day) && courseTimes.contains { minute in
                let dose = DosePoint(day: day, minute: minute)
                return dose >= courseStart && dose < end && !pauses.contains { $0.contains(dose) }
            }
            if any { count += 1 }
            day = Day.adding(1, to: day)
        }
        return count
    }

    /// The times a course counts doses at: an as-needed one counts days.
    private var courseTimes: [Int] {
        schedule == .asNeeded || times.isEmpty ? [0] : times.sorted()
    }

    private func countsDay(_ day: Date) -> Bool {
        schedule == .asNeeded || isScheduled(on: day)
    }

    /// The course's doses from `from` up to `to`, not counting any break.
    private func courseDoses(from: DosePoint, to: DosePoint) -> Int {
        guard from < to else { return 0 }
        let pauses = self.pauses
        var count = 0
        var day = from.day
        while day <= to.day {
            if countsDay(day) {
                count += courseTimes.filter { minute in
                    let dose = DosePoint(day: day, minute: minute)
                    return dose >= from && dose < to && !pauses.contains { $0.contains(dose) }
                }.count
            }
            day = Day.adding(1, to: day)
        }
        return count
    }

    /// Just after the `count`th dose from `from`.
    private func courseEnd(holding count: Int, from: DosePoint) -> DosePoint {
        var left = count
        var day = from.day
        // Ten years at most, so a schedule with no doses can't loop for ever.
        for _ in 0..<3660 {
            if countsDay(day) {
                for minute in courseTimes where DosePoint(day: day, minute: minute) >= from {
                    left -= 1
                    if left == 0 { return DosePoint(day: day, minute: minute + 1) }
                }
            }
            day = Day.adding(1, to: day)
        }
        return DosePoint(day: day, minute: 0)
    }

    /// Stores `end` as days from the start day and a minute of the last one (below 0 when it's the start day).
    private func setCourseEnd(_ end: DosePoint) {
        let days = Day.distance(from: Day.key(fromKey: startDate), to: end.day)
        durationDays = max(days, 1)
        endMinute = end.minute - (durationDays - days) * 1440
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
/// on an older version keeps working without them: dose ids fall back to "t<minute>", a stopped medicine's
/// course ends the day it was stopped, and a course counts whole days from its start day. "pauses" is every break
/// as [[from, until], …] in wire dates; an older phone keeps it untouched (SyncUnknown) and sees only the last
/// break, in "pausedFrom"/"pausedUntil". One it takes again writes only those two, and `breaks` adds that break on.
extension Medication {
    var syncExtras: JSON {
        var extras: JSON = ["slotIDs": slotIDs, "maxPerDay": maxPerDay, "intervalHours": intervalHours, "archivedAt": WireDate.optional(archivedAt),
                            "startMinute": startMinute, "endMinute": endMinute, "pausedFrom": WireDate.optional(pausedFrom),
                            "pausedUntil": WireDate.optional(pausedUntil), "stoppedCourseDays": stoppedCourseDays]
        // Only with a break, so a medicine never stopped sends what it did before (breaks are never taken away).
        let breaks = self.breaks
        if !breaks.isEmpty { extras["pauses"] = breaks.map { [WireDate.string($0.from), WireDate.string($0.until)] } }
        return extras
    }

    func applySyncExtras(_ p: Payload) {
        slotIDs = p.strings("slotIDs", slotIDs)
        maxPerDay = p.int("maxPerDay", maxPerDay)
        intervalHours = p.int("intervalHours", intervalHours)
        archivedAt = p.optionalDate("archivedAt", archivedAt)
        startMinute = p.int("startMinute", startMinute)
        endMinute = p.int("endMinute", endMinute)
        pausedFrom = p.optionalDate("pausedFrom", pausedFrom)
        pausedUntil = p.optionalDate("pausedUntil", pausedUntil)
        stoppedCourseDays = p.int("stoppedCourseDays", stoppedCourseDays)
        // Without the list (an older phone's payload), what's here stays.
        if let list = p.raw["pauses"] as? [[Any]] {
            pauseTimes = list.flatMap { pair -> [Double] in
                guard pair.count == 2, let from = WireDate.date(pair[0]), let until = WireDate.date(pair[1]) else { return [] }
                return [from.timeIntervalSince1970, until.timeIntervalSince1970]
            }
        }
    }
}

extension DoseLog {
    var syncExtras: JSON { ["slotID": slotID ?? NSNull()] }

    func applySyncExtras(_ p: Payload) {
        slotID = p.optionalString("slotID", slotID)
    }
}
