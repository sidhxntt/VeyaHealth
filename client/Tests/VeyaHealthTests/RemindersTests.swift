import Foundation
import SwiftData
import Testing
@testable import VeyaHealth

/// Medicine reminders: the rolling window and its budget, matching logs to doses by slot (so editing a time keeps
/// today's log), duplicate logs from two phones, the actions on a reminder, and the medicine form's new pieces.
@MainActor
struct RemindersTests {
    // MARK: Helpers

    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer(for: Schema(ModelStore.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    /// 10 January 2026, 9:00 AM here: no clock change within the window in any zone.
    private static let now: Date = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 10, hour: 9))!
    /// Its day, as a key: what the day-taking calls (`isDue(on:)`, `log(at:on:)`, `mark(_:on:)`) are given.
    private static let today = Day.key(of: now)

    private func medicine(_ name: String = "Metformin", schedule: DoseSchedule = .threeTimes, times: [Int]? = nil,
                          reminders: Bool = true, startedDaysAgo: Int = 3) -> Medication {
        var draft = MedicationDraft()
        draft.name = name
        draft.form = .tablet
        draft.amount = 500
        draft.unit = "mg"
        draft.schedule = schedule
        draft.times = times ?? schedule.defaultTimes
        draft.food = .any
        draft.durationDays = 0
        draft.reminders = reminders
        let start = Calendar.current.date(byAdding: .day, value: -startedDaysAgo, to: Self.now)!
        let medication = Medication(draft: draft, addedAt: start)
        context.insert(medication)
        return medication
    }

    private func log(_ medication: Medication, slotID: String?, minute: Int, taken: Bool, at: Date? = nil, id: String? = nil) -> DoseLog {
        let log = DoseLog(day: Self.today, minute: minute, takenAt: taken ? (at ?? Self.now) : nil, skipped: !taken)
        log.slotID = slotID
        if let id { log.syncID = id }
        log.medication = medication
        context.insert(log)
        return log
    }

    // MARK: Budget and window

    @Test func budgetLeavesRoomForOtherKinds() {
        #expect(MedicationReminders.budget(otherPending: 0) == 58)
        #expect(MedicationReminders.budget(otherPending: 10) == 50)
        #expect(MedicationReminders.budget(otherPending: 60) == 12)
    }

    @Test func windowCoversTwoWeeksSoonestFirst() {
        let medication = medicine()
        let plan = MedicationReminders.plan([medication], now: Self.now, early: 0, budget: 58)
        // Today 2 PM and 8 PM, then 13 more days of three; nudges half an hour after each dose in the next 24 hours
        // (2:30 PM, 8:30 PM, and 8:30 AM tomorrow; this morning's 8:30 has passed).
        #expect(plan.filter { $0.kind == .dose }.count == 2 + 13 * 3)
        #expect(plan.filter { $0.kind == .late }.count == 3)
        #expect(plan.allSatisfy { $0.fire > Self.now })
        #expect(plan.map(\.fire) == plan.map(\.fire).sorted())
        #expect(plan.first?.minute == 14 * 60)
        #expect(!plan.contains { $0.kind == .paused })
        #expect(Set(plan.map(\.identifier)).count == plan.count)
    }

    @Test func fullWindowKeepsTheSoonestAndEndsWithANote() {
        let one = medicine("Metformin")
        let two = medicine("Atorvastatin", schedule: .once, times: [21 * 60])
        let plan = MedicationReminders.plan([one, two], now: Self.now, early: 0, budget: 10)
        #expect(plan.count == 10)
        #expect(plan.last?.kind == .paused)
        let all = MedicationReminders.plan([one, two], now: Self.now, early: 0, budget: 1000)
        // The nine kept are the nine soonest of everything.
        #expect(plan.dropLast().map(\.identifier) == all.prefix(9).map(\.identifier))
        // The note stands in for the first left out, at its time.
        #expect(plan.last?.fire == all[9].fire)
    }

    @Test func earlyRemindersAndNoneWhenOff() {
        let medication = medicine(times: [8 * 60, 14 * 60, 20 * 60])
        let plan = MedicationReminders.plan([medication], now: Self.now, early: 10, budget: 58)
        let first = plan.first { $0.kind == .dose }
        #expect(first?.title == "Metformin in 10 minutes")
        #expect(first.map { Calendar.current.component(.minute, from: $0.fire) } == 50)
        medication.remindersOn = false
        #expect(MedicationReminders.plan([medication], now: Self.now, early: 0, budget: 58).isEmpty)
    }

    @Test func loggedDoseHasNoReminder() throws {
        let medication = medicine()
        let afternoon = try #require(medication.slots.first { $0.minute == 14 * 60 })
        medication.mark(afternoon, on: Self.today, taken: true, at: Self.now, toggle: false, in: context)
        let today = MedicationReminders.dayCode(Self.today)
        let plan = MedicationReminders.plan([medication], now: Self.now, early: 0, budget: 58)
        #expect(!plan.contains { $0.day == today && $0.slotID == afternoon.id })
        #expect(plan.contains { $0.day == today && $0.minute == 20 * 60 })
    }

    @Test func stoppedMedicineHasNoRemindersButKeepsItsHistory() {
        let medication = medicine()
        _ = log(medication, slotID: "t480", minute: 480, taken: true)
        medication.archive(at: Self.now)
        #expect(!medication.isActive)
        #expect(!medication.remindersOn)
        #expect(!medication.isDue(on: Self.today))
        #expect(medication.isDue(on: Day.adding(-1, to: Self.today)))
        #expect(medication.logs.count == 1)
        medication.remindersOn = true
        #expect(MedicationReminders.plan([medication], now: Self.now, early: 0, budget: 58).isEmpty)
        medication.resume()
        #expect(medication.isActive)
        #expect(medication.remindersOn)
    }

    @Test func dayCodesRoundTrip() throws {
        let code = MedicationReminders.dayCode(Self.today)
        #expect(code == "20260110")
        let day = try #require(MedicationReminders.day(fromCode: code))
        #expect(day == Self.today)
        #expect(MedicationReminders.day(fromCode: "2026011") == nil)
    }

    // MARK: Slots

    @Test func newMedicinesGetStableSlotIDs() {
        #expect(Medication.newSlotIDs(for: [480, 1200]) == ["t480", "t1200"])
        #expect(Medication.newSlotIDs(for: [480, 480]) == ["t480", "t480-2"])
        let medication = medicine(times: [480, 840, 1200])
        #expect(medication.slotIDs == ["t480", "t840", "t1200"])
    }

    @Test func editedTimeKeepsTodaysLog() throws {
        let medication = medicine(times: [8 * 60, 20 * 60])
        let morning = try #require(medication.slots.first)
        medication.mark(morning, on: Self.today, taken: true, at: Self.now, toggle: false, in: context)
        // 8:00 AM becomes 9:00 AM after it was taken.
        medication.setSlots([(morning.id, 9 * 60), (medication.slotID(at: 1), 20 * 60)])
        #expect(medication.times == [9 * 60, 20 * 60])
        #expect(medication.log(at: 9 * 60, on: Self.today)?.takenAt != nil)
        #expect(medication.log(at: 20 * 60, on: Self.today) == nil)
        #expect(medication.times.filter { medication.log(at: $0, on: Self.today)?.takenAt != nil }.count == 1)
    }

    @Test func olderLogsMatchAfterTheFirstEdit() {
        let medication = medicine(times: [8 * 60, 20 * 60])
        // Saved before slots: no ids stored, a log with only its minute.
        medication.slotIDs = []
        _ = log(medication, slotID: nil, minute: 8 * 60, taken: true)
        #expect(medication.log(at: 8 * 60, on: Self.today) != nil)
        medication.setSlots(medication.slots.map { ($0.id, $0.minute == 8 * 60 ? 9 * 60 : $0.minute) })
        #expect(medication.slotIDs == ["t480", "t1200"])
        #expect(medication.log(at: 9 * 60, on: Self.today) != nil)
    }

    @Test func logMatchingRules() {
        let slot = DoseSlotTime(id: "t480", minute: 540)
        // By id.
        #expect(Medication.matches(logSlot: "t480", logMinute: 600, slot: slot, otherSlotIDs: ["t1200"]))
        #expect(!Medication.matches(logSlot: "t1200", logMinute: 540, slot: slot, otherSlotIDs: ["t1200"]))
        // No id: the minute it had when the id was made, or its time now.
        #expect(Medication.matches(logSlot: nil, logMinute: 480, slot: slot, otherSlotIDs: []))
        #expect(Medication.matches(logSlot: nil, logMinute: 540, slot: slot, otherSlotIDs: []))
        // Not when that minute names another dose.
        #expect(!Medication.matches(logSlot: nil, logMinute: 540, slot: slot, otherSlotIDs: ["t540"]))
        #expect(!Medication.matches(logSlot: nil, logMinute: 1200, slot: slot, otherSlotIDs: ["t1200"]))
    }

    @Test func newDoseNeverPicksUpARemovedDosesLogs() throws {
        let medication = medicine(schedule: .severalTimes)
        let removed = try #require(medication.slots.last)
        medication.mark(removed, on: Self.today, taken: true, at: Self.now, toggle: false, in: context)
        var kept: [(id: String?, minute: Int)] = medication.slots.dropLast().map { (id: $0.id, minute: $0.minute) }
        medication.setSlots(kept)
        kept.append((id: nil, minute: removed.minute))
        medication.setSlots(kept)
        #expect(medication.times.count == 4)
        #expect(medication.log(at: removed.minute, on: Self.today) == nil)
    }

    // MARK: Two phones

    @Test func sameDoseOnTwoPhonesKeepsOne() throws {
        let medication = medicine(times: [8 * 60, 20 * 60])
        let skipped = log(medication, slotID: "t480", minute: 480, taken: false, id: "a")
        let taken = log(medication, slotID: nil, minute: 480, taken: true, id: "b")
        #expect(Medication.preferred([skipped, taken]) === taken)
        #expect(medication.log(at: 480, on: Self.today) === taken)
        try context.save()
        #expect(Medication.removeDuplicateLogs(in: context) == 1)
        try context.save()
        #expect(medication.logs.count == 1)
        #expect(Medication.removeDuplicateLogs(in: context) == 0)
    }

    @Test func preferredIsTheSameEverywhere() {
        let early = Date(timeIntervalSince1970: 100), late = Date(timeIntervalSince1970: 200)
        #expect(Medication.comesFirst((early, "z"), (late, "a")))
        #expect(Medication.comesFirst((late, "z"), (nil, "a")))
        #expect(Medication.comesFirst((nil, "a"), (nil, "b")))
        #expect(!Medication.comesFirst((nil, "b"), (nil, "a")))
    }

    @Test func tappingTwiceClearsButActionsDont() throws {
        let medication = medicine(times: [8 * 60])
        let slot = try #require(medication.slots.first)
        #expect(medication.mark(slot, on: Self.today, taken: true, toggle: true, in: context) != nil)
        #expect(medication.mark(slot, on: Self.today, taken: true, toggle: true, in: context) == nil)
        #expect(medication.log(for: slot, on: Self.today) == nil)
        medication.mark(slot, on: Self.today, taken: true, toggle: false, in: context)
        #expect(medication.mark(slot, on: Self.today, taken: true, toggle: false, in: context) != nil)
        #expect(medication.logs(for: slot, on: Self.today).count == 1)
    }

    // MARK: Actions on the notification

    @Test func actionsAreReadOffTheNotification() {
        let info: [AnyHashable: Any] = ["medication": "m1", "slot": "t480", "day": "20260110", "minute": 480]
        #expect(DoseAction(actionIdentifier: MedicationReminders.takeAction, userInfo: info)?.kind == .taken)
        #expect(DoseAction(actionIdentifier: MedicationReminders.skipAction, userInfo: info)?.kind == .skipped)
        #expect(DoseAction(actionIdentifier: MedicationReminders.snoozeAction, userInfo: info)?.kind == .snooze)
        #expect(DoseAction(actionIdentifier: "com.apple.UNNotificationDefaultActionIdentifier", userInfo: info) == nil)
        #expect(DoseAction(actionIdentifier: MedicationReminders.takeAction, userInfo: ["route": "x"]) == nil)
        let target = DoseAction.Target(info)
        #expect(target == DoseAction.Target(medicationID: "m1", slotID: "t480", day: "20260110", minute: 480))
        #expect(target.map { DoseAction.Target($0.userInfo) } == target)
    }

    @Test func takenFromTheNotificationLogsTheDose() async throws {
        let medication = medicine(times: [8 * 60, 20 * 60])
        try context.save()
        let info: [AnyHashable: Any] = ["medication": medication.syncID, "slot": "t480", "day": MedicationReminders.dayCode(Self.today), "minute": 480]
        let taken = try #require(DoseAction(actionIdentifier: MedicationReminders.takeAction, userInfo: info))
        await MedicationReminders.respond(taken, in: context)
        let log = try #require(medication.log(at: 480, on: Self.today))
        #expect(log.takenAt != nil)
        #expect(log.slotID == "t480")
        // Taken again (a second tap, or the other phone's) doesn't undo it.
        await MedicationReminders.respond(taken, in: context)
        #expect(medication.log(at: 480, on: Self.today)?.takenAt != nil)
        #expect(medication.logs.count == 1)

        let skip = try #require(DoseAction(actionIdentifier: MedicationReminders.skipAction,
                                           userInfo: info.merging(["slot": "t1200", "minute": 1200]) { $1 }))
        await MedicationReminders.respond(skip, in: context)
        #expect(medication.log(at: 1200, on: Self.today)?.skipped == true)
    }

    /// Taken while the app is closed (sync not running): the dose log is journaled stamped with the tap, not the
    /// last sync, so an older change from another phone can't beat it.
    @Test func takenFromTheNotificationIsJournaledAtTheTap() async throws {
        let medication = medicine(times: [8 * 60, 20 * 60])
        try context.save()
        let info: [AnyHashable: Any] = ["medication": medication.syncID, "slot": "t480", "day": MedicationReminders.dayCode(Self.today), "minute": 480]
        let taken = try #require(DoseAction(actionIdentifier: MedicationReminders.takeAction, userInfo: info))
        let changes = try #require(await MedicationReminders.respond(taken, in: context))
        let log = try #require(medication.log(at: 480, on: Self.today))
        let key = SyncEngine.key(.doseLog, log.syncID)
        #expect(changes.saved[key] != nil)

        let tapped = Date(timeIntervalSince1970: 1_800_000_000)
        var journal = SyncJournal()
        journal.record(changes, at: tapped, sent: [:])
        #expect(journal.entry(key) == SyncJournal.Entry(changedAt: tapped))
        // Already what the server has: nothing to send.
        var caughtUp = SyncJournal()
        caughtUp.record(changes, at: tapped, sent: changes.saved)
        #expect(caughtUp.isEmpty)
        // Taken again changes nothing, so nothing new is journaled.
        #expect(await MedicationReminders.respond(taken, in: context)?.saved[key] == nil)
    }

    @Test func savesWithUnreadableChangesCount() {
        #expect(MedicationReminders.touchesMedicines(nil))
        #expect(MedicationReminders.touchesMedicines(["other": 1]))
    }

    // MARK: The form

    @Test func everyFewHoursTimes() {
        #expect(DoseSchedule.times(every: 6, from: 6 * 60) == [0, 360, 720, 1080])
        #expect(DoseSchedule.times(every: 8, from: 8 * 60) == [0, 480, 960])
        #expect(DoseSchedule.times(every: 12, from: 9 * 60) == [540, 1260])
        #expect(DoseSchedule.severalTimes.defaultTimes.count == 4)
    }

    @Test func oddStrengthsCanBeTypedAndRead() {
        #expect(AmountField.parse("2.5") == 2.5)
        #expect(AmountField.parse("12,5") == 12.5)
        #expect(AmountField.parse("81") == 81)
        #expect(AmountField.parse("0") == nil)
        #expect(AmountField.parse("abc") == nil)
        #expect(AmountField.format(2.5) == "2.5")
        #expect(AmountField.format(81) == "81")
        #expect(MedicationText.dose(amount: 2.5, unit: "mg", form: .tablet).hasPrefix("2.5 mg"))
        #expect(MedicationText.dose(amount: 12.5, unit: "mcg", form: .tablet).hasPrefix("12.5 mcg"))
        #expect(MedicationText.dose(amount: 0.25, unit: "mg", form: .tablet).hasPrefix("0.25 mg"))
        if case let .number(range, _, _) = MedicineForm.amountInput(for: "mg") { #expect(range.contains(2.5) && range.contains(81)) }
        if case let .number(range, _, _) = MedicineForm.amountInput(for: "mcg") { #expect(range.contains(12.5)) }
    }

    @Test func asNeededDailyLimit() {
        let medication = medicine("Paracetamol", schedule: .asNeeded)
        medication.maxPerDay = 2
        #expect(!medication.reachedMaximum(on: Self.today))
        _ = log(medication, slotID: nil, minute: 600, taken: true)
        _ = log(medication, slotID: nil, minute: 700, taken: true)
        #expect(medication.reachedMaximum(on: Self.today))
        medication.maxPerDay = 0
        #expect(!medication.reachedMaximum(on: Self.today))
    }

    @Test func duplicateNames() {
        #expect(Medication.namesMatch("Vitamin D", "vitamin  d3"))
        #expect(Medication.namesMatch(" Metformin ", "METFORMIN"))
        #expect(!Medication.namesMatch("Metformin", "Amlodipine"))
        #expect(!Medication.namesMatch("Ab", "Abacavir"))
        let existing = medicine("Metformin")
        #expect(Medication.duplicate(of: "metformin", among: [existing]) === existing)
        existing.archive(at: .now)
        #expect(Medication.duplicate(of: "metformin", among: [existing]) == nil)
    }

    @Test func challengesShareAFewNotificationPlaces() {
        // A week ahead for one or two; fewer days each as more run, never past `sharedPlaces` together.
        #expect(ChallengeReminders.days(active: 1) == 7)
        #expect(ChallengeReminders.days(active: 2) == 7)
        #expect(ChallengeReminders.days(active: 5) == 2)
        #expect(ChallengeReminders.days(active: 20) == 1)
        for active in 1...14 { #expect(ChallengeReminders.days(active: active) * active <= ChallengeReminders.sharedPlaces) }
    }
}
