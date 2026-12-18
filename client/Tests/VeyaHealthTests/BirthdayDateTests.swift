import Foundation
import Testing
@testable import VeyaHealth

/// The date of birth as a calendar date (`Birthday`): the same day in every time zone, older versions' instants read
/// as the date they were entered for and converted once, and the stored form still a sensible date to older versions.
struct BirthdayDateTests {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private var india: Calendar { calendar("Asia/Kolkata") }
    private var newYork: Calendar { calendar("America/New_York") }
    private var auckland: Calendar { calendar("Pacific/Auckland") }

    private func at(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    private func defaults() -> UserDefaults { UserDefaults(suiteName: "BirthdayDateTests.\(UUID().uuidString)")! }

    private func ymd(_ key: Date?) -> [Int] {
        guard let key else { return [] }
        let parts = Day.components(key)
        return [parts.year ?? 0, parts.month ?? 0, parts.day ?? 0]
    }

    @Test func aLegacyDelhiMidnightIsTheSameDateInNewYorkAndAuckland() throws {
        // Born 6 April 1990, entered in Delhi: local midnight there is 18:30 UTC on the 5th.
        let delhiMidnight = try #require(india.date(from: DateComponents(year: 1990, month: 4, day: 6)))
        #expect(delhiMidnight == at("1990-04-05T18:30:00Z"))
        let stored = NSNumber(value: delhiMidnight.timeIntervalSince1970)
        for zone in [newYork, auckland, india] {
            #expect(ymd(Birthday.key(stored, calendar: zone)) == [1990, 4, 6])
            let shown = try #require(Birthday.date(stored, calendar: zone))
            #expect([.year, .month, .day].map { zone.component($0, from: shown) } == [1990, 4, 6])
            #expect(zone.startOfDay(for: shown) == shown)
        }
        // Converted on a phone in New York or in Auckland, it's the same stored value.
        let there = defaults(), here = defaults()
        there.set(delhiMidnight.timeIntervalSince1970, forKey: ProfileKeys.birthday)
        here.set(delhiMidnight.timeIntervalSince1970, forKey: ProfileKeys.birthday)
        #expect(Birthday.convertStored(in: there, calendar: newYork))
        #expect(Birthday.convertStored(in: here, calendar: auckland))
        #expect(there.double(forKey: ProfileKeys.birthday) == here.double(forKey: ProfileKeys.birthday))
        #expect(ymd(Birthday.key(in: here, calendar: newYork)) == [1990, 4, 6])
    }

    @Test func aConvertedValueIsNotConvertedTwice() throws {
        let store = defaults()
        let delhiMidnight = try #require(india.date(from: DateComponents(year: 1990, month: 4, day: 6)))
        store.set(delhiMidnight.timeIntervalSince1970, forKey: ProfileKeys.birthday)
        #expect(Birthday.convertStored(in: store, calendar: india))
        let converted = store.double(forKey: ProfileKeys.birthday)
        #expect(Birthday.isCalendarForm(converted))
        // Run again, in any zone (UTC+12 included, where a key's form is also local midnight), it's left alone.
        for zone in [india, newYork, auckland] {
            #expect(!Birthday.convertStored(in: store, calendar: zone))
            #expect(store.double(forKey: ProfileKeys.birthday) == converted)
            #expect(ymd(Birthday.key(in: store, calendar: zone)) == [1990, 4, 6])
        }
        // A date saved by this version is in the form already.
        let fresh = defaults()
        Birthday.set(try #require(auckland.date(from: DateComponents(year: 1985, month: 1, day: 1))), in: fresh, calendar: auckland)
        #expect(!Birthday.convertStored(in: fresh, calendar: newYork))
        #expect(ymd(Birthday.key(in: fresh, calendar: newYork)) == [1985, 1, 1])
        // Nothing stored, nothing written.
        let empty = defaults()
        #expect(!Birthday.convertStored(in: empty))
        #expect(empty.object(forKey: ProfileKeys.birthday) == nil)
    }

    @Test func anAucklandEnteredLegacyValueConvertsToItsOwnDate() throws {
        // Midnight on 15 June 1990 in Auckland (UTC+12 in winter) is noon UTC on the 14th: a key's exact form.
        let aucklandMidnight = try #require(auckland.date(from: DateComponents(year: 1990, month: 6, day: 15)))
        #expect(aucklandMidnight == at("1990-06-14T12:00:00Z"))
        #expect(Day.isKey(aucklandMidnight))
        let store = defaults()
        store.set(aucklandMidnight.timeIntervalSince1970, forKey: ProfileKeys.birthday)
        #expect(Birthday.convertStored(in: store, calendar: auckland))
        #expect(ymd(Birthday.key(in: store, calendar: auckland)) == [1990, 6, 15])
        // Once converted, it reads as the 15th wherever the phone goes next.
        #expect(ymd(Birthday.key(in: store, calendar: newYork)) == [1990, 6, 15])
    }

    @Test func onboardingsLocalNoonIsItsOwnDate() throws {
        // Older onboarding saved noon here: 17:00 UTC in New York, which is not read as midnight in UTC+7.
        let noon = try #require(newYork.date(from: DateComponents(year: 1992, month: 11, day: 30, hour: 12)))
        #expect(ymd(Birthday.key(NSNumber(value: noon.timeIntervalSince1970), calendar: newYork)) == [1992, 11, 30])
    }

    @Test func olderVersionsReadTheStoredFormAsTheRightDate() throws {
        // An older version reads the number as an instant and shows the date it falls on in its own zone.
        let value = Birthday.value(forKey: Day.key(year: 1990, month: 1, day: 20))
        #expect(value.truncatingRemainder(dividingBy: 1) == 0.5)
        let instant = Date(timeIntervalSince1970: value)
        for zone in ["Pacific/Honolulu", "America/Los_Angeles", "America/New_York", "Europe/London", "Asia/Kolkata",
                     "Asia/Tokyo", "Pacific/Auckland", "Pacific/Tongatapu"] {
            #expect(calendar(zone).component(.day, from: instant) == 20, "\(zone)")
        }
        // Re-saved by an older version's picker, the half second is gone: still the 20th.
        let resaved = NSNumber(value: value.rounded(.down))
        for zone in [newYork, auckland, india] {
            #expect(ymd(Birthday.key(resaved, calendar: zone)) == [1990, 1, 20])
        }
    }
}
