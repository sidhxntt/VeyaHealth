import Foundation

/// One day of everything the profile relates: sleep, activity and heart rate
/// (from Apple Health, or the demo account's samples; see MetricsData), plus the user's own logs.
struct DaySnapshot: Identifiable {
    let date: Date
    let sleepHours: Double
    let steps: Double
    let restingHeartRate: Double
    let symptomNotes: Int
    let fatigue: Bool
    let dosesDue: Int
    let dosesTaken: Int

    var id: Date { date }
    var missedDose: Bool { dosesDue > 0 && dosesTaken < dosesDue }
}

/// A cross-metric finding, worded from the numbers behind it.
struct HealthInsight: Identifiable {
    let id: String
    let text: String
    let detail: String
    /// True when it relies on sleep, steps or heart rate (Daily Metrics).
    let usesSampleData: Bool

    /// Show "sample" with it: it reads Daily Metrics and those aren't the person's own yet.
    var showsSampleLabel: Bool { usesSampleData && !MetricsData.shared.isReal }
}

struct ScoreComponent: Identifiable {
    let name: String
    /// 0–1.
    let value: Double
    var id: String { name }
}

struct ProfileScore {
    /// 0–1, the mean of the components that have data.
    let overall: Double
    let components: [ScoreComponent]

    var status: String {
        switch overall {
        case 0.85...: "Excellent"
        case 0.7..<0.85: "Good"
        case 0.5..<0.7: "Fair"
        default: "Needs attention"
        }
    }
}

/// Builds the daily picture and finds relationships between metrics.
@MainActor
enum HealthProfileEngine {
    static var sleepGoalHours: Double {
        let goal = Double(MetricsSample.sleep.goalMinutes) / 60
        return goal > 0 ? goal : 8
    }
    static var stepGoal: Double { DailyGoals.steps } // Features › Daily goals (7 Dec); 10,000 by default

    /// The last `count` days, oldest first, ending today.
    static func days(count: Int, notes: [SymptomNote], medications: [Medication], ending: Date = .now) -> [DaySnapshot] {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: ending)
        return (0..<count).reversed().compactMap { offset -> DaySnapshot? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let sample = SampleDaily.values(for: day)
            let dayNotes = notes.filter { calendar.isDate($0.createdAt, inSameDayAs: day) }
            let key = Day.key(of: day, calendar: calendar)
            let due = medications.reduce(0) { $0 + $1.dueTimes(on: key).count }
            let taken = medications.reduce(0) { total, medication in
                total + medication.dueTimes(on: key).filter { medication.log(at: $0, on: key)?.takenAt != nil }.count
            }
            return DaySnapshot(
                date: day,
                sleepHours: sample.sleep,
                steps: sample.steps,
                restingHeartRate: sample.restingHeartRate,
                symptomNotes: dayNotes.count,
                fatigue: dayNotes.contains { mentionsFatigue($0.text) },
                dosesDue: due,
                dosesTaken: taken
            )
        }
    }

    /// Sleep and activity count only when they're the person's own (Apple Health): samples
    /// never move the score.
    static func score(from days: [DaySnapshot], metricsAreReal: Bool = MetricsData.shared.isReal) -> ProfileScore {
        let week = days.suffix(7)
        var components: [ScoreComponent] = []
        if metricsAreReal {
            let slept = week.map(\.sleepHours).filter { $0 > 0 }, walked = week.map(\.steps).filter { $0 > 0 }
            if !slept.isEmpty { components.append(ScoreComponent(name: "Sleep", value: min(average(slept) / max(sleepGoalHours, 1), 1))) }
            if !walked.isEmpty { components.append(ScoreComponent(name: "Activity", value: min(average(walked) / stepGoal, 1))) }
        }
        components.append(ScoreComponent(name: "Symptoms", value: Double(week.filter { $0.symptomNotes == 0 }.count) / Double(max(week.count, 1))))
        let due = week.reduce(0) { $0 + $1.dosesDue }
        if due > 0 {
            let taken = week.reduce(0) { $0 + $1.dosesTaken }
            components.append(ScoreComponent(name: "Medicines", value: Double(taken) / Double(due)))
        }
        return ProfileScore(overall: average(components.map(\.value)), components: components)
    }

    /// Strongest relationships first: ones built on the user's own logs, then sample-only ones.
    /// With no Daily Metrics at all (nothing from Apple Health, no samples), the ones that read them are left out.
    static func insights(from days: [DaySnapshot], metrics: MetricsData.Source = MetricsData.shared.source) -> [HealthInsight] {
        var found: [HealthInsight] = []

        // Sleep on fatigue days.
        let fatigueDays = days.filter(\.fatigue)
        let otherDays = days.filter { !$0.fatigue }
        if fatigueDays.count >= 2, otherDays.count >= 3 {
            let onFatigue = average(fatigueDays.map(\.sleepHours)), otherwise = average(otherDays.map(\.sleepHours))
            if abs(otherwise - onFatigue) >= 0.25 {
                found.append(HealthInsight(
                    id: "sleep-fatigue",
                    text: "Your sleep duration was \(onFatigue < otherwise ? "lower" : "higher") on the \(spelled(fatigueDays.count)) days when fatigue was logged",
                    detail: "\(hours(onFatigue)) on those days, against \(hours(otherwise)) on the others.",
                    usesSampleData: true
                ))
            }
        }

        // Steps on symptom days.
        let symptomDays = days.filter { $0.symptomNotes > 0 }
        let clearDays = days.filter { $0.symptomNotes == 0 }
        if symptomDays.count >= 2, clearDays.count >= 3 {
            let difference = average(clearDays.map(\.steps)) - average(symptomDays.map(\.steps))
            if abs(difference) >= 1000 {
                found.append(HealthInsight(
                    id: "steps-symptoms",
                    text: "You walked \(difference > 0 ? "less" : "more") on days you logged symptoms",
                    detail: "About \(Int(abs(difference)).formatted()) \(difference > 0 ? "fewer" : "more") steps than on symptom-free days.",
                    usesSampleData: true
                ))
            }
        }

        // Symptoms on days with a missed dose (both from the user's own logs).
        let doseDays = days.filter { $0.dosesDue > 0 }
        let missed = doseDays.filter(\.missedDose), complete = doseDays.filter { !$0.missedDose }
        if missed.count >= 2, complete.count >= 2 {
            let missedRate = rate(missed) { $0.symptomNotes > 0 }, completeRate = rate(complete) { $0.symptomNotes > 0 }
            if missedRate - completeRate >= 0.25 {
                found.append(HealthInsight(
                    id: "doses-symptoms",
                    text: "Symptoms were logged more often on days you missed a dose",
                    detail: "\(percent(missedRate)) of those days, against \(percent(completeRate)) when every dose was taken.",
                    usesSampleData: false
                ))
            }
        }

        // Resting heart rate after short nights.
        let pairs = zip(days, days.dropFirst()).map { (night: $0.sleepHours, nextRHR: $1.restingHeartRate) }
        let short = pairs.filter { $0.night < 6.5 }, rested = pairs.filter { $0.night >= 6.5 }
        if short.count >= 2, rested.count >= 3 {
            let difference = average(short.map(\.nextRHR)) - average(rested.map(\.nextRHR))
            if difference >= 1.5 {
                found.append(HealthInsight(
                    id: "rhr-sleep",
                    text: "After nights under 6½ hours, your resting heart rate ran higher the next day",
                    detail: "About \(Int(difference.rounded())) bpm above mornings after longer sleep.",
                    usesSampleData: true
                ))
            }
        }

        // Sleep after active days.
        let activePairs = zip(days, days.dropFirst()).map { (steps: $0.steps, nextSleep: $1.sleepHours) }
        let active = activePairs.filter { $0.steps >= 9000 }, quiet = activePairs.filter { $0.steps < 9000 }
        if active.count >= 2, quiet.count >= 3 {
            let difference = average(active.map(\.nextSleep)) - average(quiet.map(\.nextSleep))
            if abs(difference) >= 0.2 {
                found.append(HealthInsight(
                    id: "sleep-activity",
                    text: "You slept \(difference > 0 ? "longer" : "less") after your more active days",
                    detail: "\(hours(average(active.map(\.nextSleep)))) after 9,000+ steps, against \(hours(average(quiet.map(\.nextSleep)))) otherwise.",
                    usesSampleData: true
                ))
            }
        }

        if metrics == .none { found.removeAll(where: \.usesSampleData) }

        // Insights touching the user's own logs lead.
        let ownLogs: Set<String> = ["sleep-fatigue", "steps-symptoms", "doses-symptoms"]
        found.sort { ownLogs.contains($0.id) && !ownLogs.contains($1.id) }

        if found.isEmpty {
            found.append(HealthInsight(
                id: "empty",
                text: "Keep logging symptoms and doses to see how they connect",
                detail: "Insights appear once there are a few days to compare.",
                usesSampleData: false
            ))
        }
        return found
    }

    /// Exactly `count` cards for the carousel: cross-metric insights first, then
    /// this week's summaries to fill the rest.
    static func cards(from days: [DaySnapshot], score: ProfileScore, goalCount: Int, count: Int = 5,
                      metrics: MetricsData.Source = MetricsData.shared.source) -> [HealthInsight] {
        var correlations = insights(from: days, metrics: metrics).filter { $0.id != "empty" }
        if let mixed = disagreement(score) { correlations.insert(mixed, at: 0) }
        let week = Array(days.suffix(7))
        var summaries: [HealthInsight] = []

        let clear = week.filter { $0.symptomNotes == 0 }.count
        let notes = week.reduce(0) { $0 + $1.symptomNotes }
        summaries.append(HealthInsight(
            id: "summary-symptoms",
            text: "You had \(spelled(clear)) symptom-free \(clear == 1 ? "day" : "days") this week",
            detail: notes == 0 ? "No symptom notes in the last 7 days." : "\(notes) symptom \(notes == 1 ? "note" : "notes") logged in the last 7 days.",
            usesSampleData: false
        ))

        let due = week.reduce(0) { $0 + $1.dosesDue }
        if due > 0 {
            let taken = week.reduce(0) { $0 + $1.dosesTaken }
            summaries.append(HealthInsight(
                id: "summary-doses",
                text: "You took \(taken) of \(due) medicine doses this week",
                detail: "\(percent(Double(taken) / Double(due))) of scheduled doses logged as taken.",
                usesSampleData: false
            ))
        }

        let sleep = average(week.map(\.sleepHours))
        summaries.append(HealthInsight(
            id: "summary-sleep",
            text: "You averaged \(hours(sleep)) of sleep a night this week",
            detail: "\(percent(min(sleep / sleepGoalHours, 1))) of your \(Int(sleepGoalHours))h goal.",
            usesSampleData: true
        ))

        let steps = average(week.map(\.steps))
        summaries.append(HealthInsight(
            id: "summary-steps",
            text: "You averaged \(Int(steps.rounded()).formatted()) steps a day this week",
            detail: "\(percent(min(steps / stepGoal, 1))) of \(Int(stepGoal).formatted()) a day.",
            usesSampleData: true
        ))

        let goalText: String = switch goalCount {
        case 0: "Set a goal to give your health score a target"
        case 1: "You have one goal set"
        default: "You have \(spelled(goalCount)) goals and checks set"
        }
        summaries.append(HealthInsight(
            id: "summary-goals",
            text: goalText,
            // Not "your overall score": that name belongs to the Health Profile's score (CrossProfile), a different number.
            detail: "This week's sleep, activity, symptoms and medicines come to \(percent(score.overall)), rated \(score.status.lowercased()). Your Health Profile score is worked out separately.",
            usesSampleData: false
        ))

        let heartRate = average(week.map(\.restingHeartRate))
        summaries.append(HealthInsight(
            id: "summary-rhr",
            text: "Your resting heart rate averaged \(Int(heartRate.rounded())) bpm this week",
            detail: "Lower usually means better recovery.",
            usesSampleData: true
        ))

        if metrics == .none { summaries.removeAll(where: \.usesSampleData) }
        return Array((correlations + summaries).prefix(count))
    }

    /// When the parts of the score pull opposite ways (one strong, one weak), the overall number
    /// nets them out and hides both. This says so, naming the two.
    static func disagreement(_ score: ProfileScore) -> HealthInsight? {
        guard let best = score.components.max(by: { $0.value < $1.value }),
              let worst = score.components.min(by: { $0.value < $1.value }),
              best.value >= 0.8, worst.value <= 0.4, best.name != worst.name else { return nil }
        return HealthInsight(
            id: "mixed-signals",
            // "Symptoms are", "Sleep is": the names are plural or not (it read "Symptoms is going well", 18 Dec).
            text: "\(best.name) \(best.name.hasSuffix("s") ? "are" : "is") going well, but \(worst.name.lowercased()) \(worst.name.hasSuffix("s") ? "need" : "needs") a look",
            detail: "This week's score averages them out: \(best.name.lowercased()) at \(percent(best.value)), \(worst.name.lowercased()) at \(percent(worst.value)).",
            usesSampleData: false
        )
    }

    // MARK: Helpers

    private static let fatigueWords = ["tired", "fatigue", "exhaust", "sleepy", "drained", "low energy", "no energy", "worn out", "lethargic"]

    static func mentionsFatigue(_ text: String) -> Bool {
        let lower = text.lowercased()
        return fatigueWords.contains { lower.contains($0) }
    }

    static func average(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    private static func rate(_ days: [DaySnapshot], _ matches: (DaySnapshot) -> Bool) -> Double {
        days.isEmpty ? 0 : Double(days.filter(matches).count) / Double(days.count)
    }

    static func hours(_ value: Double) -> String {
        let totalMinutes = Int((value * 60).rounded())
        return "\(totalMinutes / 60)h \(totalMinutes % 60)m"
    }

    private static func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

    private static func spelled(_ count: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .spellOut
        return formatter.string(from: count as NSNumber) ?? "\(count)"
    }
}

/// Daily sleep, steps and resting heart rate from `MetricsData`: Apple Health once it's
/// connected on this iPhone, otherwise the demo account's sample days (which never look at
/// the user's logs, so nothing they hold can fake a relationship with them). Ask
/// `isReal` before treating them as the person's own.
enum SampleDaily {
    /// The numbers are the person's own (Apple Health), not samples.
    static var isReal: Bool { MetricsData.shared.isReal }

    static func values(for date: Date) -> (sleep: Double, steps: Double, restingHeartRate: Double) {
        let day = MetricsData.shared.day(date)
        return (day.sleep, day.steps, day.restingHeartRate)
    }
}
