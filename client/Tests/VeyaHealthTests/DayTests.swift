import Foundation
import SwiftData
import Testing
@testable import VeyaHealth

/// Day keys (Models/Day.swift): a logged day stays the same date whatever zone the phone is in later, the days the
/// clocks change land right, old local-midnight stamps convert once and only once, and a streak survives a flight.
@MainActor
struct DayTests {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private var india: Calendar { calendar("Asia/Kolkata") }
    private var newYork: Calendar { calendar("America/New_York") }
    private var tokyo: Calendar { calendar("Asia/Tokyo") }
    private var auckland: Calendar { calendar("Pacific/Auckland") }
    private var fiji: Calendar { calendar("Pacific/Fiji") }

    /// A phone set to the Buddhist calendar (Thailand's default): this year is 2569 on it.
    private var thai: Calendar {
        var calendar = Calendar(identifier: .buddhist)
        calendar.timeZone = TimeZone(identifier: "Asia/Bangkok")!
        calendar.locale = Locale(identifier: "th_TH")
        return calendar
    }

    private func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private func ymd(_ date: Date) -> [Int] {
        let parts = Day.components(date)
        return [parts.year ?? 0, parts.month ?? 0, parts.day ?? 0]
    }

    // MARK: Across zones

    @Test func aDoseLoggedInIndiaStaysOnItsDateInNewYorkAndTokyo() {
        // 9:00 on 5 Dec in India is 22:30 on 4 Dec in New York and 12:30 on 5 Dec in Tokyo.
        let taken = at("2026-12-05T03:30:00Z")
        let key = Day.key(of: taken, calendar: india)
        #expect(ymd(key) == [2026, 12, 5])
        for zone in [india, newYork, tokyo, auckland] {
            // Read back anywhere, it's the same key and shows as 5 December.
            #expect(Day.key(fromKey: key) == key)
            let local = Day.local(key, calendar: zone)
            #expect(zone.component(.day, from: local) == 5)
            #expect(zone.startOfDay(for: local) == local)
        }
        // The instant itself falls on 4 December in New York: the key, not the instant, decides the day.
        #expect(ymd(Day.key(of: taken, calendar: newYork)) == [2026, 12, 4])
    }

    @Test func keysAreNoonUTCAndCountDaysExactly() {
        let key = Day.key(year: 2026, month: 12, day: 5)
        #expect(Day.isKey(key))
        #expect(!Day.isKey(at("2026-12-05T12:00:01Z")))
        #expect(Day.adding(1, to: key) == Day.key(year: 2026, month: 12, day: 6))
        #expect(Day.distance(from: Day.key(year: 2026, month: 2, day: 27), to: Day.key(year: 2026, month: 3, day: 2)) == 3)
        // 5 Dec 2026 is a Saturday.
        #expect(Day.weekday(key) == 7)
    }

    // MARK: Daylight saving

    @Test func doseTimesKeepTheirClockTimeOnChangeDays() {
        // The clocks go forward on 8 March 2026 and back on 1 November 2026 in New York.
        for (month, day) in [(3, 8), (11, 1)] {
            let key = Day.key(year: 2026, month: month, day: day)
            let eight = Day.time(8 * 60, on: key, calendar: newYork)
            let parts = newYork.dateComponents([.month, .day, .hour, .minute], from: eight)
            #expect([parts.month, parts.day, parts.hour, parts.minute] == [month, day, 8, 0])
            #expect(Day.minute(of: eight, calendar: newYork) == 8 * 60)
            // Adding 480 minutes to midnight is the old way, an hour out on these days.
            let old = newYork.date(byAdding: .minute, value: 8 * 60, to: Day.local(key, calendar: newYork))!
            #expect(newYork.component(.hour, from: old) != 8)
        }
        // 2:30 doesn't exist on the spring-forward night: it rings at the next time that does, the same day.
        let skipped = Day.time(2 * 60 + 30, on: Day.key(year: 2026, month: 3, day: 8), calendar: newYork)
        #expect(newYork.component(.day, from: skipped) == 8)
        #expect(newYork.component(.hour, from: skipped) == 3)
    }

    @Test func dayCountsDontSlipAcrossAChangeDay() {
        let before = Day.key(year: 2026, month: 3, day: 7)
        let after = Day.key(year: 2026, month: 3, day: 9)
        #expect(Day.distance(from: before, to: after) == 2)
        #expect(Day.adding(2, to: before) == after)
    }

    // MARK: Old stamps

    @Test func localMidnightFromAnyZoneBecomesItsDate() {
        let fifth = Day.key(year: 2026, month: 12, day: 5)
        let indiaMidnight = at("2026-12-04T18:30:00Z")
        let newYorkMidnight = at("2026-12-05T05:00:00Z")
        let tokyoMidnight = at("2026-12-04T15:00:00Z")
        for stamp in [indiaMidnight, newYorkMidnight, tokyoMidnight] {
            for zone in [india, newYork, tokyo] {
                #expect(Day.normalize(stamp, calendar: zone) == fifth)
            }
        }
        // Midnight across a change day still lands on its date.
        let springForward = newYork.startOfDay(for: at("2026-03-08T15:00:00Z"))
        #expect(ymd(Day.normalize(springForward, calendar: newYork)) == [2026, 3, 8])
    }

    @Test func normalizingTwiceChangesNothing() {
        let stamps = [at("2026-12-04T18:30:00Z"), at("2026-12-05T05:00:00Z"), Day.key(year: 2026, month: 1, day: 1), at("2026-07-14T09:41:27Z")]
        for stamp in stamps {
            let once = Day.normalize(stamp, calendar: india)
            #expect(Day.isKey(once))
            #expect(Day.normalize(once, calendar: newYork) == once)
            #expect(Day.normalize(once, calendar: india) == once)
        }
        // Records from the server: old stamps convert, new ones and other fields come back as they were.
        let raw: JSON = ["day": WireDate.string(at("2026-12-04T18:30:00Z")), "minute": 480, "takenAt": WireDate.string(at("2026-12-05T03:31:00Z"))]
        let first = Day.normalize(record: raw, kind: SyncKind.doseLog.rawValue, calendar: india)
        #expect(first["day"] as? String == WireDate.string(Day.key(year: 2026, month: 12, day: 5)))
        #expect(first["takenAt"] as? String == raw["takenAt"] as? String)
        #expect(first["minute"] as? Int == 480)
        let second = Day.normalize(record: first, kind: SyncKind.doseLog.rawValue, calendar: newYork)
        #expect(second["day"] as? String == first["day"] as? String)
        // A mood keeps its moment: Mind logs aren't day stamps.
        let mood: JSON = ["day": WireDate.string(at("2026-12-04T18:30:00Z"))]
        #expect(Day.normalize(record: mood, kind: SyncKind.mindLog.rawValue)["day"] as? String == mood["day"] as? String)
        // Food logged at 20:00 in India belongs to that date.
        let food: JSON = ["day": WireDate.string(at("2026-12-05T14:30:00Z"))]
        #expect(Day.normalize(record: food, kind: SyncKind.foodEntry.rawValue, calendar: india)["day"] as? String
            == WireDate.string(Day.key(year: 2026, month: 12, day: 5)))
    }

    @Test func migrationConvertsOnceAndThenLeavesEverythingAlone() throws {
        let defaults = UserDefaults.standard
        let wasDone = defaults.object(forKey: DayMigration.doneKey)
        defer { defaults.set(wasDone, forKey: DayMigration.doneKey) }

        let container = try ModelContainer(for: Schema(ModelStore.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let challenge = PersonalChallenge(draft: ChallengeDraft(kind: .custom))
        context.insert(challenge)
        // Written the old way: local midnight in India.
        challenge.startDate = at("2026-11-30T18:30:00Z")
        for day in 1...3 {
            let log = ChallengeLog(date: .now, kept: true)
            context.insert(log)
            log.challenge = challenge
            log.date = india.startOfDay(for: at("2026-12-0\(day)T06:00:00Z"))
        }
        let dose = DoseLog(day: .now, minute: 480, takenAt: at("2026-12-03T02:40:00Z"), skipped: false)
        context.insert(dose)
        dose.day = at("2026-12-02T18:30:00Z")

        #expect(DayMigration.run(in: context, calendar: india, force: true) == 5)
        #expect(challenge.startDate == Day.key(year: 2026, month: 12, day: 1))
        #expect(Set(challenge.logs.map(\.date)) == Set((1...3).map { Day.key(year: 2026, month: 12, day: $0) }))
        #expect(dose.day == Day.key(year: 2026, month: 12, day: 3))
        // Again, from another zone: nothing left to change.
        #expect(DayMigration.run(in: context, calendar: newYork, force: true) == 0)
        // And without force it doesn't scan at all once done.
        #expect(DayMigration.run(in: context, calendar: newYork) == 0)
    }

    // MARK: Streaks

    @Test func aStreakSurvivesAFlight() throws {
        let container = try ModelContainer(for: Schema(ModelStore.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let today = Day.today
        let challenge = PersonalChallenge(draft: ChallengeDraft(kind: .custom), startDate: Day.adding(-4, to: today))
        context.insert(challenge)
        // Logged in India at 23:00 on each of the last three days, then read wherever this phone is now.
        for offset in -2...0 {
            let parts = Day.components(Day.adding(offset, to: today))
            let lateEvening = india.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day, hour: 23))!
            let log = ChallengeLog(date: Day.key(of: lateEvening, calendar: india), kept: true)
            context.insert(log)
            log.challenge = challenge
        }
        #expect(challenge.streak == 3)
        #expect(challenge.keptDays == 3)
        #expect(challenge.missedDays.count == 2)
        // The same day logged again on a second phone counts once.
        let twin = ChallengeLog(date: today, kept: true)
        context.insert(twin)
        twin.challenge = challenge
        #expect(challenge.keptDays == 3)
        #expect(challenge.streak == 3)
    }

    @Test func movingThePhonesDateForwardDoesntAddDays() throws {
        let container = try ModelContainer(for: Schema(ModelStore.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let today = Day.today
        let challenge = PersonalChallenge(draft: ChallengeDraft(kind: .custom), startDate: Day.adding(-1, to: today))
        context.insert(challenge)
        challenge.record(kept: true, on: today, in: context)
        // A log dated next week (made while the date was moved forward) waits for its day.
        let ahead = ChallengeLog(date: Day.adding(7, to: today), kept: true)
        context.insert(ahead)
        ahead.challenge = challenge
        #expect(challenge.keptDays == 1)
        // A new log for next week is held to tomorrow at the latest.
        challenge.record(kept: true, on: Day.adding(10, to: today), in: context)
        #expect(challenge.log(on: Day.adding(1, to: today)) != nil)
        #expect(Day.clamped(Day.adding(10, to: today)) == Day.adding(1, to: today))
        #expect(!Day.counts(Day.adding(2, to: today)))
        #expect(Day.counts(Day.adding(1, to: today)))
    }

    @Test func theServersClockWinsOnlyWhenThePhoneIsWellOff() throws {
        let server = try #require(Day.serverDate("Sat, 05 Dec 2026 10:00:00 GMT"))
        #expect(server == at("2026-12-05T10:00:00Z"))
        // An hour on the steady clock since that reply; the phone says three days later.
        let moved = Day.corrected(phone: at("2026-12-08T11:00:00Z"), server: server, elapsed: 3600)
        #expect(moved == at("2026-12-05T11:00:00Z"))
        // A few seconds of drift is left alone.
        let close = at("2026-12-05T11:00:04Z")
        #expect(Day.corrected(phone: close, server: server, elapsed: 3600) == close)
    }

    // MARK: Medicines

    @Test func everyOtherDayAndSpecificDaysCountCalendarDates() {
        var draft = MedicationDraft()
        draft.name = "Test"
        draft.schedule = .everyOtherDay
        draft.times = [8 * 60]
        let start = Day.key(year: 2026, month: 3, day: 6)
        let medication = Medication(draft: draft, startDate: start)
        // Across New York's spring-forward night: due on the 6th, 8th and 10th.
        #expect(medication.isDue(on: start))
        #expect(!medication.isDue(on: Day.key(year: 2026, month: 3, day: 7)))
        #expect(medication.isDue(on: Day.key(year: 2026, month: 3, day: 8)))
        #expect(medication.isDue(on: Day.key(year: 2026, month: 3, day: 10)))
        // An instant counts on its local date: 21:00 on the 7th in New York is still the 7th there.
        #expect(!medication.isDue(on: Day.key(of: newYork.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 21))!, calendar: newYork)))
    }

    // MARK: Phones on another calendar

    @Test func dayMathsIsGregorianWhateverCalendarThePhoneShows() {
        #expect(Day.calendar.identifier == .gregorian)
        #expect(Day.calendar.timeZone == TimeZone.current)
        let gregorian = Day.calendar(like: thai)
        #expect(gregorian.identifier == .gregorian)
        #expect(gregorian.timeZone == thai.timeZone)
        #expect(gregorian.firstWeekday == thai.firstWeekday)

        // 9:00 on Monday 7 December 2026 in Bangkok, which the phone calls 2569.
        let monday = at("2026-12-07T02:00:00Z")
        #expect(thai.component(.year, from: monday) == 2569)
        let key = Day.key(of: monday, calendar: thai)
        #expect(key == Day.key(year: 2026, month: 12, day: 7))
        #expect(key == Day.key(of: monday, calendar: calendar("Asia/Bangkok")))
        #expect(Day.weekday(key) == 2)
        #expect(MedicationReminders.dayCode(key) == "20261207")
        // Back to the phone: local midnight of that date, and a dose time on it.
        let midnight = Day.local(key, calendar: thai)
        #expect(midnight == at("2026-12-06T17:00:00Z"))
        #expect(Day.key(of: midnight, calendar: thai) == key)
        #expect(Day.time(8 * 60, on: key, calendar: thai) == at("2026-12-07T01:00:00Z"))
        #expect(DosePoint(monday, calendar: thai) == DosePoint(day: key, minute: 9 * 60))
        var japanese = Calendar(identifier: .japanese)
        japanese.timeZone = TimeZone(identifier: "Asia/Bangkok")!
        #expect(Day.key(of: monday, calendar: japanese) == key)
    }

    @Test func aMondayMedicineIsDueOnMondaysOnABuddhistPhone() {
        var draft = MedicationDraft()
        draft.name = "Test"
        draft.schedule = .specificDays
        draft.weekdays = [2]
        draft.times = [8 * 60]
        draft.reminders = true
        let medication = Medication(draft: draft, startDate: Day.key(year: 2026, month: 11, day: 30))
        let mondayMorning = thai.date(from: DateComponents(year: 2569, month: 12, day: 7, hour: 9))!
        let monday = Day.key(of: mondayMorning, calendar: thai)
        #expect(Day.components(monday).year == 2026)
        #expect(medication.isDue(on: monday))
        #expect(!medication.isDue(on: Day.adding(1, to: monday)))
        #expect(!medication.isDue(on: Day.adding(-1, to: monday)))
        #expect(medication.isDue(on: Day.adding(7, to: monday)))
        let plan = MedicationReminders.plan([medication], now: mondayMorning.addingTimeInterval(-86_400), early: 0, budget: 58, calendar: thai)
        let first = plan.first { $0.kind == .dose }
        #expect(first?.day == "20261207")
        #expect(first?.fire == at("2026-12-07T01:00:00Z"))
    }

    // MARK: UTC+12 and east

    @Test func localMidnightInUTCPlus12IsKeyedToItsOwnDate() {
        let fifth = Day.key(year: 2026, month: 7, day: 5)
        let fourth = Day.key(year: 2026, month: 7, day: 4)
        for zone in [auckland, fiji] {
            // Midnight starting 5 July (New Zealand winter, Fiji all year) is noon UTC on the 4th: a key's form.
            let midnight = zone.date(from: DateComponents(year: 2026, month: 7, day: 5))!
            #expect(midnight == at("2026-07-04T12:00:00Z"))
            #expect(Day.isKey(midnight))
            #expect(Day.key(of: midnight, calendar: zone) == fifth)
            #expect(DosePoint(midnight, calendar: zone) == DosePoint(day: fifth, minute: 0))
            let eight = Day.time(8 * 60, on: Day.key(of: midnight, calendar: zone), calendar: zone)
            let parts = zone.dateComponents([.day, .hour], from: eight)
            #expect([parts.day, parts.hour] == [5, 8])
            // The key of the 4th stays the 4th there.
            #expect(Day.key(fromKey: fourth) == fourth)
            #expect(Day.local(fourth, calendar: zone) == zone.date(from: DateComponents(year: 2026, month: 7, day: 4))!)
        }
    }

    @Test func normalizeNeverMovesAKeyInUTCPlus12() {
        let fourth = Day.key(year: 2026, month: 7, day: 4)
        for zone in [auckland, fiji] {
            #expect(Day.normalize(fourth, calendar: zone) == fourth)
            let raw: JSON = ["day": WireDate.string(fourth)]
            #expect(Day.normalize(record: raw, kind: SyncKind.doseLog.rawValue, calendar: zone)["day"] as? String == WireDate.string(fourth))
            let food: JSON = ["day": WireDate.string(fourth)]
            #expect(Day.normalize(record: food, kind: SyncKind.foodEntry.rawValue, calendar: zone)["day"] as? String == WireDate.string(fourth))
        }
    }

    @Test func oldStampsFromUTCPlus13And14ConvertToTheirDate() {
        let fifth = Day.key(year: 2026, month: 7, day: 5)
        for (zone, utc) in [("Pacific/Tongatapu", "2026-07-04T11:00:00Z"), ("Pacific/Kiritimati", "2026-07-04T10:00:00Z")] {
            let midnight = at(utc)
            #expect(calendar(zone).startOfDay(for: midnight) == midnight)
            #expect(Day.normalize(midnight, calendar: calendar(zone)) == fifth)
            // Read on the person's other phone in New Zealand: midnight in the far east too.
            #expect(Day.normalize(midnight, calendar: auckland) == fifth)
        }
        // Read anywhere else, 10:00 UTC is still midnight in Hawaii, as before.
        #expect(Day.normalize(at("2026-07-05T10:00:00Z"), calendar: india) == fifth)
    }

    @Test func theOneTimeMigrationReadsAnAucklandMidnightAsItsDate() throws {
        let defaults = UserDefaults.standard
        let wasDone = defaults.object(forKey: DayMigration.doneKey)
        defer { defaults.set(wasDone, forKey: DayMigration.doneKey) }
        let container = try ModelContainer(for: Schema(ModelStore.models), configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let dose = DoseLog(day: Day.today, minute: 480, takenAt: nil, skipped: false)
        context.insert(dose)
        // Written by an older version in Auckland: local midnight starting 5 July, noon UTC on the 4th.
        dose.day = auckland.date(from: DateComponents(year: 2026, month: 7, day: 5))!
        #expect(DayMigration.run(in: context, calendar: auckland, force: true) == 1)
        #expect(dose.day == Day.key(year: 2026, month: 7, day: 5))
        // Done once: it never runs again by itself.
        #expect(DayMigration.run(in: context, calendar: auckland) == 0)
        #expect(dose.day == Day.key(year: 2026, month: 7, day: 5))
    }
}
