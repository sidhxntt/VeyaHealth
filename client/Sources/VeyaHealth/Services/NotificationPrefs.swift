import Foundation
import SwiftData
import UserNotifications

/// What Veya Health may notify about, set in Profile › Notifications. Each kind's
/// scheduler reads these; changing one reschedules everything (`apply`).
/// See DESIGN.md › Notifications.
@MainActor
enum NotificationPrefs {
    enum Kind: String, CaseIterable, Identifiable {
        case medicines, challenges, checkAlerts, checkReminders, followUps, cycle, mens, morning
        /// Sent by the server (a push), not scheduled here: a document it read is ready.
        case documents
        var id: Self { self }

        var key: String { "notify.\(rawValue)" }
        /// On unless turned off; the morning summary starts off.
        var byDefault: Bool { self != .morning }

        var title: String {
            switch self {
            case .medicines: "Medicine reminders"
            case .challenges: "Challenge check-ins"
            case .checkAlerts: "Check alerts"
            case .checkReminders: "Check reminders"
            case .followUps: "Symptom follow-ups"
            case .cycle: "Women's health"
            case .mens: "Men's health"
            case .morning: "Morning summary"
            case .documents: "Documents read"
            }
        }

        var detail: String {
            switch self {
            case .medicines: "At each dose time, for medicines with reminders on"
            case .challenges: "Once a day at the time you picked, to log your challenge"
            case .checkAlerts: "When a check goes off, like a high resting heart rate"
            case .checkReminders: "Reminders you set as checks, like \"check my blood pressure every Sunday\""
            case .followUps: "When Care+ offers to remind you to log how you feel"
            case .cycle: "The day before your period and when a screening is due. Always discreet: they never say what they're about"
            case .mens: "A monthly self-check, a blood pressure check when it's been a month, and screenings due. Always discreet"
            case .morning: "A daily nudge to see what's due today"
            case .documents: "When a lab report or prescription read on Veya Health's servers is ready. Never says what's in it"
            }
        }

        var symbol: String {
            switch self {
            case .medicines: "pills.fill"
            case .challenges: "flame.fill"
            case .checkAlerts: "exclamationmark.triangle.fill"
            case .checkReminders: "bell.fill"
            case .followUps: "note.text"
            case .cycle: "drop.fill"
            case .mens: "figure.stand"
            case .morning: "sun.max.fill"
            case .documents: "doc.text.fill"
            }
        }

        /// Pending notification identifiers it owns.
        var prefix: String {
            switch self {
            case .medicines: "med."
            case .challenges: "challenge."
            case .checkAlerts: "check.alert."
            case .checkReminders: "check.remind."
            case .followUps: "note."
            case .cycle: "cycle."
            case .mens: "mens."
            case .morning: "today.morning"
            case .documents: "push.documents"
            }
        }
    }

    static let earlyKey = "notify.medicineEarly"
    static let morningMinuteKey = "notify.morningMinute"
    static let soundKey = "notify.sound"

    static func isOn(_ kind: Kind) -> Bool {
        UserDefaults.standard.object(forKey: kind.key) as? Bool ?? kind.byDefault
    }

    /// Minutes before a dose to remind (0, 5, 10 or 15).
    static var medicineEarly: Int { UserDefaults.standard.integer(forKey: earlyKey) }

    static var morningMinute: Int { UserDefaults.standard.object(forKey: morningMinuteKey) as? Int ?? 8 * 60 + 30 }

    /// The sound for every Veya Health notification, or none.
    static var sound: UNNotificationSound? {
        (UserDefaults.standard.object(forKey: soundKey) as? Bool ?? true) ? .default : nil
    }

    /// Reschedules everything after a change.
    static func apply(in context: ModelContext) {
        let center = UNUserNotificationCenter.current()
        MedicationReminders.reschedule(in: context)
        let challenges = (try? context.fetch(FetchDescriptor<PersonalChallenge>())) ?? []
        for challenge in challenges { ChallengeReminders.schedule(challenge) }
        CheckEngine.run(in: context)
        if !isOn(.followUps) {
            Task {
                let pending = await center.pendingNotificationRequests()
                center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(Kind.followUps.prefix) })
            }
        }
        scheduleMorning()
        scheduleCycle()
        scheduleMens()
    }

    /// Women's health: the day before the next period, and a weekend nudge
    /// when a screening is due. The text never says what it's about.
    static func scheduleCycle() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["cycle.period", "cycle.screening"])
        let person = UserProfile.current
        guard isOn(.cycle), person.womensHealthEnabled else { return }
        let calendar = Calendar.current
        let content = UNMutableNotificationContent()
        content.title = "Veya Health"
        content.sound = sound
        if person.stage?.tracksCycle ?? true {
            let cycle = CycleCache.summary
            if cycle.lateBy == 0, let next = cycle.nextStart,
               let eve = calendar.date(byAdding: .day, value: -1, to: next),
               let fire = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: eve), fire > .now {
                content.body = "A gentle reminder for tomorrow. Open the app for details."
                center.add(UNNotificationRequest(identifier: "cycle.period", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)), withCompletionHandler: nil)
            }
        }
        if Screening.applying(to: person).contains(where: { $0.due }) {
            let nudge = UNMutableNotificationContent()
            nudge.title = "Veya Health"
            nudge.body = "Something in Women's Health is due. Open the app when you have a moment."
            nudge.sound = sound
            center.add(UNNotificationRequest(identifier: "cycle.screening", content: nudge, trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 10, minute: 0, weekday: 7), repeats: false)), withCompletionHandler: nil)
        }
    }

    /// Men's health: a monthly self-check on the 1st, a blood pressure nudge when
    /// the last reading is over a month old, and a weekend nudge when a screening
    /// is due. Like the women's ones, the text never says what it's about.
    static func scheduleMens() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["mens.selfCheck", "mens.bp", "mens.screening"])
        let person = UserProfile.current
        guard isOn(.mens), person.mensHealthEnabled else { return }
        func content(_ body: String) -> UNMutableNotificationContent {
            let content = UNMutableNotificationContent()
            content.title = "Veya Health"
            content.body = body
            content.sound = sound
            return content
        }
        if let age = person.age, (15...60).contains(age) {
            center.add(UNNotificationRequest(identifier: "mens.selfCheck", content: content("Your monthly check is due. Open the app when you have a moment."), trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(day: 1, hour: 19, minute: 0), repeats: true)), withCompletionHandler: nil)
        }
        let summary = MensCache.summary
        let calendar = Calendar.current
        let last = summary.latest?.day ?? .distantPast
        if let due = calendar.date(byAdding: .day, value: 30, to: last), let fire = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: max(due, calendar.date(byAdding: .day, value: 1, to: .now) ?? .now)) {
            center.add(UNNotificationRequest(identifier: "mens.bp", content: content("Time for a quick reading. Open Veya Health to log it."), trigger: UNCalendarNotificationTrigger(dateMatching: calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire), repeats: false)), withCompletionHandler: nil)
        }
        if MenScreening.applying(to: person).contains(where: { $0.due && $0.screening.id != "men-selfCheck" }) {
            center.add(UNNotificationRequest(identifier: "mens.screening", content: content("Something in Men's Health is due. Open the app when you have a moment."), trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 10, minute: 30, weekday: 7), repeats: false)), withCompletionHandler: nil)
        }
    }

    /// The morning summary: one repeating notification at the chosen time.
    static func scheduleMorning() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Kind.morning.prefix])
        guard isOn(.morning) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Your day in Veya Health"
        content.body = "See what's due today: doses, your workout, challenge logs and check-ins."
        content.sound = sound
        let minute = morningMinute
        let request = UNNotificationRequest(
            identifier: Kind.morning.prefix,
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: minute / 60, minute: minute % 60), repeats: true)
        )
        center.add(request, withCompletionHandler: nil)
    }
}
