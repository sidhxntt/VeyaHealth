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

    private init() {
        guard let data = try? Data(contentsOf: Self.url), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        days = saved.days
        detail = saved.detail
        // Files from before `source` was kept only ever held the server's samples.
        origin = saved.source ?? (saved.days.isEmpty ? .none : .sample)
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
            return sorted.first.flatMap { days[$0] } ?? MetricDay()
        }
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
            let cutoff = Self.key(Calendar.current.date(byAdding: .day, value: -120, to: .now) ?? .now)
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
        }
        save()
    }

    func save() {
        let saved = lock.withLock { Saved(days: days, detail: detail, source: origin) }
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(saved).write(to: Self.url, options: .atomic)
    }

    func clear() {
        lock.withLock {
            days = [:]
            detail = MetricsDetailData()
            origin = .none
        }
        try? FileManager.default.removeItem(at: Self.url)
    }

    // MARK: Helpers

    private struct Saved: Codable {
        var days: [String: MetricDay]
        var detail: MetricsDetailData
        var source: Source?
    }

    private static var url: URL { URL.applicationSupportDirectory.appending(path: "metrics.json") }

    /// "2026-11-17" in the device's calendar: the record id of that day.
    static func key(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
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
