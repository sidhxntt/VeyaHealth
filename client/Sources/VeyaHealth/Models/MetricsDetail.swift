import SwiftUI

// The Sleep, Activity and Vitals tabs' numbers, read from `MetricsData` (the
// backend's `metrics` record): the demo account's sample data until Apple Health
// is connected.

/// One night in the last week.
struct SleepNight: Identifiable {
    let id: Int
    /// Hours asleep.
    let hours: Double
    /// Lights out, in hours on a clock that runs past midnight: 23.5 is 11:30 PM,
    /// 24.25 is 12:15 AM.
    let bedtime: Double
    /// Woke up, on the same clock: 30.75 is 6:45 AM.
    let wake: Double
}

/// A sleep stage's share of last night.
struct SleepStageShare: Identifiable {
    let name: String
    let minutes: Int
    let color: Color
    var id: String { name }
}

/// Something measured during sleep or through the day, with its last week.
struct VitalTrend: Identifiable {
    let name: String
    let value: String
    let unit: String
    let normal: String
    let status: String
    let symbol: String
    let color: Color
    /// The last 7 days, oldest first.
    let week: [Double]
    var id: String { name }
}

/// A logged workout.
struct WorkoutEntry: Identifiable {
    let name: String
    let detail: String
    let time: String
    let symbol: String
    let color: Color
    var id: String { name + time }
}

/// One of the three activity rings.
struct ActivityRing: Identifiable {
    let name: String
    let value: Int
    let goal: Int
    let unit: String
    let color: Color
    var id: String { name }
    var progress: Double { goal > 0 ? Double(value) / Double(goal) : 0 }
}

extension MetricsSample {
    private static var data: MetricsDetailData { MetricsData.shared.snapshot }

    private static func vitals(_ list: [MetricsDetailData.Vital]) -> [VitalTrend] {
        list.map {
            VitalTrend(name: $0.name, value: $0.value, unit: $0.unit, normal: $0.normal, status: $0.status, symbol: $0.symbol,
                       color: MetricsDetailData.color($0.color), week: $0.week)
        }
    }

    // MARK: Sleep

    static var bedtime: String { data.bedtime }
    static var wakeTime: String { data.wakeTime }
    /// Minutes from lights out to asleep.
    static var fellAsleepIn: Int { data.fellAsleepIn }
    static var awakenings: Int { data.awakenings }

    static var stageShares: [SleepStageShare] {
        data.stageShares.map { SleepStageShare(name: $0.name, minutes: $0.minutes, color: MetricsDetailData.color($0.color)) }
    }

    /// The last 7 nights, oldest first; the last one is last night.
    static var nights: [SleepNight] {
        data.nights.enumerated().map { SleepNight(id: $0, hours: $1.hours, bedtime: $1.bedtime, wake: $1.wake) }
    }

    /// Measured overnight.
    static var overnight: [VitalTrend] { vitals(data.overnight) }

    // MARK: Activity

    static var activityRings: [ActivityRing] {
        data.activityRings.map { ActivityRing(name: $0.name, value: $0.value, goal: $0.goal, unit: $0.unit, color: MetricsDetailData.color($0.color)) }
    }

    /// Steps per hour today, midnight first.
    static var hourlySteps: [Int] { data.hourlySteps }

    /// Daily steps for the last 7 days, oldest first.
    static var weekSteps: [Int] { data.weekSteps }
    static var flightsClimbed: Int { data.flightsClimbed }
    static var distanceKm: Double { data.distanceKm }

    static var workouts: [WorkoutEntry] {
        data.workouts.map { WorkoutEntry(name: $0.name, detail: $0.detail, time: $0.time, symbol: $0.symbol, color: MetricsDetailData.color($0.color)) }
    }

    // MARK: Vitals

    /// Heart rate through today, one reading an hour, midnight first.
    static var heartToday: [Double] { data.heartToday }

    static var vitalTrends: [VitalTrend] { vitals(data.vitalTrends) }

    /// The first vital is resting heart rate; "–" before any data arrives.
    static var restingHeartRate: String { data.vitalTrends.first?.value ?? "–" }

    /// One of the rings (0 Move, 1 Exercise, 2 Stand), or an empty one before any data arrives.
    static func ring(_ index: Int) -> ActivityRing {
        let rings = activityRings
        return rings.indices.contains(index) ? rings[index] : ActivityRing(name: "", value: 0, goal: 0, unit: "", color: Theme.Metric.orange)
    }

    // MARK: Is there anything to show

    // Before Apple Health is connected there's nothing at all, and once it is, a tab can still
    // have nothing (no watch worn at night, heart rate not shared). Each tab asks before it draws,
    // so an empty tab says so instead of showing a screenful of zeros.

    static var hasSleep: Bool {
        sleep.totalMinutes > 0 || data.nights.contains { $0.hours > 0 } || !data.overnight.isEmpty
    }

    static var hasActivity: Bool {
        data.activityRings.contains { $0.value > 0 } || data.weekSteps.contains { $0 > 0 } || data.hourlySteps.contains { $0 > 0 }
            || !data.workouts.isEmpty || data.distanceKm > 0 || data.flightsClimbed > 0
    }

    static var hasVitals: Bool {
        !data.vitalTrends.isEmpty || data.heartToday.contains { $0 > 0 }
    }

    static var hasAnything: Bool { hasSleep || hasActivity || hasVitals }
}

/// "11:30 PM" for a time on the sleep clock (hours, possibly past 24).
func sleepClock(_ hours: Double) -> String {
    var h = Int(hours) % 24
    let m = Int(((hours - floor(hours)) * 60).rounded()) % 60
    let suffix = h < 12 ? "AM" : "PM"
    h = h % 12 == 0 ? 12 : h % 12
    return String(format: "%d:%02d %@", h, m, suffix)
}
