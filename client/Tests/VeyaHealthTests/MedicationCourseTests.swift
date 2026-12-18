import Foundation
import SwiftData
import Testing
@testable import VeyaHealth

/// A course of a set number of days holds its full days × doses a day, counted from the first dose still ahead
/// when it was added, and "Stop taking" then "Take it again" carries the same course on.
@MainActor
struct MedicationCourseTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer(for: Schema(ModelStore.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    /// 10 January 2026: no clock change within the course in any zone.
    private static let startDay = Day.key(year: 2026, month: 1, day: 10)

    private static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Day.time(hour * 60 + minute, on: Day.adding(day, to: startDay))
    }

    /// 5 days, 8 AM, 2 PM and 8 PM, added at `added`.
    /// Added at the instant `added`, or (with `startDay`) on a whole day key.
    private func course(added: Date? = nil, startDay: Date? = nil, days: Int = 5) -> Medication {
        var draft = MedicationDraft()
        draft.name = "Amoxicillin"
        draft.form = .capsule
        draft.amount = 500
        draft.unit = "mg"
        draft.schedule = .threeTimes
        draft.times = DoseSchedule.threeTimes.defaultTimes
        draft.food = .any
        draft.durationDays = days
        draft.reminders = true
        let medication = startDay.map { Medication(draft: draft, startDate: $0) } ?? Medication(draft: draft, addedAt: added ?? .now)
        context.insert(medication)
        return medication
    }

    /// Every dose due from the start day on, as (day offset, minute).
    private func dueDoses(_ medication: Medication) -> [(Int, Int)] {
        (0..<30).flatMap { offset in
            medication.dueTimes(on: Day.adding(offset, to: Self.startDay)).map { (offset, $0) }
        }
    }

    @Test func addedAtThreeGivesFifteenDoses() {
        let medication = course(added: Self.at(0, 15))
        let doses = dueDoses(medication)
        #expect(doses.count == 15)
        // Day one: the morning and 2 PM doses had passed when it was added, so they aren't due (or missed).
        #expect(!medication.isDue(at: 8 * 60, on: Self.startDay))
        #expect(!medication.isDue(at: 14 * 60, on: Self.startDay))
        #expect(medication.dueTimes(on: Self.startDay) == [20 * 60])
        // The two it starts without come at the end: 8 AM and 2 PM on day six.
        let last = Day.adding(5, to: Self.startDay)
        #expect(medication.dueTimes(on: last) == [8 * 60, 14 * 60])
        #expect(medication.courseLastDay == last)
        // Reminders follow the same doses.
        let plan = MedicationReminders.plan([medication], now: Self.at(0, 15), early: 0, budget: 1000)
        #expect(plan.filter { $0.kind == .dose }.count == 15)
    }

    @Test func addedAfterEightStartsTomorrow() {
        let medication = course(added: Self.at(0, 21))
        #expect(dueDoses(medication).count == 15)
        #expect(!medication.isDue(on: Self.startDay))
        #expect(medication.dueTimes(on: Day.adding(5, to: Self.startDay)) == [8 * 60, 14 * 60, 20 * 60])
    }

    @Test func addedInTheMorningOrOnADayKeyIsUnchanged() {
        let early = course(added: Self.at(0, 7))
        #expect(dueDoses(early).count == 15)
        #expect(early.courseLastDay == Day.adding(4, to: Self.startDay))
        let key = course(startDay: Self.startDay)
        #expect(key.startMinute == 0)
        #expect(dueDoses(key).count == 15)
    }

    @Test func stopThenResumeKeepsTheEnd() {
        let medication = course(added: Self.at(0, 15))
        let end = medication.courseLastDay
        medication.archive(at: Self.at(2, 9))
        #expect(medication.durationDays < 5)
        medication.resume(at: Self.at(2, 10))
        // Still a course, never ongoing, ending when it did: no dose fell in the hour it was stopped.
        #expect(medication.archivedAt == nil)
        #expect(medication.durationDays > 0)
        #expect(medication.courseLastDay == end)
        #expect(dueDoses(medication).count == 15)
        #expect(medication.remindersOn)
    }

    @Test func dosesMissedWhileStoppedComeAtTheEnd() {
        let medication = course(added: Self.at(0, 15))
        medication.archive(at: Self.at(2, 9))
        // A day later: 2 PM, 8 PM and 8 AM weren't due, and the course runs a day longer for them.
        medication.resume(at: Self.at(3, 9))
        #expect(!medication.isDue(at: 14 * 60, on: Day.adding(2, to: Self.startDay)))
        #expect(!medication.isDue(at: 8 * 60, on: Day.adding(3, to: Self.startDay)))
        #expect(medication.isDue(at: 8 * 60, on: Day.adding(2, to: Self.startDay)))
        #expect(dueDoses(medication).count == 15)
        #expect(medication.courseLastDay == Day.adding(6, to: Self.startDay))
        #expect(medication.dueTimes(on: Day.adding(6, to: Self.startDay)) == [8 * 60, 14 * 60])
        let plan = MedicationReminders.plan([medication], now: Self.at(3, 9), early: 0, budget: 1000)
        #expect(plan.filter { $0.kind == .dose }.count == 10)
    }

    @Test func ongoingStaysOngoingAndAFinishedCourseRunsAgain() {
        let ongoing = course(added: Self.at(0, 15), days: 0)
        ongoing.archive(at: Self.at(2, 9))
        ongoing.resume(at: Self.at(4, 9))
        #expect(ongoing.durationDays == 0)
        #expect(!ongoing.isDue(on: Day.adding(3, to: Self.startDay)))
        #expect(ongoing.isDue(on: Day.adding(5, to: Self.startDay)))

        let finished = course(added: Self.at(0, 15))
        finished.resume(at: Self.at(10, 9))
        let again = dueDoses(finished).filter { $0.0 >= 10 }
        #expect(again.count == 15)
        #expect(!finished.isDue(on: Day.adding(8, to: Self.startDay)))
    }

    @Test func courseFieldsSync() {
        let medication = course(added: Self.at(0, 15))
        medication.archive(at: Self.at(2, 9))
        medication.resume(at: Self.at(3, 9))
        let copy = course(startDay: Self.startDay)
        copy.applySyncExtras(Payload(raw: SyncRecords.payload(medication)))
        copy.durationDays = medication.durationDays
        #expect(copy.startMinute == medication.startMinute)
        #expect(copy.endMinute == medication.endMinute)
        #expect(copy.pausedFrom == medication.pausedFrom)
        #expect(copy.pausedUntil == medication.pausedUntil)
        #expect(dueDoses(copy).map { $0.0 * 1440 + $0.1 } == dueDoses(medication).map { $0.0 * 1440 + $0.1 })
        // A payload from an older version, without them, keeps what's there.
        copy.applySyncExtras(Payload(raw: ["slotIDs": copy.slotIDs]))
        #expect(copy.startMinute == medication.startMinute)
    }

    /// Stopped on day 1 at 9 and taken again a day later, then the same on day 4.
    private func twiceStopped() -> Medication {
        let medication = course(added: Self.at(0, 15))
        medication.archive(at: Self.at(1, 9))
        medication.resume(at: Self.at(2, 9))
        medication.archive(at: Self.at(4, 9))
        medication.resume(at: Self.at(5, 9))
        return medication
    }

    @Test func twoBreaksKeepBothSetsNotDueAndMoveTheEndByBoth() {
        let medication = twiceStopped()
        #expect(medication.breaks.count == 2)
        // The first break's doses (2 PM, 8 PM, 8 AM) stay not due after the second stop, and so do the second's.
        #expect(!medication.isDue(at: 14 * 60, on: Day.adding(1, to: Self.startDay)))
        #expect(!medication.isDue(at: 8 * 60, on: Day.adding(2, to: Self.startDay)))
        #expect(!medication.isDue(at: 14 * 60, on: Day.adding(4, to: Self.startDay)))
        #expect(!medication.isDue(at: 8 * 60, on: Day.adding(5, to: Self.startDay)))
        #expect(medication.isDue(at: 8 * 60, on: Day.adding(1, to: Self.startDay)))
        #expect(medication.isDue(at: 14 * 60, on: Day.adding(2, to: Self.startDay)))
        #expect(medication.isDue(at: 14 * 60, on: Day.adding(5, to: Self.startDay)))
        // Still 15 doses: the end moves on by three for each break, from 2 PM on day 5 to 2 PM on day 7.
        #expect(dueDoses(medication).count == 15)
        #expect(medication.courseLastDay == Day.adding(7, to: Self.startDay))
        #expect(medication.dueTimes(on: Day.adding(7, to: Self.startDay)) == [8 * 60, 14 * 60])
        // From day 5 the days still to take are 5, 6 and 7, not the span with the breaks in it.
        #expect(medication.courseDaysLeft(from: Day.adding(5, to: Self.startDay)) == 3)
        let plan = MedicationReminders.plan([medication], now: Self.at(5, 9), early: 0, budget: 1000)
        #expect(plan.filter { $0.kind == .dose }.count == 7)
    }

    @Test func aRecordWithOnlyTheOldBreakReadsAsBefore() {
        let medication = course(added: Self.at(0, 15))
        medication.archive(at: Self.at(2, 9))
        medication.resume(at: Self.at(3, 9))
        let doses = dueDoses(medication).map { $0.0 * 1440 + $0.1 }
        let end = medication.courseLastDay
        // As the version before the list wrote it: one break, in pausedFrom and pausedUntil.
        medication.pauseTimes = []
        #expect(medication.breaks.count == 1)
        #expect(dueDoses(medication).map { $0.0 * 1440 + $0.1 } == doses)
        #expect(medication.courseLastDay == end)
        #expect(!medication.isDue(at: 14 * 60, on: Day.adding(2, to: Self.startDay)))
        // Stopped again, the old break joins the list and its doses stay not due.
        medication.archive(at: Self.at(4, 9))
        medication.resume(at: Self.at(5, 9))
        #expect(Medication.breaks(from: medication.pauseTimes).count == 2)
        #expect(!medication.isDue(at: 14 * 60, on: Day.adding(2, to: Self.startDay)))
        #expect(!medication.isDue(at: 14 * 60, on: Day.adding(4, to: Self.startDay)))
        #expect(dueDoses(medication).count == 15)
    }

    @Test func everyBreakSyncs() {
        let medication = twiceStopped()
        let payload = SyncRecords.payload(medication)
        #expect((payload["pauses"] as? [[String]])?.count == 2)
        let copy = course(startDay: Self.startDay)
        copy.applySyncExtras(Payload(raw: payload))
        copy.durationDays = medication.durationDays
        #expect(copy.breaks.count == 2)
        #expect(dueDoses(copy).map { $0.0 * 1440 + $0.1 } == dueDoses(medication).map { $0.0 * 1440 + $0.1 })
        // An older version's payload has no list: what's here stays.
        var older = payload
        older["pauses"] = nil
        copy.applySyncExtras(Payload(raw: older))
        #expect(copy.breaks.count == 2)
        // An older phone that took it again wrote only the last break: it's added to the list it kept.
        older["pauses"] = payload["pauses"]
        older["pausedFrom"] = WireDate.string(Self.at(8, 9))
        older["pausedUntil"] = WireDate.string(Self.at(9, 9))
        copy.applySyncExtras(Payload(raw: older))
        #expect(copy.breaks.count == 3)
        // A medicine never stopped sends no list, as before.
        #expect(SyncRecords.payload(course(added: Self.at(0, 15)))["pauses"] == nil)
    }
}
