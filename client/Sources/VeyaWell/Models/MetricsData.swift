import Foundation
import SwiftUI

/// Watch and Apple Health numbers, as the backend sends them: one `metric_day` record
/// per date (sleep, steps, resting heart rate) and one `metrics` record with today's
/// detail (rings, last night, vitals, workouts). Until HealthKit is wired up these are
/// the demo account's sample numbers (server/app/seed). Read-only on the device: the
/// app never writes them back. TODO(healthkit): read Apple Health on the device and
/// push `metric_day` / `metrics` instead.
///
/// Kept in Application Support so the app opens with them offline. Reads come from
/// any thread (the Health Profile builds off the main actor), so access is locked.
final class MetricsData: @unchecked Sendable {
    static let shared = MetricsData()

    private let lock = NSLock()
    private var days: [String: MetricDay] = [:]
    private var detail = MetricsDetailData()

    private init() {
        guard let data = try? Data(contentsOf: Self.url), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        days = saved.days
        detail = saved.detail
    }

    // MARK: Reading

    var snapshot: MetricsDetailData { lock.withLock { detail } }

    /// The day's numbers; a day with none carries the closest earlier reading (or
    /// the earliest one), the way a watch shows its last sync.
    func day(_ date: Date) -> MetricDay {
        let key = Self.key(date)
        return lock.withLock {
            if let day = days[key] { return day }
            let sorted = days.keys.sorted()
            if let earlier = sorted.last(where: { $0 < key }) { return days[earlier] ?? MetricDay() }
            return sorted.first.flatMap { days[$0] } ?? MetricDay()
        }
    }

    // MARK: Writing (SyncEngine)

    /// A server record; nil payload removes it. Returns whether it was one of these kinds.
    @discardableResult
    func apply(kind: String, id: String, payload: JSON?) -> Bool {
        switch kind {
        case "metric_day":
            let day = payload.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.flatMap { try? JSONDecoder().decode(MetricDay.self, from: $0) }
            lock.withLock { days[id] = day }
        case "metrics":
            let detail = payload.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.flatMap { try? JSONDecoder().decode(MetricsDetailData.self, from: $0) }
            lock.withLock { self.detail = detail ?? MetricsDetailData() }
        default:
            return false
        }
        return true
    }

    func save() {
        let saved = lock.withLock { Saved(days: days, detail: detail) }
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(saved).write(to: Self.url, options: .atomic)
    }

    func clear() {
        lock.withLock {
            days = [:]
            detail = MetricsDetailData()
        }
        try? FileManager.default.removeItem(at: Self.url)
    }

    // MARK: Helpers

    private struct Saved: Codable {
        var days: [String: MetricDay]
        var detail: MetricsDetailData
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
