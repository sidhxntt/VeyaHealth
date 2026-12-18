import Foundation
import SwiftUI

/// Watch and Apple Health numbers: one `metric_day` record per date (sleep, steps, resting
/// heart rate) and one `metrics` record with today's detail (rings, last night, vitals, workouts).
///
/// They come from one of two places, and `source` says which:
/// - Apple Health on this iPhone (`HealthReadings`), once the person connects it in Daily Metrics.
///   These are the person's own numbers (`isReal`). They stay on this iPhone: each phone reads its
///   own Apple Health, so they're never pushed.
/// - The backend's `metric_day` / `metrics` records, which only the demo account has (server/app/seed).
///   These are samples: they're labelled so wherever they show, they stay out of the score's
///   personal claims and Care+, and checks never fire on them. Once Apple Health is connected the
///   server's copies are ignored.
///
/// Kept in Application Support so the app opens with them offline. Reads come from
/// any thread (the Health Profile builds off the main actor), so access is locked.
final class MetricsData: @unchecked Sendable {
    static let shared = MetricsData()

    /// Where the numbers came from.
    enum Source: String, Codable, Sendable {
        /// Nothing yet.
        case none
        /// The backend's sample records (the demo account).
        case sample
        /// Apple Health on this iPhone: the person's own.
        case appleHealth
    }

    private let lock = NSLock()
    private var days: [String: MetricDay] = [:]
    private var detail = MetricsDetailData()
    private var origin: Source = .none
    /// Apple Health was turned off, which forgets its numbers: the demo account's samples are wanted back, and
    /// only a pull of those kinds from the start brings them (an ordinary pull brings what's new). Kept in the file.
    private var samplesWanted = false

    private init() {
        guard let data = try? Data(contentsOf: Self.url), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        days = saved.days
        detail = saved.detail
        // Files from before `source` was kept only ever held the server's samples.
        origin = saved.source ?? (saved.days.isEmpty ? .none : .sample)
        samplesWanted = saved.samplesWanted ?? false
    }

    // MARK: Reading

    var snapshot: MetricsDetailData { lock.withLock { detail } }

    var source: Source { lock.withLock { origin } }

    /// The numbers are the person's own, from Apple Health. False for samples and for nothing.
    var isReal: Bool { source == .appleHealth }

    /// The numbers are the demo account's samples.
    var isSample: Bool { source == .sample }

    /// Any day has numbers.
    var hasData: Bool { lock.withLock { !days.isEmpty } }

    /// The day's numbers; a day with none carries the closest earlier reading (or
    /// the earliest one), the way a watch shows its last sync. For display only: checks
    /// and insights use `exactDay`, so an old reading never stands in for a missing day.
    func day(_ date: Date) -> MetricDay {
        let key = Self.key(date)
        return lock.withLock {
            if let day = days[key] { return day }
            let sorted = days.keys.sorted()
            if let earlier = sorted.last(where: { $0 < key }) { return days[earlier] ?? MetricDay() }
            // Before the first reading: the earliest one, unless that day is still to come. A day ahead of today
            // never stands in for today (18 Dec: with only the samples for February left, every screen showed
            // 6 February's 10,793 steps as today's, and as every other day's).
            let today = Self.key(.now)
            return sorted.first(where: { $0 <= today }).flatMap { days[$0] } ?? MetricDay()
        }
    }

    /// The server's samples should be asked for again from the start: Apple Health was turned off since they were
    /// last here, or they're here without today (only the days seeded since the last full pull). Never while
    /// Apple Health is the source. `SyncEngine.pull` asks, once a launch.
    var needsSamples: Bool {
        lock.withLock { origin != .appleHealth && (samplesWanted || (!days.isEmpty && days[Self.key(.now)] == nil)) }
    }

    /// `SyncEngine` has asked for them: whatever the server holds is here now.
    func samplesAsked() {
        let changed = lock.withLock { () -> Bool in
            defer { samplesWanted = false }
            return samplesWanted
        }
        if changed { save() }
    }

    /// The day's own numbers, or nil when nothing was recorded that day.
    func exactDay(_ date: Date) -> MetricDay? {
        let key = Self.key(date)
        return lock.withLock { days[key] }
    }

    // MARK: Writing (SyncEngine)

    /// A server record; nil payload removes it. Returns whether it was one of these kinds. Ignored
    /// once Apple Health is connected: the server only holds samples, never this person's own.
    @discardableResult
    func apply(kind: String, id: String, payload: JSON?) -> Bool {
        guard kind == "metric_day" || kind == "metrics" else { return false }
        lock.withLock {
            guard origin != .appleHealth else { return }
            if kind == "metric_day" {
                days[id] = payload.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.flatMap { try? JSONDecoder().decode(MetricDay.self, from: $0) }
            } else {
                detail = payload.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.flatMap { try? JSONDecoder().decode(MetricsDetailData.self, from: $0) } ?? MetricsDetailData()
            }
            origin = days.isEmpty ? .none : .sample
        }
        return true
    }

    // MARK: Writing (Apple Health)

    /// What Apple Health returned: the days read (merged over what's kept) and today's detail.
    /// Replaces any samples, so the two never mix.
    func record(days newDays: [String: MetricDay], detail newDetail: MetricsDetailData) {
        lock.withLock {
            if origin != .appleHealth { days = [:] }
            days.merge(newDays) { _, new in new }
            // Four months is all the screens and checks look back.
            let cutoff = Self.key(Day.calendar.date(byAdding: .day, value: -120, to: .now) ?? .now)
            days = days.filter { $0.key >= cutoff }
            detail = newDetail
            origin = .appleHealth
        }
        save()
    }

    /// Apple Health disconnected: its numbers go. The demo account's samples come back on the next full pull.
    func forgetAppleHealth() {
        lock.withLock {
            guard origin == .appleHealth else { return }
            days = [:]
            detail = MetricsDetailData()
            origin = .none
            samplesWanted = true
        }
        save()
    }

    func save() {
        let saved = lock.withLock { Saved(days: days, detail: detail, source: origin, samplesWanted: samplesWanted ? true : nil) }
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(saved).write(to: Self.url, options: .atomic)
    }

    func clear() {
        lock.withLock {
            days = [:]
            detail = MetricsDetailData()
            origin = .none
            samplesWanted = false
        }
        try? FileManager.default.removeItem(at: Self.url)
    }

    // MARK: Helpers

    private struct Saved: Codable {
        var days: [String: MetricDay]
        var detail: MetricsDetailData
        var source: Source?
        var samplesWanted: Bool?
    }

    private static var url: URL { URL.applicationSupportDirectory.appending(path: "metrics.json") }

    /// "2026-11-17" in the device's calendar: the record id of that day.
    static func key(_ date: Date) -> String {
        let parts = Day.calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// One day's sleep (hours), steps and resting heart rate (bpm).
struct MetricDay: Codable, Sendable {
    var sleep: Double = 0
    var steps: Double = 0
    var restingHeartRate: Double = 0
}

/// Today's detail for the Daily Metrics tabs, as the `metrics` record carries it.
/// Colours travel by name ("blue", "orange", …: `Theme.Metric`).
struct MetricsDetailData: Codable, Sendable {
    struct Sleep: Codable, Sendable {
        var totalMinutes = 0
        var goalMinutes = 0
        var efficiency = 0.0
        var consistency = 0.0
    }

    struct Goal: Codable, Sendable {
        var name: String
        var progress: Double
        var color: String
    }

    struct HeartRate: Codable, Sendable {
        var resting: [Double] = []
        var active: [Double] = []
        var months: [String] = []
        var highlight = 0
    }

    struct Stage: Codable, Sendable {
        var name: String
        var minutes: Int
        var color: String
    }

    struct Night: Codable, Sendable {
        var hours: Double
        var bedtime: Double
        var wake: Double
    }

    struct Vital: Codable, Sendable {
        var name: String
        var value: String
        var unit: String
        var normal: String
        var status: String
        var symbol: String
        var color: String
        var week: [Double]
    }

    struct Ring: Codable, Sendable {
        var name: String
        var value: Int
        var goal: Int
        var unit: String
        var color: String
    }

    struct Workout: Codable, Sendable {
        var name: String
        var detail: String
        var time: String
        var symbol: String
        var color: String
    }

    var sleep = Sleep()
    var activity: [Goal] = []
    var heartRate = HeartRate()
    var hypnogram: [Int] = []
    var bedtime = ""
    var wakeTime = ""
    var fellAsleepIn = 0
    var awakenings = 0
    var stageShares: [Stage] = []
    var nights: [Night] = []
    var overnight: [Vital] = []
    var activityRings: [Ring] = []
    var hourlySteps: [Int] = []
    var weekSteps: [Int] = []
    var flightsClimbed = 0
    var distanceKm = 0.0
    var workouts: [Workout] = []
    var heartToday: [Double] = []
    var vitalTrends: [Vital] = []

    // Everything below is optional (7 Dec): Apple Health only has what this person's iPhone, watch and other
    // apps actually recorded, so any of it may be missing, and older saved copies and the demo account's
    // records don't carry it at all. Each list holds only the readings that exist; nothing is filled in.

    /// Veya's sleep score for last night, on Apple's three parts (duration 50, bedtime 30, interruptions 20).
    /// Nil until there's a night and two earlier ones to compare its bedtime with.
    var sleepScore: SleepScore?
    /// Heart alerts over the last 30 days (high, low, irregular rhythm, sleep apnoea), only those that happened.
    var heartAlerts: [Alert]?
    /// More of today's activity: resting energy, stand and move minutes, cycling, swimming, effort, daylight.
    var activityMore: [Vital]?
    /// Walking speed, step length, asymmetry, double support, steadiness, stair speeds, six-minute walk.
    var mobility: [Vital]?
    /// Mindful minutes, State of Mind, noise and headphone levels, water.
    var mindHearing: [Vital]?
    /// The rings came from the watch's own summary (real goals). False: no watch rings today.
    var ringsFromWatch: Bool?

    struct SleepScore: Codable, Sendable {
        var total: Int?
        var duration: Int?
        var bedtime: Int?
        var interruptions: Int?
        /// The last 7 nights' scores, oldest first; nil for a night without one.
        var week: [Int?]?
    }

    struct Alert: Codable, Sendable {
        var name: String?
        var detail: String?
        var symbol: String?
        var color: String?
        var count: Int?
    }

    static func color(_ name: String) -> Color {
        switch name {
        case "blue": Theme.Metric.blue
        case "orange": Theme.Metric.orange
        case "purple": Theme.Metric.purple
        case "yellow": Theme.Metric.yellow
        case "red": Theme.Metric.red
        default: Theme.Metric.green
        }
    }
}

// MARK: - Forgiving decoding (7 Dec)

// Every field may be missing: a saved copy from an older version, the demo account's records, or a person
// whose devices never recorded it. A missing or unreadable field takes its empty default instead of failing
// the whole record.

extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

extension MetricDay {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(sleep: c.value(.sleep, 0), steps: c.value(.steps, 0), restingHeartRate: c.value(.restingHeartRate, 0))
    }
}

extension MetricsDetailData {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        sleep = c.value(.sleep, Sleep())
        activity = c.value(.activity, [])
        heartRate = c.value(.heartRate, HeartRate())
        hypnogram = c.value(.hypnogram, [])
        bedtime = c.value(.bedtime, "")
        wakeTime = c.value(.wakeTime, "")
        fellAsleepIn = c.value(.fellAsleepIn, 0)
        awakenings = c.value(.awakenings, 0)
        stageShares = c.value(.stageShares, [])
        nights = c.value(.nights, [])
        overnight = c.value(.overnight, [])
        activityRings = c.value(.activityRings, [])
        hourlySteps = c.value(.hourlySteps, [])
        weekSteps = c.value(.weekSteps, [])
        flightsClimbed = c.value(.flightsClimbed, 0)
        distanceKm = c.value(.distanceKm, 0)
        workouts = c.value(.workouts, [])
        heartToday = c.value(.heartToday, [])
        vitalTrends = c.value(.vitalTrends, [])
        sleepScore = c.value(.sleepScore, nil)
        heartAlerts = c.value(.heartAlerts, nil)
        activityMore = c.value(.activityMore, nil)
        mobility = c.value(.mobility, nil)
        mindHearing = c.value(.mindHearing, nil)
        ringsFromWatch = c.value(.ringsFromWatch, nil)
    }
}

extension MetricsDetailData.Sleep {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(totalMinutes: c.value(.totalMinutes, 0), goalMinutes: c.value(.goalMinutes, 0),
                  efficiency: c.value(.efficiency, 0), consistency: c.value(.consistency, 0))
    }
}

extension MetricsDetailData.HeartRate {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(resting: c.value(.resting, []), active: c.value(.active, []), months: c.value(.months, []), highlight: c.value(.highlight, 0))
    }
}

extension MetricsDetailData.Goal {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: c.value(.name, ""), progress: c.value(.progress, 0), color: c.value(.color, "green"))
    }
}

extension MetricsDetailData.Stage {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: c.value(.name, ""), minutes: c.value(.minutes, 0), color: c.value(.color, "green"))
    }
}

extension MetricsDetailData.Night {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(hours: c.value(.hours, 0), bedtime: c.value(.bedtime, 0), wake: c.value(.wake, 0))
    }
}

extension MetricsDetailData.Vital {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: c.value(.name, ""), value: c.value(.value, ""), unit: c.value(.unit, ""), normal: c.value(.normal, ""),
                  status: c.value(.status, ""), symbol: c.value(.symbol, "circle"), color: c.value(.color, "green"), week: c.value(.week, []))
    }
}

extension MetricsDetailData.Ring {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: c.value(.name, ""), value: c.value(.value, 0), goal: c.value(.goal, 0), unit: c.value(.unit, ""), color: c.value(.color, "green"))
    }
}

extension MetricsDetailData.Workout {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(name: c.value(.name, "Workout"), detail: c.value(.detail, ""), time: c.value(.time, ""), symbol: c.value(.symbol, "figure.mixed.cardio"), color: c.value(.color, "blue"))
    }
}
