import Foundation

/// A calendar day that doesn't move when the time zone does.
///
/// Logs that belong to a day (a dose, a challenge check-in, food, a weigh-in, a mood) used to store local
/// midnight. Local midnight is a different instant in every time zone, so after a flight a dose taken "today"
/// could land on yesterday, and streaks broke or doubled. A day key is instead noon UTC of the Gregorian date the
/// person saw on their phone when they logged it: the same key whatever zone the phone is in later, and never on
/// the edge of a day in any zone. (That form is what the server and every app version store: don't change it.)
///
/// An instant and a key are both `Date`s, and they can't be told apart by value: in UTC+12 local midnight *is*
/// noon UTC. So code always says which it holds. An instant: `Day.key(of: date)` (the date it falls on here). A
/// key: use it as it is, or `Day.key(fromKey:)` to tidy one that came from elsewhere. Compare: `log.day == Day.today`
/// or `Day.isToday(log.day)`. Show a key or do date maths around it: `Day.local(log.day)` (local midnight of that
/// date). "Today" is `Day.today`, which follows the server's clock when the phone's date has been changed by hand.
///
/// Day maths runs in `Day.calendar`: Gregorian in the phone's time zone, whatever calendar the phone shows (a
/// phone set to the Buddhist calendar calls this year 2569). The phone's own calendar is only for showing dates.
enum Day {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// The calendar for every day calculation: Gregorian, in the phone's time zone, with the week starting on the
    /// day the phone's does. Read it each time (the zone changes when the person flies).
    static var calendar: Calendar { calendar(like: .current) }

    /// `base`'s time zone, locale and week in a Gregorian calendar; `base` itself when it's Gregorian already.
    static func calendar(like base: Calendar) -> Calendar {
        if base.identifier == .gregorian { return base }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = base.timeZone
        calendar.locale = base.locale
        calendar.firstWeekday = base.firstWeekday
        calendar.minimumDaysInFirstWeek = base.minimumDaysInFirstWeek
        return calendar
    }

    /// The day the instant `date` falls on in `calendar`'s time zone, as a key. Never pass a key here: in UTC+12
    /// and east, a key read as an instant is the next day.
    static func key(of date: Date, calendar: Calendar = Day.calendar) -> Date {
        let parts = Day.calendar(like: calendar).dateComponents([.year, .month, .day], from: date)
        return key(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// A value already held as a key (stored, synced, or from `adding`), tidied to exactly noon UTC of its date.
    static func key(fromKey key: Date) -> Date {
        let parts = components(key)
        return self.key(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// The key of a Gregorian date.
    static func key(year: Int, month: Int, day: Int) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    /// Whether `date` has a key's form (noon UTC exactly). A local midnight in UTC+12 has it too, so this alone
    /// never decides that a value is a key (see `normalize`).
    static func isKey(_ date: Date) -> Bool {
        let parts = utc.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        return parts.hour == 12 && parts.minute == 0 && parts.second == 0 && (parts.nanosecond ?? 0) < 1_000_000
    }

    /// The Gregorian year, month and day a key stands for.
    static func components(_ key: Date) -> DateComponents {
        utc.dateComponents([.year, .month, .day], from: key)
    }

    /// Local midnight of the key's date in `calendar`'s time zone, for showing it (in any calendar) and for date
    /// maths around it.
    static func local(_ key: Date, calendar: Calendar = Day.calendar) -> Date {
        Day.calendar(like: calendar).date(from: components(key)) ?? key
    }

    static func isToday(_ key: Date, calendar: Calendar = Day.calendar) -> Bool {
        self.key(fromKey: key) == today(calendar: calendar)
    }

    /// The key `days` days later (or earlier, when negative).
    static func adding(_ days: Int, to key: Date) -> Date {
        utc.date(byAdding: .day, value: days, to: key) ?? key
    }

    /// Whole days from one key to another.
    static func distance(from start: Date, to end: Date) -> Int {
        utc.dateComponents([.day], from: start, to: end).day ?? 0
    }

    /// The weekday of a key (1 = Sunday … 7 = Saturday), the numbering `Calendar` uses.
    static func weekday(_ key: Date) -> Int {
        utc.component(.weekday, from: key)
    }

    // MARK: Older values

    /// A day that arrived from the server, in whatever form it came. A key's form is kept (new versions push keys,
    /// and an old stamp from UTC+12, the only one with that form, is rarer than a key: keys must never move).
    /// Anything else is a day stamp from an older app version, which stored local midnight: see `stamp(_:calendar:)`.
    static func normalize(_ date: Date, calendar: Calendar = Day.calendar) -> Date {
        if isKey(date) { return date }
        return stamp(date, calendar: Day.calendar(like: calendar))
    }

    /// A day stored on this phone before keys, for the one-time conversion at launch (`DayMigration`, which runs
    /// once per store and then never again). Everything in the store then is an old stamp, so local midnight here
    /// is read as that date first, even when it has a key's form (UTC+12): only after that is a key's form kept.
    static func normalizeStored(_ date: Date, calendar: Calendar = Day.calendar) -> Date {
        let calendar = Day.calendar(like: calendar)
        if calendar.startOfDay(for: date) == date { return key(of: date, calendar: calendar) }
        if isKey(date) { return date }
        return stamp(date, calendar: calendar)
    }

    /// An older day stamp as a key. Local midnight in this phone's zone becomes that date. A value that isn't
    /// midnight here but sits on a quarter hour is midnight somewhere else (another device, or before a flight):
    /// the zone it was midnight in is the one whose offset makes it so, between UTC−12 and UTC+14. A UTC time of
    /// day from 10:00 to 12:00 is midnight both far east and far west (UTC+14 or −10, +13 or −11): a phone that is
    /// itself at UTC+12 or later (New Zealand, Fiji, Tonga, Samoa, Kiribati) reads it as the east, any other as the
    /// west, as before. Anything else is an instant and gets the day it falls on here.
    private static func stamp(_ date: Date, calendar: Calendar) -> Date {
        if calendar.startOfDay(for: date) == date { return key(of: date, calendar: calendar) }
        let parts = utc.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let onQuarterHour = (parts.minute ?? 1) % 15 == 0 && parts.second == 0 && (parts.nanosecond ?? 0) < 1_000_000
        guard onQuarterHour else { return key(of: date, calendar: calendar) }
        let time = (parts.hour ?? 0) * 3600 + (parts.minute ?? 0) * 60
        // Midnight where the offset is `-time` (west) or `24h - time` (east); real offsets run from −12h to +14h.
        let west = -time, east = 86_400 - time
        let farEast = calendar.timeZone.secondsFromGMT(for: date) >= 12 * 3600
        let offset = east <= 14 * 3600 && (west < -12 * 3600 || farEast) ? east : west
        return key(of: date.addingTimeInterval(TimeInterval(offset)), calendar: utc)
    }

    /// A stored moment (when food was eaten) as the key of its date here; a value already in a key's form is kept.
    static func normalizeMoment(_ date: Date, calendar: Calendar = Day.calendar) -> Date {
        isKey(date) ? date : key(of: date, calendar: calendar)
    }

    // MARK: Times of day

    /// `minute` minutes after midnight on the key's date, by the clock: 8:00 is 8:00 on the days the clocks go
    /// forward or back, not an hour off as adding 480 minutes to midnight would be. A time the clocks skip (2:30 on
    /// the spring-forward night) moves to the next one that exists.
    static func time(_ minute: Int, on key: Date, calendar: Calendar = Day.calendar) -> Date {
        let calendar = Day.calendar(like: calendar)
        let midnight = local(self.key(fromKey: key), calendar: calendar)
        let hour = minute / 60, rest = minute % 60
        return calendar.date(bySettingHour: hour, minute: rest, second: 0, of: midnight)
            ?? calendar.date(byAdding: .minute, value: minute, to: midnight) ?? midnight
    }

    /// The clock time of `date` in minutes after midnight (9:30 is 570 whatever happened to the clocks that night).
    static func minute(of date: Date, calendar: Calendar = Day.calendar) -> Int {
        let parts = Day.calendar(like: calendar).dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// `instant` as the date components a `UNCalendarNotificationTrigger` matches. The trigger reads them in the
    /// phone's own calendar, so they come from it (Gregorian numbers on a Buddhist phone ring 543 years early).
    static func trigger(_ instant: Date) -> DateComponents {
        Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: instant)
    }

    // MARK: The phone's date changed by hand

    /// The server's clock at its last reply, against this phone's own steady clock (time since it started, which
    /// changing the date doesn't touch) and which start of the phone that was. Kept between launches.
    private static let anchorKey = "day.serverClock"
    /// Gaps smaller than this are ordinary drift and the round trip: only a clock that's been changed is corrected.
    private static let offsetFloor: TimeInterval = 10 * 60

    /// Seconds since the phone started, sleep included. Not affected by changing the date or time.
    private static var steady: TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000
    }

    /// Changes every time the phone restarts (the steady clock starts again from zero then).
    private static let bootSession: String = {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &bytes, &size, nil, 0) == 0 else { return "" }
        return String(decoding: bytes.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }()

    /// The time to count days by. Normally the phone's clock. When the server has replied since the phone last
    /// started, the real time is known (its clock then, plus the steady time since), and if the phone's clock is
    /// more than ten minutes off it (someone moved the date to fill in a streak) that is used instead. Offline
    /// since a restart, there's nothing to check against and the phone's clock stands. The phone's time zone still
    /// decides the date, so travel is unaffected.
    static var now: Date {
        let phone = Date.now
        guard let anchor = UserDefaults.standard.array(forKey: anchorKey), anchor.count == 3,
              let server = anchor[0] as? Double, let then = anchor[1] as? Double, let boot = anchor[2] as? String,
              !bootSession.isEmpty, boot == bootSession, steady >= then
        else { return phone }
        return corrected(phone: phone, server: Date(timeIntervalSinceReferenceDate: server), elapsed: steady - then)
    }

    /// The real time, from the server's clock at its last reply and the steady time since; the phone's own clock
    /// when that's within ten minutes of it.
    static func corrected(phone: Date, server: Date, elapsed: TimeInterval) -> Date {
        let real = server.addingTimeInterval(elapsed)
        return abs(real.timeIntervalSince(phone)) >= offsetFloor ? real : phone
    }

    /// Today's key, by `now`.
    static func today(calendar: Calendar = Day.calendar) -> Date {
        key(of: now, calendar: calendar)
    }

    static var today: Date { today() }

    /// Notes the server's clock from a reply's HTTP `Date` header ("Sat, 05 Dec 2026 10:00:00 GMT"). APIClient
    /// calls it for every reply.
    static func noteServerDate(_ header: String?) {
        guard let header, let server = serverDate(header) else { return }
        UserDefaults.standard.set([server.timeIntervalSinceReferenceDate, steady, bootSession], forKey: anchorKey)
    }

    /// The instant an HTTP `Date` header names.
    static func serverDate(_ header: String) -> Date? { httpDate.date(from: header) }

    private nonisolated(unsafe) static let httpDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()

    /// The day a new log for the day `key` is stored under: never later than tomorrow by the real clock, so a
    /// phone whose date was moved forward can't log days that haven't happened. (Tomorrow is allowed: east of the
    /// server's reckoning, the person's today may already be tomorrow.)
    static func clamped(_ key: Date, calendar: Calendar = Day.calendar) -> Date {
        min(self.key(fromKey: key), adding(1, to: today(calendar: calendar)))
    }

    /// Whether a stored day counts towards streaks and totals: not further ahead than tomorrow. Logs dated in the
    /// future (made while the phone's date was moved forward) wait until their day comes.
    static func counts(_ key: Date, calendar: Calendar = Day.calendar) -> Bool {
        self.key(fromKey: key) <= adding(1, to: today(calendar: calendar))
    }
}
