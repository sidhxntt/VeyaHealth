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

    /// Resting heart rate's value, found by name (the list holds only what Apple Health had, so it may not be
    /// first or there at all); "–" without one.
    static var restingHeartRate: String { data.vitalTrends.first { $0.name == "Resting heart rate" }?.value ?? "–" }

    /// Resting heart rate is in Apple Health.
    static var hasRestingHeartRate: Bool { data.vitalTrends.contains { $0.name == "Resting heart rate" } }

    /// The vitals that carry a judgement and aren't in their usual range.
    static var vitalsOutOfRange: Int {
        data.vitalTrends.filter { !$0.status.isEmpty && $0.status != "Normal" && $0.status != "OK" }.count
    }

    // MARK: Everything else Apple Health has (7 Dec; each only when it's there)

    /// Veya's sleep score for last night, nil until there's a night with two before it. Apple Health's reading
    /// works it out with the week's scores; anything else that has last night (the demo account's records, a
    /// copy saved before the score existed) gets it worked out here from the same numbers, without the week.
    static var sleepScore: SleepScoreSummary? {
        if let score = data.sleepScore, let total = score.total {
            return SleepScoreSummary(total: total, duration: score.duration ?? 0, bedtime: score.bedtime ?? 0,
                                     interruptions: score.interruptions ?? 0, week: score.week ?? [])
        }
        let nights = data.nights.filter { $0.hours > 0 }
        guard data.sleep.totalMinutes > 0, let last = nights.last, nights.count >= 3 else { return nil }
        let awake = Double(data.stageShares.first { $0.name == "Awake" }?.minutes ?? 0)
        let parts = SleepScoring.parts(asleepMinutes: Double(data.sleep.totalMinutes), goalMinutes: data.sleep.goalMinutes,
                                       bedtime: last.bedtime, earlierBedtimes: nights.dropLast().map(\.bedtime),
                                       awakeMinutes: awake, awakenings: data.awakenings)
        return SleepScoreSummary(total: parts.duration + parts.bedtime + parts.interruptions, duration: parts.duration,
                                 bedtime: parts.bedtime, interruptions: parts.interruptions, week: [])
    }

    /// Heart alerts in the last 30 days that happened.
    static var heartAlerts: [HeartAlert] {
        (data.heartAlerts ?? []).compactMap { alert in
            guard let name = alert.name, let count = alert.count, count > 0 else { return nil }
            return HeartAlert(name: name, detail: alert.detail ?? "", symbol: alert.symbol ?? "heart.fill",
                              color: MetricsDetailData.color(alert.color ?? "red"), count: count)
        }
    }

    static var activityMore: [VitalTrend] { vitals(data.activityMore ?? []) }
    static var mobility: [VitalTrend] { vitals(data.mobility ?? []) }
    static var mindHearing: [VitalTrend] { vitals(data.mindHearing ?? []) }

    /// The rings came from the watch with its real goals. Older copies and the demo don't say: they had rings.
    static var ringsFromWatch: Bool { (data.ringsFromWatch ?? true) && !data.activityRings.isEmpty }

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
            || !(data.activityMore ?? []).isEmpty || !(data.mobility ?? []).isEmpty
    }

    static var hasVitals: Bool {
        !data.vitalTrends.isEmpty || data.heartToday.contains { $0 > 0 } || !(data.heartAlerts ?? []).isEmpty || !(data.mindHearing ?? []).isEmpty
    }

    static var hasAnything: Bool { hasSleep || hasActivity || hasVitals }
}

/// The sleep score's three parts, on Apple's weights: duration 50 (asleep against the goal), bedtime 30 (how
/// close the bedtime was to the usual one, the median of the nights before: within half an hour full, two hours
/// off none), interruptions 20 (the share of the night awake, and times woken beyond two). Bedtimes are on the
/// sleep clock (hours, running past 24).
enum SleepScoring {
    static func parts(asleepMinutes: Double, goalMinutes: Int, bedtime: Double, earlierBedtimes: [Double],
                      awakeMinutes: Double, awakenings: Int) -> (duration: Int, bedtime: Int, interruptions: Int) {
        let goal = Double(max(goalMinutes, 60))
        let duration = Int((50 * min(1, asleepMinutes / goal)).rounded())
        let sorted = earlierBedtimes.sorted()
        let usual = sorted.isEmpty ? bedtime : sorted[sorted.count / 2]
        let off = abs(bedtime - usual)
        let bedtimePoints = Int((30 * min(1, max(0, 1 - (off - 0.5) / 1.5))).rounded())
        let awakeShare = awakeMinutes / max(asleepMinutes + awakeMinutes, 1)
        let interruptions = Int((20 * min(1, max(0, 1 - awakeShare * 3 - Double(max(0, awakenings - 2)) * 0.05))).rounded())
        return (duration, bedtimePoints, interruptions)
    }
}

/// Last night's sleep score and its three parts (out of 50, 30 and 20).
struct SleepScoreSummary {
    let total: Int
    let duration: Int
    let bedtime: Int
    let interruptions: Int
    /// The last 7 nights, oldest first; nil for a night without a score.
    let week: [Int?]

    /// Apple's bands: Very low to 40, Low to 60, OK to 80, High to 95, then Excellent.
    var band: String {
        switch total {
        case 96...: "Excellent"
        case 81...95: "High"
        case 61...80: "OK"
        case 41...60: "Low"
        default: "Very low"
        }
    }

    var color: Color {
        switch total {
        case 81...: Theme.Metric.green
        case 61...80: Theme.Metric.blue
        case 41...60: Theme.Metric.yellow
        default: Theme.Metric.orange
        }
    }
}

/// An Apple Watch heart alert that happened in the last 30 days.
struct HeartAlert: Identifiable {
    let name: String
    let detail: String
    let symbol: String
    let color: Color
    let count: Int
    var id: String { name }
}

/// "11:30 PM" for a time on the sleep clock (hours, possibly past 24).
func sleepClock(_ hours: Double) -> String {
    var h = Int(hours) % 24
    let m = Int(((hours - floor(hours)) * 60).rounded()) % 60
    let suffix = h < 12 ? "AM" : "PM"
    h = h % 12 == 0 ? 12 : h % 12
    return String(format: "%d:%02d %@", h, m, suffix)
}
