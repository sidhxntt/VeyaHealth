import Foundation
import SwiftData

/// A medicine the user takes, its schedule and reminders, and a log of doses.
@Model
final class Medication {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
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
    @Relationship(deleteRule: .cascade, inverse: \DoseLog.medication) var logs: [DoseLog] = []

    init(draft: MedicationDraft, startDate: Date = .now) {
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
        self.startDate = Calendar.current.startOfDay(for: startDate)
        self.createdAt = .now
    }

    var form: MedicineForm { MedicineForm(rawValue: formID) ?? .tablet }
    var schedule: DoseSchedule { DoseSchedule(rawValue: scheduleID) ?? .once }
    var food: FoodTiming { FoodTiming(rawValue: foodID) ?? .any }

    var doseText: String { MedicationText.dose(amount: amount, unit: unit, form: form) }
    var scheduleText: String { MedicationText.schedule(schedule, weekdays: weekdays, times: times) }

    /// Whether doses are scheduled on `date` (as-needed medicines never are).
    func isDue(on date: Date) -> Bool {
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        guard day >= startDate else { return false }
        if durationDays > 0, let end = calendar.date(byAdding: .day, value: durationDays, to: startDate), day >= end {
            return false
        }
        switch schedule {
        case .once, .twice, .threeTimes: return true
        case .everyOtherDay:
            let days = calendar.dateComponents([.day], from: startDate, to: day).day ?? 0
            return days % 2 == 0
        case .specificDays: return weekdays.contains(calendar.component(.weekday, from: day))
        case .asNeeded: return false
        }
    }

    func log(at minute: Int, on date: Date) -> DoseLog? {
        logs.first { $0.minute == minute && Calendar.current.isDate($0.day, inSameDayAs: date) }
    }

    func logs(on date: Date) -> [DoseLog] {
        logs.filter { Calendar.current.isDate($0.day, inSameDayAs: date) }.sorted { $0.minute < $1.minute }
    }

    /// "1 of 2 taken today", "Not due today", "As needed · 1 today".
    var todayStatus: String {
        let today = Date.now
        if schedule == .asNeeded {
            let count = logs(on: today).filter { $0.takenAt != nil }.count
            return count == 0 ? "As needed" : "As needed · \(count) today"
        }
        guard isDue(on: today) else { return "Not due today" }
        let taken = times.filter { log(at: $0, on: today)?.takenAt != nil }.count
        return "\(taken) of \(times.count) taken today"
    }
}

/// One dose taken or skipped.
@Model
final class DoseLog {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    var day: Date
    /// The scheduled time it belongs to, in minutes after midnight (or when it was
    /// taken, for as-needed medicines).
    var minute: Int
    var takenAt: Date?
    var skipped: Bool
    var medication: Medication?

    init(day: Date, minute: Int, takenAt: Date?, skipped: Bool) {
        self.day = Calendar.current.startOfDay(for: day)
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

    /// Range, step and starting value for an amount in `unit`.
    static func amountInput(for unit: String) -> GoalMetric.Input {
        switch unit {
        case "mg": .number(5...2000, step: 25, start: 500)
        case "mcg": .number(5...1000, step: 25, start: 50)
        case "g": .number(0.5...5, step: 0.5, start: 1)
        case "ml": .number(0.5...60, step: 0.5, start: 5)
        case "drops": .number(1...20, step: 1, start: 2)
        case "puffs": .number(1...6, step: 1, start: 2)
        default: .number(1...100, step: 1, start: 10)
        }
    }
}

enum DoseSchedule: String, CaseIterable, Identifiable {
    case once, twice, threeTimes, everyOtherDay, specificDays, asNeeded

    var id: Self { self }

    var title: String {
        switch self {
        case .once: "Once a day"
        case .twice: "Twice a day"
        case .threeTimes: "3 times a day"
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
        case .asNeeded: []
        default: [8 * 60]
        }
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

    var summary: String {
        var parts = [name.trimmingCharacters(in: .whitespacesAndNewlines)]
        if let form { parts.append(MedicationText.dose(amount: amount, unit: unit, form: form)) }
        var text = parts.filter { !$0.isEmpty }.joined(separator: ", ")
        if let schedule { text += ". " + MedicationText.schedule(schedule, weekdays: Array(weekdays), times: times) }
        if let food, food != .any { text += ", " + food.title.lowercased() }
        if let durationDays { text += durationDays == 0 ? ", ongoing" : ", for \(durationDays) days" }
        return text + "."
    }
}

/// Shared wording for doses and schedules.
enum MedicationText {
    static func dose(amount: Double, unit: String, form: MedicineForm) -> String {
        guard !form.units.isEmpty else { return form.title }
        let number = amount.rounded() == amount
            ? amount.formatted(.number.precision(.fractionLength(0)))
            : amount.formatted(.number.precision(.fractionLength(1)))
        switch form {
        case .tablet, .capsule: return "\(number) \(unit) \(form.rawValue)"
        default: return "\(number) \(unit)"
        }
    }

    static func schedule(_ schedule: DoseSchedule, weekdays: [Int], times: [Int]) -> String {
        let at = times.isEmpty ? "" : " at " + times.map(time).joined(separator: " & ")
        switch schedule {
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
        return (Calendar.current.date(from: parts) ?? .now).formatted(date: .omitted, time: .shortened)
    }
}
