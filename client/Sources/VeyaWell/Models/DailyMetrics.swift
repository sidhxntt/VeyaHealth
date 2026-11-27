import SwiftUI

// Daily Metrics data. The numbers come from the backend (MetricsData): the demo
// account's sample data until HealthKit is wired up.

enum MetricsTab: String, CaseIterable, Identifiable {
    case overview, sleep, activity, vitals

    var id: Self { self }

    var title: String {
        switch self {
        case .overview: "Overview"
        case .sleep: "Sleep"
        case .activity: "Activity"
        case .vitals: "Vitals"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "circle.grid.cross"
        case .sleep: "moon"
        case .activity: "flame"
        case .vitals: "cross"
        }
    }
}

struct SleepSummary {
    var totalMinutes: Int
    var goalMinutes: Int
    /// Time asleep ÷ time in bed.
    var efficiency: Double
    var consistency: Double

    /// Total sleep ÷ goal.
    var achieved: Double { goalMinutes > 0 ? Double(totalMinutes) / Double(goalMinutes) : 0 }
}

struct ActivityGoal: Identifiable {
    let name: String
    let progress: Double
    let color: Color
    var id: String { name }
}

struct HeartRatePoint: Identifiable {
    let index: Int
    let resting: Double
    let active: Double
    var id: Int { index }
}

/// "7h 42m"; "9h" when there are no spare minutes, "42m" under an hour.
func formatDuration(minutes: Int) -> String {
    let h = minutes / 60, m = minutes % 60
    if h == 0 { return "\(m)m" }
    return m == 0 ? "\(h)h" : "\(h)h \(m)m"
}

/// The Daily Metrics numbers the screens show, read from `MetricsData` (the backend's
/// `metrics` record). See MetricsDetail.swift for the Sleep, Activity and Vitals tabs.
enum MetricsSample {
    static var sleep: SleepSummary {
        let sleep = MetricsData.shared.snapshot.sleep
        return SleepSummary(totalMinutes: sleep.totalMinutes, goalMinutes: sleep.goalMinutes, efficiency: sleep.efficiency, consistency: sleep.consistency)
    }

    static var activity: [ActivityGoal] {
        MetricsData.shared.snapshot.activity.map {
            ActivityGoal(name: $0.name, progress: $0.progress, color: MetricsDetailData.color($0.color))
        }
    }

    /// Two points a month.
    static var heartRate: [HeartRatePoint] {
        let heart = MetricsData.shared.snapshot.heartRate
        return zip(heart.resting, heart.active).enumerated().map { HeartRatePoint(index: $0, resting: $1.0, active: $1.1) }
    }

    static var heartRateMonths: [String] { MetricsData.shared.snapshot.heartRate.months }
    /// The highlighted point.
    static var heartRateHighlight: Int { MetricsData.shared.snapshot.heartRate.highlight }

    /// Last night, one stage per 15 minutes: 0 deep, 1 core, 2 REM, 3 awake.
    static var hypnogram: [Int] { MetricsData.shared.snapshot.hypnogram }
}
