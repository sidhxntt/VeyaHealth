import BackgroundTasks
import Foundation
import SwiftData
import UIKit
import UserNotifications

/// One reminder the phone will show: a dose (its time, or a few minutes before), a nudge half an hour after a
/// dose that hasn't been logged, a "remind me in 10 minutes", or the note that reminders need the app opened.
struct PlannedReminder: Equatable, Sendable {
    enum Kind: String, Sendable { case dose, late, snooze, paused }

    let kind: Kind
    let fire: Date
    /// The medicine's `syncID`, its `reminderID`, the dose's slot id, its time and its day ("20261205").
    let medicationID: String
    let reminderID: String
    let slotID: String
    let minute: Int
    let day: String
    let title: String
    let body: String

    var identifier: String { MedicationReminders.identifier(kind, reminderID: reminderID, slotID: slotID, day: day) }
}

/// Medicine reminders: local notifications for dose times, kept topped up as a rolling window.
///
/// iOS keeps at most 64 pending notifications for the whole app, so only the soonest reminders fit: every
/// medicine's next doses for up to 14 days, within what the other kinds (challenges, checks, cycle…) leave free.
/// The window is rebuilt whenever it might have moved: on every launch and return to the app (`refreshAll`,
/// from ContentView), whenever a medicine or dose log is saved on this phone or arrives from another (`watch`),
/// and in the background every few hours (`registerBackgroundRefresh`), so reminders keep coming even when the
/// app isn't opened for days. If the window still runs out, its last place is a note at the next dose's time
/// asking to open the app.
///
/// A logged dose (here, from the notification, or on another phone after the next pull) has no reminder: its
/// pending ones are cancelled and a delivered one leaves Notification Centre. Reminders show while the app is
/// open too (PushNotifications), are time-sensitive so they get through a Focus, and offer Taken, Skip and
/// "Remind me in 10 minutes" without opening the app (`respond`). Dose times are by the clock on each date
/// (`Day.time`), so the days the clocks change still ring on time.
@MainActor
enum MedicationReminders {
    // MARK: Identifiers

    nonisolated static let prefix = "med."
    nonisolated static let snoozePrefix = "med.snooze."
    nonisolated static let category = "med.dose"
    nonisolated static let takeAction = "med.take"
    nonisolated static let skipAction = "med.skip"
    nonisolated static let snoozeAction = "med.snooze"
    /// The background refresh (Info.plist › BGTaskSchedulerPermittedIdentifiers, in project.yml).
    nonisolated static let backgroundTaskID = "in.veyastudio.veyahealth.reminders"

    static let horizonDays = 14
    static let lateMinutes = 30
    static let snoozeMinutes = 10
    /// What older versions kept: the identifiers they scheduled. All start with "med.", so the first refresh
    /// clears them anyway.
    private static let legacyKey = "medicationReminderIDs"

    nonisolated static func identifier(_ kind: PlannedReminder.Kind, reminderID: String, slotID: String, day: String) -> String {
        switch kind {
        case .dose: "med.\(reminderID).\(slotID).\(day)"
        case .late: "med.late.\(reminderID).\(slotID).\(day)"
        case .snooze: "\(snoozePrefix)\(reminderID).\(slotID).\(day)"
        case .paused: "med.paused"
        }
    }

    /// A day as the reminders name it, "20261205": the calendar date of the day key (see `Day`).
    static func dayCode(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = Day.components(Day.key(for: date, calendar: calendar))
        return String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func day(fromCode code: String) -> Date? {
        guard code.count == 8, let number = Int(code) else { return nil }
        return Day.key(year: number / 10000, month: number / 100 % 100, day: number % 100)
    }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    // MARK: Planning

    /// How many medicine reminders fit: iOS's 64, less what's pending for other kinds and a few spare for the
    /// ones scheduled after this (a check alert, a follow-up). Never fewer than 12: past 64, iOS keeps the
    /// soonest, and doses usually are.
    static func budget(otherPending: Int) -> Int {
        min(58, max(12, 64 - otherPending - 4))
    }

    /// The reminders to schedule, soonest first, at most `budget`: for each medicine with reminders on, every
    /// dose not yet logged over the next `horizonDays`, and a nudge `lateMinutes` after each dose in the next
    /// 24 hours. When they don't all fit, the last place goes to a note at the time of the first left out.
    static func plan(_ medications: [Medication], now: Date, early: Int, budget: Int, calendar: Calendar = .current) -> [PlannedReminder] {
        var upcoming: [PlannedReminder] = []
        let today = Day.key(for: now, calendar: calendar)
        for medication in medications where medication.remindersOn && medication.schedule != .asNeeded {
            let slots = medication.slots
            let reminderID = medication.reminderID.uuidString
            let food = medication.food == .any ? nil : medication.food.title
            let details = [medication.doseText, food].compactMap { $0 }.joined(separator: " · ")
            for offset in 0..<horizonDays {
                let day = Day.adding(offset, to: today)
                guard medication.isDue(on: day) else { continue }
                let code = dayCode(day, calendar: calendar)
                for slot in slots where medication.log(for: slot, on: day) == nil {
                    let due = Day.time(slot.minute, on: day, calendar: calendar)
                    func reminder(_ kind: PlannedReminder.Kind, at fire: Date, _ title: String, _ body: String) -> PlannedReminder {
                        PlannedReminder(kind: kind, fire: fire, medicationID: medication.syncID, reminderID: reminderID, slotID: slot.id,
                                        minute: slot.minute, day: code, title: title, body: body)
                    }
                    let fire = due.addingTimeInterval(TimeInterval(-early * 60))
                    if fire > now {
                        upcoming.append(reminder(.dose, at: fire, early > 0 ? "\(medication.name) in \(early) minutes" : "Time for \(medication.name)", details))
                    }
                    let late = due.addingTimeInterval(TimeInterval(lateMinutes * 60))
                    if late > now, late.timeIntervalSince(now) <= 24 * 3600 {
                        upcoming.append(reminder(.late, at: late, "Did you take \(medication.name)?",
                                                 "It was due at \(MedicationText.time(slot.minute)). Log it so your doses stay right."))
                    }
                }
            }
        }
        upcoming.sort { ($0.fire, $0.identifier) < ($1.fire, $1.identifier) }
        guard upcoming.count > budget else { return upcoming }
        var kept = Array(upcoming.prefix(max(budget - 1, 0)))
        let first = upcoming[kept.count]
        kept.append(PlannedReminder(kind: .paused, fire: first.fire, medicationID: "", reminderID: "", slotID: "", minute: first.minute,
                                    day: first.day, title: "Medicine reminder",
                                    body: "Open Veya Health to see your next dose and keep your reminders coming."))
        return kept
    }

    // MARK: Refreshing

    private static var running = false
    private static var again = false
    /// Bumped by `stop` (sign-out): a refresh already under way schedules nothing after it.
    private static var generation = 0
    /// The store the reminders were last built from: where notification actions and the background refresh
    /// read and write. Before any (the app started in the background), `ModelStore.shared` (Services/SharedStore.swift).
    private(set) static var container: ModelContainer?
    private static var observers: [NSObjectProtocol] = []
    private static var pendingRefresh: Task<Void, Never>?

    /// Rebuilds the window from what's in `context`. Safe to call as often as you like (every launch and
    /// return to the app): a call while one is running makes it run once more, never two at once.
    static func refreshAll(in context: ModelContext) async {
        container = context.container
        if running {
            again = true
            return
        }
        running = true
        defer { running = false }
        repeat {
            again = false
            await refreshOnce(in: context)
        } while again
    }

    /// For callers that can't wait.
    static func reschedule(in context: ModelContext) {
        Task { await refreshAll(in: context) }
    }

    private static func refreshOnce(in context: ModelContext) async {
        let started = generation
        registerCategories()
        // Two phones that logged the same dose offline: one log stays (see Medication.removeDuplicateLogs).
        if Medication.removeDuplicateLogs(in: context) > 0 { try? context.save() }

        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let delivered = await center.deliveredNotifications()
        // Signed out meanwhile: everything is already cleared.
        guard started == generation else { return }

        let medications = (try? context.fetch(FetchDescriptor<Medication>())) ?? []
        let mine = pending.filter { $0.identifier.hasPrefix(prefix) }
        // A "remind me in 10 minutes" stays until its dose is logged.
        let snoozes = mine.filter { $0.identifier.hasPrefix(snoozePrefix) && !isSettled($0.content.userInfo, among: medications) }
        let keep = Set(snoozes.map(\.identifier))
        center.removePendingNotificationRequests(withIdentifiers: mine.map(\.identifier).filter { !keep.contains($0) })
        // Reminders for doses logged since (here, or on another phone and pulled) leave Notification Centre.
        let done = delivered.map(\.request).filter { $0.identifier.hasPrefix(prefix) && isSettled($0.content.userInfo, among: medications) }
        if !done.isEmpty { center.removeDeliveredNotifications(withIdentifiers: done.map(\.identifier)) }
        if UserDefaults.standard.object(forKey: legacyKey) != nil { UserDefaults.standard.removeObject(forKey: legacyKey) }

        // Turned off in Profile › Notifications.
        guard NotificationPrefs.isOn(.medicines) else { return }
        let room = budget(otherPending: pending.count - mine.count) - snoozes.count
        for item in plan(medications, now: .now, early: NotificationPrefs.medicineEarly, budget: room) {
            center.add(request(for: item), withCompletionHandler: nil)
        }
        scheduleBackgroundRefresh()
    }

    /// Whether a reminder's dose no longer needs it: logged, or its medicine or dose is gone or stopped. The
    /// note about opening the app never is.
    private static func isSettled(_ info: [AnyHashable: Any], among medications: [Medication]) -> Bool {
        guard let dose = DoseAction.Target(info) else { return false }
        guard let medication = medications.first(where: { $0.syncID == dose.medicationID }), medication.isActive,
              let slot = medication.slot(id: dose.slotID), let day = day(fromCode: dose.day)
        else { return true }
        return medication.log(for: slot, on: day) != nil
    }

    private static func request(for item: PlannedReminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = item.body
        content.sound = NotificationPrefs.sound
        content.threadIdentifier = "medicines"
        if item.kind == .paused {
            content.interruptionLevel = .active
        } else {
            // Through a Focus: a missed dose matters more than most notifications (the time-sensitive
            // entitlement; without it iOS shows these as ordinary ones).
            content.interruptionLevel = .timeSensitive
            content.categoryIdentifier = category
            content.userInfo = DoseAction.Target(medicationID: item.medicationID, slotID: item.slotID, day: item.day, minute: item.minute).userInfo
        }
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: item.fire)
        return UNNotificationRequest(identifier: item.identifier, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }

    /// Cancels a dose's reminders straight after it's logged in the app (the save also triggers a refresh).
    static func doseLogged(_ medication: Medication, slot: DoseSlotTime, on date: Date) {
        let ids = [PlannedReminder.Kind.dose, .late, .snooze].map {
            identifier($0, reminderID: medication.reminderID.uuidString, slotID: slot.id, day: dayCode(date))
        }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Sign-out: nothing is scheduled from here on, and no background refresh. (`LocalNotifications.removeAll`
    /// clears what's already scheduled and delivered.)
    static func stop() {
        generation += 1
        pendingRefresh?.cancel()
        pendingRefresh = nil
        container = nil
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: backgroundTaskID)
    }

    // MARK: Watching saves

    /// Refreshes after any save that touches a medicine or a dose log: a dose logged anywhere in the app, a
    /// medicine edited, or a pull bringing changes from another phone. Called once at launch.
    /// Also after the time zone or the clock changes (a flight, a clock change, the date set by hand): dose
    /// times are clock times on each date (`Day.time`), so the window is rebuilt for the new clock.
    static func watch() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { note in
            let relevant = touchesMedicines(note.userInfo)
            let saved = (note.object as? ModelContext)?.container
            MainActor.assumeIsolated {
                guard relevant, let target = saved ?? container else { return }
                refreshSoon(target)
            }
        })
        for name in [Notification.Name.NSSystemTimeZoneDidChange, UIApplication.significantTimeChangeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    refreshSoon(container ?? ModelStore.shared)
                }
            })
        }
    }

    /// Whether a save's changes include a medicine or a dose log. A save whose changes can't be read counts.
    nonisolated static func touchesMedicines(_ info: [AnyHashable: Any]?) -> Bool {
        let lists = (info ?? [:]).values.compactMap { $0 as? [PersistentIdentifier] }
        guard !lists.isEmpty else { return true }
        let names: Set<String> = [String(describing: Medication.self), String(describing: DoseLog.self)]
        return lists.joined().contains { names.contains($0.entityName) }
    }

    /// One refresh a moment after a burst of saves.
    private static func refreshSoon(_ target: ModelContainer) {
        pendingRefresh?.cancel()
        pendingRefresh = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await refreshAll(in: target.mainContext)
        }
    }

    // MARK: Background refresh

    /// Registers the background refresh. Must run before the app finishes launching (AppDelegate).
    static func registerBackgroundRefresh() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: backgroundTaskID, using: .main) { task in
            MainActor.assumeIsolated { runBackgroundRefresh(task) }
        }
    }

    /// Asks iOS to wake the app in a few hours to top up the window. iOS decides when (more often for apps
    /// people use), so this is on top of refreshing at every launch, never instead.
    static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: backgroundTaskID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3600)
        // Fails on the simulator and when Background App Refresh is off; launches still refresh.
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func runBackgroundRefresh(_ task: BGTask) {
        scheduleBackgroundRefresh()
        let store = container ?? ModelStore.shared
        let work = Task { @MainActor in
            await refreshAll(in: store.mainContext)
            // Checks too, so an alert doesn't wait for the app to be opened (Apple Health is read if it's due).
            await CheckEngine.runInBackground(container: store)
        }
        task.expirationHandler = { work.cancel() }
        Task { @MainActor in
            await work.value
            task.setTaskCompleted(success: !work.isCancelled)
        }
    }

    // MARK: Actions on the notification

    /// Taken, Skip and "Remind me in 10 minutes" on a dose reminder. With the app lock on, Taken and Skip ask
    /// to unlock the phone first.
    static func registerCategories() {
        let unlock: UNNotificationActionOptions = AppLock.isOn ? [.authenticationRequired] : []
        let dose = UNNotificationCategory(
            identifier: category,
            actions: [
                UNNotificationAction(identifier: takeAction, title: "Taken", options: unlock, icon: UNNotificationActionIcon(systemImageName: "checkmark.circle")),
                UNNotificationAction(identifier: skipAction, title: "Skip", options: unlock, icon: UNNotificationActionIcon(systemImageName: "forward.end")),
                UNNotificationAction(identifier: snoozeAction, title: "Remind me in \(snoozeMinutes) minutes", options: [],
                                     icon: UNNotificationActionIcon(systemImageName: "clock")),
            ],
            intentIdentifiers: [],
            options: []
        )
        UNUserNotificationCenter.current().setNotificationCategories([dose])
    }

    /// Does what was chosen on a dose reminder without opening the app: logs the dose taken or skipped (through
    /// the app's store, so it syncs like any other log) and clears its reminders, or reminds again in 10
    /// minutes. Returns once it's saved.
    static func respond(_ action: DoseAction) async {
        await respond(action, in: (container ?? ModelStore.shared).mainContext)
    }

    static func respond(_ action: DoseAction, in context: ModelContext) async {
        let target = action.target
        guard let day = day(fromCode: target.day) else { return }
        var descriptor = FetchDescriptor<Medication>(predicate: Medication.matching(target.medicationID))
        descriptor.fetchLimit = 1
        guard let medication = try? context.fetch(descriptor).first else { return }
        let slot = medication.slot(id: target.slotID) ?? DoseSlotTime(id: target.slotID, minute: target.minute)
        switch action.kind {
        case .taken, .skipped:
            medication.mark(slot, on: day, taken: action.kind == .taken, toggle: false, in: context)
            try? context.save()
            doseLogged(medication, slot: slot, on: day)
        case .snooze:
            let content = UNMutableNotificationContent()
            content.title = "Time for \(medication.name)"
            content.body = [medication.doseText, medication.food == .any ? nil : medication.food.title].compactMap { $0 }.joined(separator: " · ")
            content.sound = NotificationPrefs.sound
            content.threadIdentifier = "medicines"
            content.interruptionLevel = .timeSensitive
            content.categoryIdentifier = category
            content.userInfo = target.userInfo
            let id = identifier(.snooze, reminderID: medication.reminderID.uuidString, slotID: slot.id, day: target.day)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(snoozeMinutes * 60), repeats: false)
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    // MARK: Is it working?

    /// Why reminders might not arrive, for the warning on Your Medications.
    enum Status: Equatable {
        case ok
        /// iOS hasn't asked yet.
        case notAsked
        /// Refused, or turned off for Veya Health in iOS Settings.
        case denied
        /// Medicine reminders are off in Profile › Notifications.
        case turnedOff
        /// Allowed, but a Focus can hold them back.
        case focusBlocks
    }

    static func status() async -> Status {
        guard NotificationPrefs.isOn(.medicines) else { return .turnedOff }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notAsked
        case .denied: return .denied
        default: break
        }
        if settings.alertSetting == .disabled && settings.lockScreenSetting == .disabled && settings.notificationCenterSetting == .disabled {
            return .denied
        }
        return settings.timeSensitiveSetting == .disabled ? .focusBlocks : .ok
    }
}

/// What was chosen on a dose reminder, read off the notification so it can cross to the main actor.
struct DoseAction: Sendable {
    enum Kind: Sendable { case taken, skipped, snooze }

    /// Which dose a reminder is for, kept in its `userInfo`.
    struct Target: Sendable, Equatable {
        let medicationID: String
        let slotID: String
        let day: String
        let minute: Int

        init(medicationID: String, slotID: String, day: String, minute: Int) {
            self.medicationID = medicationID
            self.slotID = slotID
            self.day = day
            self.minute = minute
        }

        init?(_ info: [AnyHashable: Any]) {
            guard let medication = info["medication"] as? String, let slot = info["slot"] as? String, let day = info["day"] as? String
            else { return nil }
            self.init(medicationID: medication, slotID: slot, day: day, minute: (info["minute"] as? NSNumber)?.intValue ?? 0)
        }

        var userInfo: [String: Any] { ["medication": medicationID, "slot": slotID, "day": day, "minute": minute] }
    }

    let kind: Kind
    let target: Target

    /// nil for anything but the three dose actions (a tap, a dismissal, another kind of notification).
    init?(actionIdentifier: String, userInfo: [AnyHashable: Any]) {
        switch actionIdentifier {
        case MedicationReminders.takeAction: kind = .taken
        case MedicationReminders.skipAction: kind = .skipped
        case MedicationReminders.snoozeAction: kind = .snooze
        default: return nil
        }
        guard let target = Target(userInfo) else { return nil }
        self.target = target
    }
}

/// Every local notification at once.
@MainActor
enum LocalNotifications {
    /// Sign-out and account deletion: removes every scheduled and delivered local notification (medicines,
    /// challenges, checks, cycle, men's health, the morning summary), so nothing about the person shows on a
    /// signed-out phone, and stops the reminder refresh.
    static func removeAll() {
        MedicationReminders.stop()
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        center.setBadgeCount(0)
        UserDefaults.standard.removeObject(forKey: "medicationReminderIDs")
    }
}
