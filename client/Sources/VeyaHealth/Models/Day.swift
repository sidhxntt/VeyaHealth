import Foundation

/// A calendar day that doesn't move when the time zone does.
///
/// Logs that belong to a day (a dose, a challenge check-in, food, a weigh-in, a mood) used to store local
/// midnight. Local midnight is a different instant in every time zone, so after a flight a dose taken "today"
/// could land on yesterday, and streaks broke or doubled. A day key is instead noon UTC of the calendar date the
/// person saw on their phone when they logged it: the same key whatever zone the phone is in later, and never on
/// the edge of a day in any zone.
///
/// Write: `Day.key(for: date)`. Read and compare: `Day.key(for: .now) == log.day`, or `Day.isToday(log.day)`.
/// Show or do date maths in the person's calendar: `Day.local(log.day)` (local midnight of that date).
/// "Today" is `Day.today`, which follows the server's clock when the phone's date has been changed by hand.
enum Day {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// The day `date` falls on in `calendar` (the phone's, by default), as a key. A key passed in comes back as it
    /// is, so code that holds either an instant or a key can always call this.
    static func key(for date: Date = .now, calendar: Calendar = .current) -> Date {
        if isKey(date) { return date }
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return key(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    static func key(year: Int, month: Int, day: Int) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    /// Whether `date` is already a day key (noon UTC exactly).
    static func isKey(_ date: Date) -> Bool {
        let parts = utc.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        return parts.hour == 12 && parts.minute == 0 && parts.second == 0 && (parts.nanosecond ?? 0) < 1_000_000
    }

    /// The year, month and day a key stands for.
    static func components(_ key: Date) -> DateComponents {
        utc.dateComponents([.year, .month, .day], from: key)
    }

    /// Local midnight of the key's date in `calendar`, for showing it and for date maths in the person's calendar.
    static func local(_ key: Date, calendar: Calendar = .current) -> Date {
        calendar.date(from: components(key)) ?? key
    }

    /// For showing a date that may be a key: a key as local midnight of its date, any other date as it is.
    static func shown(_ date: Date, calendar: Calendar = .current) -> Date {
        isKey(date) ? local(date, calendar: calendar) : date
    }

    static func isToday(_ key: Date, calendar: Calendar = .current) -> Bool {
        self.key(for: key, calendar: calendar) == today(calendar: calendar)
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

    /// A stored day in whatever form it came: a key comes back unchanged; anything else is a day stamp from an
    /// older app version, which stored local midnight. Used by the one-time migration at launch and by every
    /// record that arrives from the server (a phone on an old version may still push old stamps).
    ///
    /// Local midnight in this phone's calendar becomes that date. A value that isn't midnight here but sits on a
    /// quarter hour is midnight somewhere else (another device, or before a flight): noon UTC is at most twelve
    /// hours either side of any zone's midnight, so twelve hours on lands inside the right UTC date for every
    /// zone from UTC−11 to UTC+12. Anything else is an instant and gets the day it falls on here.
    static func normalize(_ date: Date, calendar: Calendar = .current) -> Date {
        if isKey(date) { return date }
        if calendar.startOfDay(for: date) == date { return key(for: date, calendar: calendar) }
        let parts = utc.dateComponents([.minute, .second, .nanosecond], from: date)
        let onQuarterHour = (parts.minute ?? 1) % 15 == 0 && parts.second == 0 && (parts.nanosecond ?? 0) < 1_000_000
        if onQuarterHour { return key(for: date.addingTimeInterval(12 * 3600), calendar: utc) }
        return key(for: date, calendar: calendar)
    }

    // MARK: Times of day

    /// `minute` minutes after midnight on the key's date, by the clock: 8:00 is 8:00 on the days the clocks go
    /// forward or back, not an hour off as adding 480 minutes to midnight would be. A time the clocks skip (2:30 on
    /// the spring-forward night) moves to the next one that exists.
    static func time(_ minute: Int, on key: Date, calendar: Calendar = .current) -> Date {
        let midnight = local(self.key(for: key, calendar: calendar), calendar: calendar)
        let hour = minute / 60, rest = minute % 60
        return calendar.date(bySettingHour: hour, minute: rest, second: 0, of: midnight)
            ?? calendar.date(byAdding: .minute, value: minute, to: midnight) ?? midnight
    }

    /// The clock time of `date` in minutes after midnight (9:30 is 570 whatever happened to the clocks that night).
    static func minute(of date: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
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
    static func today(calendar: Calendar = .current) -> Date {
        key(for: now, calendar: calendar)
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

    /// The day a new log made "on" `date` is stored under: never later than tomorrow by the real clock, so a phone
    /// whose date was moved forward can't log days that haven't happened. (Tomorrow is allowed: east of the
    /// server's reckoning, the person's today may already be tomorrow.)
    static func clamped(_ date: Date, calendar: Calendar = .current) -> Date {
        min(key(for: date, calendar: calendar), adding(1, to: today(calendar: calendar)))
    }

    /// Whether a stored day counts towards streaks and totals: not further ahead than tomorrow. Logs dated in the
    /// future (made while the phone's date was moved forward) wait until their day comes.
    static func counts(_ key: Date, calendar: Calendar = .current) -> Bool {
        self.key(for: key, calendar: calendar) <= adding(1, to: today(calendar: calendar))
    }
}
