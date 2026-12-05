import Foundation
import HealthKit

// Daily Metrics from Apple Health: sleep, steps and resting heart rate for each day, and today's
// detail (rings, last night's stages, vitals, workouts). Read on this iPhone once the person taps
// Connect in Daily Metrics, then again whenever the app opens (CheckEngine.run) and in the
// background refresh (CheckEngine.runInBackground). What's read goes into `MetricsData` as the same
// `metric_day` / `metrics` shapes the backend's samples use, marked as the person's own, so every
// screen reads it the same way. Nothing here leaves the iPhone. See DESIGN.md › Daily Metrics.

enum HealthReadings {
    /// What connecting found.
    enum Outcome: Sendable, Equatable {
        /// Something came back: the numbers are the person's own now.
        case connected
        /// Asked, but nothing could be read. iOS never says whether reading was refused, so this
        /// covers both "no watch data yet" and "turned off in Settings".
        case noData
        /// No Apple Health on this device (an iPad, or restricted).
        case unavailable
        /// The request itself failed.
        case failed
    }

    /// Device-only: this iPhone has shown Apple Health's sheet for these reads. Each iPhone asks for its own.
    static let askedKey = "metrics.health.asked"
    /// Device-only: when Apple Health was last read, as seconds since 1970.
    static let refreshedKey = "metrics.health.refreshed"
    /// Device-only: the last outcome, so Daily Metrics can say when nothing could be read.
    static let outcomeKey = "metrics.health.outcome"

    private static let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static var asked: Bool { UserDefaults.standard.bool(forKey: askedKey) }

    /// Nothing could be read at the last try (likely turned off in Settings › Health).
    static var lastFoundNothing: Bool { UserDefaults.standard.string(forKey: outcomeKey) == "noData" }

    /// Read again when connected here, Daily Metrics is on, and it's been ten minutes.
    @MainActor static var isDue: Bool {
        guard isAvailable, asked, UserDefaults.standard.bool(forKey: ProfileKeys.watchConnected) else { return false }
        let last = UserDefaults.standard.double(forKey: refreshedKey)
        return Date.now.timeIntervalSince1970 - last > 600
    }

    private static var quantityReads: [HKQuantityTypeIdentifier] {
        [.stepCount, .restingHeartRate, .heartRate, .activeEnergyBurned, .appleExerciseTime, .distanceWalkingRunning, .flightsClimbed,
         .heartRateVariabilitySDNN, .oxygenSaturation, .respiratoryRate]
    }

    private static var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>(quantityReads.map { HKQuantityType($0) })
        types.insert(HKCategoryType(.sleepAnalysis))
        types.insert(HKCategoryType(.appleStandHour))
        types.insert(HKObjectType.activitySummaryType())
        types.insert(HKObjectType.workoutType())
        return types
    }

    /// Shows Apple Health's sheet (once per iPhone), then reads. The person taps Connect first.
    @MainActor
    static func connect() async -> Outcome {
        guard isAvailable else { return remember(.unavailable) }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
        } catch {
            return remember(.failed)
        }
        UserDefaults.standard.set(true, forKey: askedKey)
        return await refresh(force: true)
    }

    /// Reads Apple Health into `MetricsData`. Returns `.connected` when anything came back. Does
    /// nothing (and returns `.noData`) before this iPhone has asked, or while Daily Metrics is off;
    /// turning it off forgets what was read.
    @MainActor
    @discardableResult
    static func refresh(force: Bool = false) async -> Outcome {
        guard UserDefaults.standard.bool(forKey: ProfileKeys.watchConnected) || force else {
            MetricsData.shared.forgetAppleHealth()
            return .noData
        }
        guard isAvailable else { return remember(.unavailable) }
        guard asked else { return .noData }
        let goalMinutes = Int(((UserProfile.current.sleepWindow ?? 8) * 60).rounded())
        let read = await Reader(store: store).read(sleepGoalMinutes: goalMinutes)
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: refreshedKey)
        // Locked phones can't read Apple Health (its data is protected): keep what's there.
        guard read.found else {
            if read.locked { return MetricsData.shared.isReal ? .connected : .noData }
            return remember(.noData)
        }
        MetricsData.shared.record(days: read.days, detail: read.detail)
        return remember(.connected)
    }

    private static func remember(_ outcome: Outcome) -> Outcome {
        let raw = switch outcome {
        case .connected: "connected"
        case .noData: "noData"
        case .unavailable: "unavailable"
        case .failed: "failed"
        }
        UserDefaults.standard.set(raw, forKey: outcomeKey)
        return outcome
    }
}

// MARK: - Reading

/// One pass over Apple Health. Plain values out, so it can run off the main actor.
private struct Reader: Sendable {
    let store: HKHealthStore

    struct Result: Sendable {
        var days: [String: MetricDay] = [:]
        var detail = MetricsDetailData()
        /// Anything at all came back.
        var found = false
        /// The phone was locked, so nothing could be read.
        var locked = false
    }

    private var calendar: Calendar { Calendar.current }

    func read(sleepGoalMinutes: Int) async -> Result {
        var result = Result()
        let now = Date.now
        let today = calendar.startOfDay(for: now)
        let historyStart = calendar.date(byAdding: .day, value: -120, to: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now

        // Daily series.
        let steps = await daily(.stepCount, .count(), options: .cumulativeSum, from: historyStart, to: tomorrow, locked: &result.locked)
        // Heart rate goes back seven months for the months chart; the days kept stop at 120.
        let monthsStart = calendar.date(byAdding: .month, value: -7, to: today) ?? historyStart
        let resting = await daily(.restingHeartRate, .count().unitDivided(by: .minute()), options: .discreteAverage, from: monthsStart, to: tomorrow, locked: &result.locked)
        let heart = await daily(.heartRate, .count().unitDivided(by: .minute()), options: .discreteAverage, from: monthsStart, to: tomorrow, locked: &result.locked)
        let nights = await sleep(from: calendar.date(byAdding: .hour, value: -12, to: historyStart) ?? historyStart, to: now, locked: &result.locked)

        let first = MetricsData.key(historyStart), last = MetricsData.key(now)
        let keys = Set(steps.keys).union(resting.keys).union(nights.keys).filter { $0 >= first && $0 <= last }
        for key in keys {
            result.days[key] = MetricDay(sleep: (nights[key]?.asleepMinutes ?? 0) / 60, steps: steps[key] ?? 0, restingHeartRate: resting[key] ?? 0)
        }
        result.found = !keys.isEmpty

        // Today's detail.
        var detail = MetricsDetailData()
        let todayKey = MetricsData.key(now)
        let lastNight = nights[todayKey]
        if let lastNight {
            detail.sleep = .init(totalMinutes: Int(lastNight.asleepMinutes.rounded()), goalMinutes: sleepGoalMinutes,
                                 efficiency: lastNight.inBedMinutes > 0 ? min(lastNight.asleepMinutes / lastNight.inBedMinutes, 1) : 0,
                                 consistency: consistency(nights, endingOn: today))
            detail.hypnogram = lastNight.hypnogram
            detail.bedtime = lastNight.start.formatted(date: .omitted, time: .shortened)
            detail.wakeTime = lastNight.end.formatted(date: .omitted, time: .shortened)
            detail.awakenings = lastNight.awakenings
            detail.stageShares = [
                .init(name: "Deep", minutes: Int(lastNight.deep.rounded()), color: "green"),
                .init(name: "Core", minutes: Int(lastNight.core.rounded()), color: "yellow"),
                .init(name: "REM", minutes: Int(lastNight.rem.rounded()), color: "purple"),
                .init(name: "Awake", minutes: Int(lastNight.awake.rounded()), color: "orange"),
            ].filter { $0.minutes > 0 }
        } else {
            detail.sleep = .init(totalMinutes: 0, goalMinutes: sleepGoalMinutes, efficiency: 0, consistency: 0)
        }
        // One entry per night of the week, oldest first, so a night's place in the list is its weekday;
        // a night with nothing recorded stays at zero rather than being left out.
        detail.nights = (0..<7).reversed().map { offset -> MetricsDetailData.Night in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today), let night = nights[MetricsData.key(day)] else {
                return .init(hours: 0, bedtime: 0, wake: 0)
            }
            return .init(hours: night.asleepMinutes / 60, bedtime: clock(night.start), wake: clock(night.end))
        }

        // Activity: the rings from Apple's summary, steps by the hour, the week.
        let summary = await activitySummary(on: now)
        var move = summary?.move ?? 0
        if summary == nil { move = await total(.activeEnergyBurned, .kilocalorie(), from: today, to: now) ?? 0 }
        var exercise = summary?.exercise ?? 0
        if summary == nil { exercise = await total(.appleExerciseTime, .minute(), from: today, to: now) ?? 0 }
        let stand = summary?.stand ?? 0
        let moveGoal = summary?.moveGoal ?? 500, exerciseGoal = summary?.exerciseGoal ?? 30, standGoal = summary?.standGoal ?? 12
        let distance = (await total(.distanceWalkingRunning, .meterUnit(with: .kilo), from: today, to: now)) ?? 0
        let flights = (await total(.flightsClimbed, .count(), from: today, to: now)) ?? 0
        let stepsToday = steps[todayKey] ?? 0
        detail.activityRings = [
            .init(name: "Move", value: Int(move.rounded()), goal: Int(moveGoal.rounded()), unit: "kcal", color: "orange"),
            .init(name: "Exercise", value: Int(exercise.rounded()), goal: Int(exerciseGoal.rounded()), unit: "min", color: "green"),
            .init(name: "Stand", value: Int(stand.rounded()), goal: Int(standGoal.rounded()), unit: "h", color: "blue"),
        ]
        func share(_ value: Double, _ goal: Double) -> Double { goal > 0 ? min(value / goal, 1.5) : 0 }
        detail.activity = [
            .init(name: "Steps", progress: share(stepsToday, 10_000), color: "blue"),
            .init(name: "Active\nenergy", progress: share(move, moveGoal), color: "orange"),
            .init(name: "Exercise\ntime", progress: share(exercise, exerciseGoal), color: "purple"),
            .init(name: "Stand\nhours", progress: share(stand, standGoal), color: "red"),
            .init(name: "Distance", progress: share(distance, 8), color: "yellow"),
        ]
        detail.hourlySteps = await hourly(.stepCount, .count(), options: .cumulativeSum, on: today, now: now).map { Int($0.rounded()) }
        detail.weekSteps = (0..<7).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: today) ?? today
            return Int((steps[MetricsData.key(day)] ?? 0).rounded())
        }
        detail.flightsClimbed = Int(flights.rounded())
        detail.distanceKm = (distance * 10).rounded() / 10
        detail.workouts = await workouts(from: today, to: now)
        if move > 0 || exercise > 0 || stepsToday > 0 { result.found = true }

        // Heart: through today, the months, and the vitals with their last week.
        var heartToday = await hourly(.heartRate, .count().unitDivided(by: .minute()), options: .discreteAverage, on: today, now: now)
        var previous = 0.0
        // Hours without a reading carry the last one; hours still to come stay empty.
        for index in heartToday.indices where index <= calendar.component(.hour, from: now) {
            if heartToday[index] > 0 { previous = heartToday[index] } else { heartToday[index] = previous }
        }
        detail.heartToday = heartToday.map { ($0).rounded() }
        detail.heartRate = months(resting: resting, heart: heart, today: today)

        let week = (0..<7).reversed().map { calendar.date(byAdding: .day, value: -$0, to: today) ?? today }
        func series(_ values: [String: Double]) -> [Double] { week.map { values[MetricsData.key($0)] ?? 0 } }
        var vitals: [MetricsDetailData.Vital] = []
        if let latest = latestValue(resting, endingOn: today) {
            let status = latest < 40 ? "Low" : latest > 100 ? "High" : "Normal"
            vitals.append(.init(name: "Resting heart rate", value: "\(Int(latest.rounded()))", unit: "bpm", normal: "Typical 60–100", status: status,
                                symbol: "heart.fill", color: "red", week: series(resting)))
        }
        let weekStart = week.first ?? today
        let hrv = await daily(.heartRateVariabilitySDNN, .secondUnit(with: .milli), options: .discreteAverage, from: weekStart, to: tomorrow, locked: &result.locked)
        if let latest = latestValue(hrv, endingOn: today) {
            vitals.append(.init(name: "Heart rate variability", value: "\(Int(latest.rounded()))", unit: "ms", normal: "Compare with your own usual", status: "Normal",
                                symbol: "waveform.path.ecg", color: "purple", week: series(hrv)))
        }
        let oxygen = await daily(.oxygenSaturation, .percent(), options: .discreteAverage, from: weekStart, to: tomorrow, locked: &result.locked).mapValues { $0 * 100 }
        if let latest = latestValue(oxygen, endingOn: today) {
            vitals.append(.init(name: "Blood oxygen", value: "\(Int(latest.rounded()))", unit: "%", normal: "Typical 95–100", status: latest < 95 ? "Low" : "Normal",
                                symbol: "drop.fill", color: "orange", week: series(oxygen)))
        }
        let breathing = await daily(.respiratoryRate, .count().unitDivided(by: .minute()), options: .discreteAverage, from: weekStart, to: tomorrow, locked: &result.locked)
        if let latest = latestValue(breathing, endingOn: today) {
            vitals.append(.init(name: "Respiratory rate", value: latest.formatted(.number.precision(.fractionLength(0...1))), unit: "/min", normal: "Typical 12–20",
                                status: (12...20).contains(latest) ? "Normal" : "Check", symbol: "lungs.fill", color: "blue", week: series(breathing)))
        }
        detail.vitalTrends = vitals
        if !vitals.isEmpty { result.found = true }

        result.detail = detail
        return result
    }

    // MARK: Queries

    /// One value per day ("2026-11-17" → value), days with nothing left out.
    private func daily(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, options: HKStatisticsOptions, from start: Date, to end: Date, locked: inout Bool) async -> [String: Double] {
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: options, anchorDate: calendar.startOfDay(for: start), intervalComponents: DateComponents(day: 1))
        do {
            let collection = try await descriptor.result(for: store)
            var out: [String: Double] = [:]
            for statistics in collection.statistics() {
                let quantity = options.contains(.cumulativeSum) ? statistics.sumQuantity() : statistics.averageQuantity()
                guard let value = quantity?.doubleValue(for: unit), value > 0 else { continue }
                out[MetricsData.key(statistics.startDate)] = value
            }
            return out
        } catch {
            if (error as? HKError)?.code == .errorDatabaseInaccessible { locked = true }
            return [:]
        }
    }

    /// 24 values for a day, midnight first; hours still to come are 0.
    private func hourly(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, options: HKStatisticsOptions, on day: Date, now: Date) async -> [Double] {
        let end = calendar.date(byAdding: .day, value: 1, to: day) ?? now
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: day, end: end)),
            options: options, anchorDate: day, intervalComponents: DateComponents(hour: 1))
        var out = [Double](repeating: 0, count: 24)
        guard let collection = try? await descriptor.result(for: store) else { return out }
        for statistics in collection.statistics() {
            let hour = calendar.component(.hour, from: statistics.startDate)
            let quantity = options.contains(.cumulativeSum) ? statistics.sumQuantity() : statistics.averageQuantity()
            if out.indices.contains(hour) { out[hour] = quantity?.doubleValue(for: unit) ?? 0 }
        }
        return out
    }

    private func total(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, from start: Date, to end: Date) async -> Double? {
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: end)), options: .cumulativeSum)
        return try? await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: unit)
    }

    private struct Rings: Sendable {
        var move: Double
        var moveGoal: Double
        var exercise: Double
        var exerciseGoal: Double
        var stand: Double
        var standGoal: Double
    }

    /// Today's rings as the Fitness app shows them; nil without a watch.
    private func activitySummary(on day: Date) async -> Rings? {
        var parts = calendar.dateComponents([.era, .year, .month, .day], from: day)
        parts.calendar = calendar
        let descriptor = HKActivitySummaryQueryDescriptor(predicate: HKQuery.predicateForActivitySummary(with: parts))
        guard let summary = try? await descriptor.result(for: store).first else { return nil }
        let moveGoal = summary.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie())
        guard moveGoal > 0 else { return nil }
        return Rings(move: summary.activeEnergyBurned.doubleValue(for: .kilocalorie()), moveGoal: moveGoal,
                     exercise: summary.appleExerciseTime.doubleValue(for: .minute()), exerciseGoal: summary.exerciseTimeGoal?.doubleValue(for: .minute()) ?? 30,
                     stand: summary.appleStandHours.doubleValue(for: .count()), standGoal: summary.standHoursGoal?.doubleValue(for: .count()) ?? 12)
    }

    private func workouts(from start: Date, to end: Date) async -> [MetricsDetailData.Workout] {
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: end))],
                                                 sortDescriptors: [SortDescriptor(\.startDate)], limit: 12)
        guard let found = try? await descriptor.result(for: store) else { return [] }
        return found.map { workout in
            var parts = ["\(Int((workout.duration / 60).rounded())) min"]
            if let km = workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo))
                ?? workout.statistics(for: HKQuantityType(.distanceCycling))?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo)), km > 0.05 {
                parts.append("\(km.formatted(.number.precision(.fractionLength(1)))) km")
            }
            if let kcal = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie()), kcal > 0 {
                parts.append("\(Int(kcal.rounded())) kcal")
            }
            let (name, symbol, color) = Self.style(workout.workoutActivityType)
            return .init(name: name, detail: parts.joined(separator: " · "), time: workout.startDate.formatted(date: .omitted, time: .shortened), symbol: symbol, color: color)
        }
    }

    private static func style(_ type: HKWorkoutActivityType) -> (String, String, String) {
        switch type {
        case .walking: ("Walk", "figure.walk", "green")
        case .running: ("Run", "figure.run", "orange")
        case .cycling: ("Ride", "figure.outdoor.cycle", "orange")
        case .traditionalStrengthTraining, .functionalStrengthTraining: ("Strength", "dumbbell.fill", "purple")
        case .yoga: ("Yoga", "figure.yoga", "purple")
        case .swimming: ("Swim", "figure.pool.swim", "blue")
        case .highIntensityIntervalTraining: ("HIIT", "flame.fill", "red")
        case .hiking: ("Hike", "figure.hiking", "green")
        case .dance, .socialDance, .cardioDance: ("Dance", "figure.dance", "yellow")
        default: ("Workout", "figure.mixed.cardio", "blue")
        }
    }

    // MARK: Sleep

    struct Night: Sendable {
        var start: Date
        var end: Date
        var asleepMinutes: Double
        var inBedMinutes: Double
        var deep: Double = 0
        var core: Double = 0
        var rem: Double = 0
        var awake: Double = 0
        var awakenings = 0
        var hypnogram: [Int] = []
    }

    /// Each night, keyed by the day it ended (the morning woken on). When a watch and the iPhone
    /// both recorded a night, the source with the most sleep is used, so it isn't counted twice.
    private func sleep(from start: Date, to end: Date, locked: inout Bool) async -> [String: Night] {
        let descriptor = HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
                                                 sortDescriptors: [SortDescriptor(\.startDate)])
        let samples: [HKCategorySample]
        do {
            samples = try await descriptor.result(for: store)
        } catch {
            if (error as? HKError)?.code == .errorDatabaseInaccessible { locked = true }
            return [:]
        }
        // A night belongs to the day it ends on; anything ending after 6 PM counts towards the next morning.
        func nightKey(_ sample: HKCategorySample) -> String {
            let shifted = calendar.component(.hour, from: sample.endDate) >= 18 ? (calendar.date(byAdding: .day, value: 1, to: sample.endDate) ?? sample.endDate) : sample.endDate
            return MetricsData.key(shifted)
        }
        var bySource: [String: [String: [HKCategorySample]]] = [:]
        for sample in samples {
            bySource[nightKey(sample), default: [:]][sample.sourceRevision.source.bundleIdentifier, default: []].append(sample)
        }
        var out: [String: Night] = [:]
        for (key, sources) in bySource {
            let nights = sources.values.compactMap { Self.night(from: $0) }
            if let best = nights.max(by: { $0.asleepMinutes < $1.asleepMinutes }), best.asleepMinutes > 0 { out[key] = best }
        }
        return out
    }

    /// One source's samples for one night.
    static func night(from samples: [HKCategorySample]) -> Night? {
        guard let first = samples.map(\.startDate).min(), let last = samples.map(\.endDate).max() else { return nil }
        var night = Night(start: first, end: last, asleepMinutes: 0, inBedMinutes: last.timeIntervalSince(first) / 60)
        var asleepStart: Date?
        var asleepEnd: Date?
        var stages: [(start: Date, end: Date, stage: Int)] = []
        for sample in samples.sorted(by: { $0.startDate < $1.startDate }) {
            let minutes = sample.endDate.timeIntervalSince(sample.startDate) / 60
            guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { continue }
            switch value {
            case .asleepDeep: night.deep += minutes; stages.append((sample.startDate, sample.endDate, 0))
            case .asleepCore, .asleepUnspecified: night.core += minutes; stages.append((sample.startDate, sample.endDate, 1))
            case .asleepREM: night.rem += minutes; stages.append((sample.startDate, sample.endDate, 2))
            case .awake: night.awake += minutes; night.awakenings += 1; stages.append((sample.startDate, sample.endDate, 3))
            default: continue
            }
            if value != .awake {
                night.asleepMinutes += minutes
                asleepStart = min(asleepStart ?? sample.startDate, sample.startDate)
                asleepEnd = max(asleepEnd ?? sample.endDate, sample.endDate)
            }
        }
        if let asleepStart, let asleepEnd {
            night.start = min(night.start, asleepStart)
            night.end = max(night.end, asleepEnd)
        }
        // One stage per 15 minutes, by what covers the middle of each slot.
        var slot = night.start
        while slot < night.end, night.hypnogram.count < 64 {
            let middle = slot.addingTimeInterval(450)
            night.hypnogram.append(stages.last { $0.start <= middle && $0.end > middle }?.stage ?? 3)
            slot = slot.addingTimeInterval(900)
        }
        return night
    }

    /// 1 for the same bedtime every night, falling as bedtimes spread (2 hours apart reads 0).
    private func consistency(_ nights: [String: Night], endingOn today: Date) -> Double {
        let bedtimes = (0..<7).compactMap { offset -> Double? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today), let night = nights[MetricsData.key(day)] else { return nil }
            return clock(night.start)
        }
        guard bedtimes.count >= 2 else { return 0 }
        let mean = bedtimes.reduce(0, +) / Double(bedtimes.count)
        let spread = (bedtimes.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(bedtimes.count)).squareRoot()
        return max(0, 1 - spread / 2)
    }

    /// Hours on the sleep clock: past midnight runs on from 24 (12:15 AM is 24.25).
    private func clock(_ date: Date) -> Double {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hours = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
        return hours < 12 ? hours + 24 : hours
    }

    // MARK: Helpers

    private func latestValue(_ values: [String: Double], endingOn today: Date) -> Double? {
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            if let value = values[MetricsData.key(day)] { return value }
        }
        return nil
    }

    /// Two points a month for the last seven months: resting and average heart rate.
    private func months(resting: [String: Double], heart: [String: Double], today: Date) -> MetricsDetailData.HeartRate {
        var out = MetricsDetailData.HeartRate()
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM"
        for back in (0..<7).reversed() {
            guard let month = calendar.date(byAdding: .month, value: -back, to: today),
                  let first = calendar.date(from: calendar.dateComponents([.year, .month], from: month)) else { continue }
            out.months.append(formatter.string(from: first))
            for half in 0..<2 {
                let from = calendar.date(byAdding: .day, value: half * 15, to: first) ?? first
                let to = half == 0 ? (calendar.date(byAdding: .day, value: 15, to: first) ?? first) : (calendar.date(byAdding: .month, value: 1, to: first) ?? first)
                func mean(_ values: [String: Double]) -> Double {
                    let picked = values.filter { $0.key >= MetricsData.key(from) && $0.key < MetricsData.key(to) }.map(\.value)
                    return picked.isEmpty ? 0 : picked.reduce(0, +) / Double(picked.count)
                }
                out.resting.append(mean(resting).rounded())
                out.active.append(mean(heart).rounded())
            }
        }
        if let peak = out.active.indices.max(by: { out.active[$0] < out.active[$1] }) { out.highlight = peak }
        return out
    }
}
