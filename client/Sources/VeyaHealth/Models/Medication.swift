import Foundation
import SwiftData

/// A medicine the user takes, its schedule and reminders, and a log of doses.
@Model
final class Medication {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    /// Prefix for this medicine's notification identifiers.
    var reminderID: UUID
    var name: String
    var formID: String
    var amount: Double
    var unit: String
    var scheduleID: String
    /// Calendar weekdays (1 = Sunday … 7 = Saturday) when the schedule is specific days.
    var weekdays: [Int]
    /// Dose times in minutes after midnight.
    var times: [Int]
    var foodID: String
    /// 0 means ongoing.
    var durationDays: Int
    var remindersOn: Bool
    var startDate: Date
    var createdAt: Date
    /// A stable id for each dose in `times`, in the same order, so a dose keeps its logs when its time is
    /// changed. Empty for medicines saved before slots: theirs are "t<minute>" of the times as they were
    /// (see MedicationSlots.swift).
    var slotIDs: [String] = []
    /// "Only when needed": the most doses in a day before Veya Health warns (0 means no limit).
    var maxPerDay: Int = 0
    /// "Every few hours": the gap between doses, in hours (0 for every other schedule).
    var intervalHours: Int = 0
    /// When the person stopped taking it. Kept, with its dose history, under Past medicines.
    var archivedAt: Date? = nil
    /// The minute of the start day its first dose may be: doses that day before it had already passed when it was
    /// added, so they were never due (0, the whole day, for one started on a day key and those saved before this).
    var startMinute: Int = 0
    /// A course (`durationDays` > 0) ends `durationDays` after its start day at this minute, so it holds its full
    /// days × doses a day counted from its first dose: 5 days of 3 added at 3 PM ends after 2 PM on day six. Taking
    /// it again after a stop moves the end on (see `resume`). Can be below 0 (the day before) for a very short one.
    var endMinute: Int = 0
    /// The last break between "Stop taking" and "Take it again": the doses in it weren't due. Every break is in
    /// `pauseTimes`; this one stays written for phones on an older version, and is all a medicine saved before the
    /// list has (see `breaks`).
    var pausedFrom: Date? = nil
    var pausedUntil: Date? = nil
    /// Every break, oldest first, as (from, until) pairs of seconds since 1970: [from, until, from, until, …].
    /// Read it through `breaks`.
    var pauseTimes: [Double] = []
    /// Its course in days (0 = ongoing) when it was stopped, so "Take it again" carries the same course on:
    /// stopping cuts `durationDays` short, for phones on an older version.
    var stoppedCourseDays: Int = 0
    @Relationship(deleteRule: .cascade, inverse: \DoseLog.medication) var logs: [DoseLog] = []

    /// Added at `addedAt` (an instant): its course starts that day, and that day's doses before it are already past.
    convenience init(draft: MedicationDraft, addedAt: Date = .now) {
        self.init(draft: draft, startDate: Day.key(of: addedAt), firstMinute: Day.minute(of: addedAt))
    }

    /// Starting on the day `startDate` (a day key), from `firstMinute` of it (the whole day by default).
    init(draft: MedicationDraft, startDate: Date, firstMinute: Int = 0) {
        self.reminderID = UUID()
        self.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.formID = (draft.form ?? .tablet).rawValue
        self.amount = draft.amount
        self.unit = draft.unit
        self.scheduleID = (draft.schedule ?? .once).rawValue
        self.weekdays = draft.weekdays.sorted()
        self.times = draft.schedule == .asNeeded ? [] : draft.times
        self.foodID = (draft.food ?? .any).rawValue
        self.durationDays = draft.durationDays ?? 0
        self.remindersOn = draft.reminders ?? false
        self.startDate = Day.key(fromKey: startDate)
        self.createdAt = .now
        self.slotIDs = Medication.newSlotIDs(for: draft.schedule == .asNeeded ? [] : draft.times)
        self.maxPerDay = draft.schedule == .asNeeded ? (draft.maxPerDay ?? 0) : 0
        self.intervalHours = draft.schedule == .everyHours ? (draft.intervalHours ?? 0) : 0
        self.startMinute = firstMinute
        self.endMinute = firstMinute
    }

    var form: MedicineForm { MedicineForm(rawValue: formID) ?? .tablet }
    var schedule: DoseSchedule { DoseSchedule(rawValue: scheduleID) ?? .once }
    var food: FoodTiming { FoodTiming(rawValue: foodID) ?? .any }

    var doseText: String { MedicationText.dose(amount: amount, unit: unit, form: form) }
    var scheduleText: String { MedicationText.schedule(schedule, weekdays: weekdays, times: times, intervalHours: intervalHours) }

    /// Whether any dose is due on `date` (as-needed medicines never are). Which ones: `dueTimes(on:)`.
    /// `date` is a day key (`Day.today`, or `Day.key(of:)` for an instant); days are counted as calendar dates
    /// (see `Day`), so a flight or a clock change doesn't move a dose to another day.
    func isDue(on date: Date) -> Bool {
        times.contains { isDue(at: $0, on: date) }
    }

    /// Whether the dose at `minute` on `date` is due: its schedule has doses that day, it falls inside the course
    /// (from its first dose, `startMinute`, to its end, `endMinute`), and not in any break while it was stopped.
    func isDue(at minute: Int, on date: Date) -> Bool {
        let day = Day.key(fromKey: date)
        guard isScheduled(on: day) else { return false }
        // Stopped: due up to the day before, so its history still counts.
        if let archivedAt, day >= Day.key(of: archivedAt) { return false }
        let dose = DosePoint(day: day, minute: minute)
        guard dose >= courseStart else { return false }
        if let end = courseEnd, dose >= end { return false }
        if pauses.contains(where: { $0.contains(dose) }) { return false }
        return true
    }

    /// The dose times due on `date`, in the order of `times`: on the first day of a course added in the
    /// afternoon, only the evening's.
    func dueTimes(on date: Date) -> [Int] {
        times.filter { isDue(at: $0, on: date) }
    }

    /// The doses due on `date` (see `dueTimes(on:)`), in the order of `times`.
    func dueSlots(on date: Date) -> [DoseSlotTime] {
        slots.filter { isDue(at: $0.minute, on: date) }
    }

    /// Whether its schedule has doses on `day` (a key) at all (every other day, specific weekdays), course aside.
    func isScheduled(on day: Date) -> Bool {
        switch schedule {
        case .once, .twice, .threeTimes, .severalTimes, .everyHours: true
        case .everyOtherDay: Day.distance(from: Day.key(fromKey: startDate), to: Day.key(fromKey: day)) % 2 == 0
        case .specificDays: weekdays.contains(Day.weekday(Day.key(fromKey: day)))
        case .asNeeded: false
        }
    }

    /// Where its first dose may be.
    var courseStart: DosePoint { DosePoint(day: startDate, minute: startMinute) }

    /// Where its course ends, just after its last dose (nil when ongoing).
    var courseEnd: DosePoint? {
        durationDays > 0 ? DosePoint(day: Day.adding(durationDays, to: Day.key(fromKey: startDate)), minute: endMinute) : nil
    }

    /// The day of its course's last dose (nil when ongoing).
    var courseLastDay: Date? {
        guard let end = courseEnd else { return nil }
        return times.contains { $0 < end.minute } ? end.day : Day.adding(-1, to: end.day)
    }

    /// Every break between stopping and taking it again, oldest first: the list in `pauseTimes`, and the last
    /// break in `pausedFrom`/`pausedUntil` when the list doesn't have it (a medicine saved before the list, or taken
    /// again on a phone on an older version, which writes only those two).
    var breaks: [(from: Date, until: Date)] {
        var all = Medication.breaks(from: pauseTimes)
        if let pausedFrom, let pausedUntil,
           !all.contains(where: { Medication.same($0.from, pausedFrom) && Medication.same($0.until, pausedUntil) }) {
            all.append((pausedFrom, pausedUntil))
        }
        return all
    }

    /// The breaks as stretches of the schedule, when nothing was due.
    var pauses: [Range<DosePoint>] {
        breaks.compactMap { span in
            let from = DosePoint(span.from), until = DosePoint(span.until)
            return from < until ? from..<until : nil
        }
    }

    /// `pauseTimes` read as pairs (a stray last number is left out).
    static func breaks(from times: [Double]) -> [(from: Date, until: Date)] {
        stride(from: 0, to: times.count - 1, by: 2).map {
            (Date(timeIntervalSince1970: times[$0]), Date(timeIntervalSince1970: times[$0 + 1]))
        }
    }

    /// Two instants of a break match within a second: one read back from the server has lost its finer part.
    private static func same(_ a: Date, _ b: Date) -> Bool {
        abs(a.timeIntervalSince(b)) < 1
    }

    /// The log of the dose now at `minute` on `date`, matched by its slot (see MedicationSlots.swift), so a dose
    /// whose time was changed after it was logged still shows as logged.
    func log(at minute: Int, on date: Date) -> DoseLog? {
        if let slot = slots.first(where: { $0.minute == minute }) {
            return log(for: slot, on: date)
        }
        let day = Day.key(fromKey: date)
        return logs.first { $0.minute == minute && $0.day == day }
    }

    func logs(on date: Date) -> [DoseLog] {
        let day = Day.key(fromKey: date)
        return logs.filter { $0.day == day }.sorted { $0.minute < $1.minute }
    }

    /// "1 of 2 taken today", "Not due today", "As needed · 1 today".
    var todayStatus: String {
        let today = Day.today
        if schedule == .asNeeded {
            let count = logs(on: today).filter { $0.takenAt != nil }.count
            if maxPerDay > 0 { return "As needed · \(count) of \(maxPerDay) today" }
            // Under a schedule line that already says "As needed", so not that again (18 Dec).
            return count == 0 ? "None taken today" : "As needed · \(count) today"
        }
        let due = dueTimes(on: today)
        guard !due.isEmpty else { return "Not due today" }
        let taken = due.filter { log(at: $0, on: today)?.takenAt != nil }.count
        return "\(taken) of \(due.count) taken today"
    }
}

/// A place in a medicine's schedule: a calendar day (its key, see `Day`) and a minute of that day, so a course's
/// first and last dose can fall partway through a day. Ordered by day, then minute.
struct DosePoint: Comparable, Hashable, Sendable {
    let day: Date
    let minute: Int

    /// A minute below 0 or past midnight moves to the day before or after.
    init(day: Date, minute: Int) {
        let shift = minute >= 0 ? minute / 1440 : -((1439 - minute) / 1440)
        self.day = Day.adding(shift, to: Day.key(fromKey: day))
        self.minute = minute - shift * 1440
    }

    /// Where an instant falls, by the phone's clock.
    init(_ instant: Date, calendar: Calendar = Day.calendar) {
        self.init(day: Day.key(of: instant, calendar: calendar), minute: Day.minute(of: instant, calendar: calendar))
    }

    static func < (a: DosePoint, b: DosePoint) -> Bool {
        a.day != b.day ? a.day < b.day : a.minute < b.minute
    }
}

/// One dose taken or skipped.
@Model
final class DoseLog {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var day: Date
    /// The scheduled time it belongs to, in minutes after midnight (or when it was
    /// taken, for as-needed medicines).
    var minute: Int
    var takenAt: Date?
    var skipped: Bool
    /// The dose it belongs to (`Medication.slotIDs`). nil for older logs and as-needed doses: those match by
    /// `minute` (see MedicationSlots.swift).
    var slotID: String?
    var medication: Medication?

    /// `day` is a day key (`Day.today` for a dose logged now).
    init(day: Date, minute: Int, takenAt: Date?, skipped: Bool) {
        self.day = Day.key(fromKey: day)
        self.minute = minute
        self.takenAt = takenAt
        self.skipped = skipped
    }
}

// MARK: - Choices

enum MedicineForm: String, CaseIterable, Identifiable {
    case tablet, capsule, liquid, drops, inhaler, injection, cream

    var id: Self { self }

    var title: String { rawValue.capitalized }

    /// Units offered for the amount; empty means no amount step (creams).
    var units: [String] {
        switch self {
        case .tablet, .capsule: ["mg", "mcg", "g"]
        case .liquid: ["ml"]
        case .drops: ["drops"]
        case .inhaler: ["puffs"]
        case .injection: ["units", "ml"]
        case .cream: []
        }
    }

    /// Food timing only matters for things you swallow.
    var asksAboutFood: Bool { [.tablet, .capsule, .liquid].contains(self) }

    /// Range, step and starting value for an amount in `unit`. The steps are for − and +; any strength in the
    /// range can be typed (2.5 mg, 12.5 mcg, 81 mg), see AddMedicationView's amount step.
    static func amountInput(for unit: String) -> GoalMetric.Input {
        switch unit {
        case "mg": .number(0.01...5000, step: 25, start: 500)
        case "mcg": .number(0.1...5000, step: 25, start: 50)
        case "g": .number(0.01...20, step: 0.5, start: 1)
        case "ml": .number(0.1...500, step: 0.5, start: 5)
        case "drops": .number(1...40, step: 1, start: 2)
        case "puffs": .number(1...12, step: 1, start: 2)
        default: .number(0.5...1000, step: 1, start: 10)
        }
    }
}

/// How often a medicine is taken. An older app reading a schedule it doesn't know treats it as daily at its
/// times, which is what "4 or more times a day" and "every few hours" are.
enum DoseSchedule: String, CaseIterable, Identifiable {
    case once, twice, threeTimes, severalTimes, everyHours, everyOtherDay, specificDays, asNeeded

    var id: Self { self }

    var title: String {
        switch self {
        case .once: "Once a day"
        case .twice: "Twice a day"
        case .threeTimes: "3 times a day"
        case .severalTimes: "4 or more times a day"
        case .everyHours: "Every few hours"
        case .everyOtherDay: "Every other day"
        case .specificDays: "On specific days"
        case .asNeeded: "Only when needed"
        }
    }

    /// Starting dose times, in minutes after midnight.
    var defaultTimes: [Int] {
        switch self {
        case .twice: [8 * 60, 20 * 60]
        case .threeTimes: [8 * 60, 14 * 60, 20 * 60]
        case .severalTimes: [8 * 60, 12 * 60, 16 * 60, 20 * 60]
        case .everyHours: DoseSchedule.times(every: 6, from: 6 * 60)
        case .asNeeded: []
        default: [8 * 60]
        }
    }

    /// The day's dose times every `hours` hours from the first dose, earliest first: every 6 hours from
    /// 6:00 AM is 12:00 AM, 6:00 AM, 12:00 PM and 6:00 PM.
    static func times(every hours: Int, from first: Int) -> [Int] {
        guard hours > 0 else { return [first] }
        let day = 24 * 60
        return stride(from: 0, to: day, by: hours * 60).map { (first + $0) % day }.sorted()
    }
}

enum FoodTiming: String, CaseIterable, Identifiable {
    case before, with, after, any

    var id: Self { self }

    var title: String {
        switch self {
        case .before: "Before food"
        case .with: "With food"
        case .after: "After food"
        case .any: "Doesn't matter"
        }
    }
}

/// Answers so far in the Add Your Medications form.
struct MedicationDraft {
    var name = ""
    var form: MedicineForm?
    var amount: Double = 0
    var unit = ""
    var schedule: DoseSchedule?
    var weekdays: Set<Int> = []
    var times: [Int] = []
    var food: FoodTiming?
    var durationDays: Int?
    var reminders: Bool?
    /// "Only when needed": the most a day (0 means no limit).
    var maxPerDay: Int?
    /// "Every few hours": hours between doses.
    var intervalHours: Int?

    var summary: String {
        var parts = [name.trimmingCharacters(in: .whitespacesAndNewlines)]
        if let form { parts.append(MedicationText.dose(amount: amount, unit: unit, form: form)) }
        var text = parts.filter { !$0.isEmpty }.joined(separator: ", ")
        if let schedule {
            text += ". " + MedicationText.schedule(schedule, weekdays: Array(weekdays), times: times, intervalHours: intervalHours ?? 0)
            if schedule == .asNeeded, let maxPerDay, maxPerDay > 0 { text += ", at most \(maxPerDay) a day" }
        }
        if let food, food != .any { text += ", " + food.title.lowercased() }
        if let durationDays { text += durationDays == 0 ? ", ongoing" : ", for \(durationDays) days" }
        return text + "."
    }
}

/// Shared wording for doses and schedules.
enum MedicationText {
    static func dose(amount: Double, unit: String, form: MedicineForm) -> String {
        guard !form.units.isEmpty else { return form.title }
        // Up to two places, so 2.5 mg, 12.5 mcg and 0.25 mg read as written.
        let number = amount.formatted(.number.precision(.fractionLength(0...2)))
        switch form {
        case .tablet, .capsule: return "\(number) \(unit) \(form.rawValue)"
        default: return "\(number) \(unit)"
        }
    }

    static func schedule(_ schedule: DoseSchedule, weekdays: [Int], times: [Int], intervalHours: Int = 0) -> String {
        let at = times.isEmpty ? "" : " at " + times.map(time).joined(separator: " & ")
        switch schedule {
        case .everyHours:
            let hours = intervalHours > 0 ? intervalHours : (times.isEmpty ? 0 : 24 / times.count)
            return hours > 0 ? "Every \(hours) hours" + at : schedule.title + at
        case .severalTimes:
            return "\(times.count) times a day" + at
        case .specificDays:
            let symbols = Calendar.current.shortWeekdaySymbols
            let days = weekdays.sorted().map { symbols[($0 - 1) % 7] }.joined(separator: ", ")
            return (days.isEmpty ? "On specific days" : "Every \(days)") + at
        case .asNeeded:
            return "As needed"
        default:
            return schedule.title + at
        }
    }

    static func time(_ minutes: Int) -> String {
        var parts = DateComponents()
        parts.hour = minutes / 60
        parts.minute = minutes % 60
        return (Day.calendar.date(from: parts) ?? .now).formatted(date: .omitted, time: .shortened)
    }
}
