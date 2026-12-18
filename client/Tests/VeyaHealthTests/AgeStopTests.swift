import Foundation
import Testing
@testable import VeyaHealth

/// The age check on an iPhone that skips onboarding (`AgeStop`): an onboarded, signed-in account stops when its date
/// of birth is under `Birthday.minimumAge` today, and only then.
struct AgeStopTests {
    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        Day.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private var today: Date { day(2026, 12, 18, hour: 12) }

    @Test func noDateOfBirthIsNoStop() {
        #expect(!AgeStop.shows(signedIn: true, onboarded: true, birthday: nil, today: today))
    }

    @Test func exactlyEighteenTodayIsNoStop() {
        #expect(Birthday.minimumAge == 18)
        #expect(!AgeStop.shows(signedIn: true, onboarded: true, birthday: day(2008, 12, 18), today: today))
        // From the first moment of the birthday.
        #expect(!AgeStop.shows(signedIn: true, onboarded: true, birthday: day(2008, 12, 18), today: day(2026, 12, 18)))
    }

    @Test func aDayShortOfEighteenStops() {
        #expect(AgeStop.shows(signedIn: true, onboarded: true, birthday: day(2008, 12, 19), today: today))
        #expect(AgeStop.shows(signedIn: true, onboarded: true, birthday: day(2012, 3, 1), today: today))
    }

    @Test func onlyAnOnboardedSignedInAccountStops() {
        let young = day(2012, 3, 1)
        // Not onboarded: onboarding's own birthday step stops it. Signed out: the sign-in screen.
        #expect(!AgeStop.shows(signedIn: true, onboarded: false, birthday: young, today: today))
        #expect(!AgeStop.shows(signedIn: false, onboarded: true, birthday: young, today: today))
        #expect(!AgeStop.shows(signedIn: false, onboarded: false, birthday: young, today: today))
    }

    @Test func aStoredDateIsReadAsItsCalendarDate() throws {
        // As it arrives from a pull: saved with `Birthday.set`, read back through `Birthday.date(in:)`.
        let defaults = try #require(UserDefaults(suiteName: "AgeStopTests.\(UUID().uuidString)"))
        Birthday.set(day(2008, 12, 18, hour: 12), in: defaults)
        #expect(!AgeStop.shows(signedIn: true, onboarded: true, birthday: Birthday.date(in: defaults), today: today))
        Birthday.set(day(2008, 12, 19, hour: 12), in: defaults)
        #expect(AgeStop.shows(signedIn: true, onboarded: true, birthday: Birthday.date(in: defaults), today: today))
    }
}
