import Foundation
import SwiftData
import UserNotifications

/// Local notifications for dose times. Rebuilt from scratch whenever medicines
/// change or the list opens, covering the next 14 days (iOS keeps at most 64
/// pending, so this stays under 60; challenges add one each).
@MainActor
enum MedicationReminders {
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func reschedule(in context: ModelContext) {
        let medications = (try? context.fetch(FetchDescriptor<Medication>())) ?? []
        reschedule(medications)
    }

    static func reschedule(_ medications: [Medication]) {
        let center = UNUserNotificationCenter.current()
        // Only clear what this scheduled last time: challenge check-ins share the centre.
        let defaults = UserDefaults.standard
        center.removePendingNotificationRequests(withIdentifiers: defaults.stringArray(forKey: scheduledKey) ?? [])
        var scheduled: [String] = []
        // Turned off in Profile › Notifications.
        guard NotificationPrefs.isOn(.medicines) else {
            defaults.set(scheduled, forKey: scheduledKey)
            return
        }
        let early = NotificationPrefs.medicineEarly

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var upcoming: [(date: Date, medication: Medication, minute: Int)] = []
        for medication in medications where medication.remindersOn && medication.schedule != .asNeeded {
            for offset in 0..<14 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: today), medication.isDue(on: day) else { continue }
                for minute in medication.times {
                    guard let fire = calendar.date(byAdding: .minute, value: minute - early, to: day), fire > .now else { continue }
                    upcoming.append((fire, medication, minute))
                }
            }
        }

        // iOS keeps 64 pending; leave room for challenges, checks and the morning summary.
        for item in upcoming.sorted(by: { $0.date < $1.date }).prefix(44) {
            let content = UNMutableNotificationContent()
            content.title = early > 0 ? "\(item.medication.name) in \(early) minutes" : "Time for \(item.medication.name)"
            content.body = [item.medication.doseText, item.medication.food == .any ? nil : item.medication.food.title]
                .compactMap { $0 }
                .joined(separator: " · ")
            content.sound = NotificationPrefs.sound
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: item.date)
            let request = UNNotificationRequest(
                identifier: "med.\(item.medication.reminderID).\(Int(item.date.timeIntervalSince1970))",
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            )
            center.add(request, withCompletionHandler: nil)
            scheduled.append(request.identifier)
        }
        defaults.set(scheduled, forKey: scheduledKey)
    }

    private static let scheduledKey = "medicationReminderIDs"
}
