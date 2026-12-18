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

    /// Everything Apple Health can hold that Daily Metrics shows (7 Dec: all of it). Asking for a type doesn't
    /// mean it exists: each person's iPhone, watch and other apps record only some, and the screens show only
    /// what came back.
    private static var quantityReads: [HKQuantityTypeIdentifier] {
        [
            // Activity
            .stepCount, .activeEnergyBurned, .basalEnergyBurned, .appleExerciseTime, .appleStandTime, .appleMoveTime,
            .distanceWalkingRunning, .distanceCycling, .distanceSwimming, .flightsClimbed, .physicalEffort, .timeInDaylight,
            // Heart and vitals
            .restingHeartRate, .heartRate, .walkingHeartRateAverage, .heartRateVariabilitySDNN, .heartRateRecoveryOneMinute,
            .vo2Max, .atrialFibrillationBurden, .oxygenSaturation, .respiratoryRate, .bloodPressureSystolic, .bloodPressureDiastolic,
            .bloodGlucose, .bodyTemperature,
            // Sleep
            .appleSleepingWristTemperature, .appleSleepingBreathingDisturbances,
            // Mobility
            .walkingSpeed, .walkingStepLength, .walkingAsymmetryPercentage, .walkingDoubleSupportPercentage, .appleWalkingSteadiness,
            .stairAscentSpeed, .stairDescentSpeed, .sixMinuteWalkTestDistance,
            // Hearing and water
            .environmentalAudioExposure, .headphoneAudioExposure, .dietaryWater,
        ]
    }

    private static var categoryReads: [HKCategoryTypeIdentifier] {
        [.sleepAnalysis, .appleStandHour, .highHeartRateEvent, .lowHeartRateEvent, .irregularHeartRhythmEvent, .sleepApneaEvent, .mindfulSession]
    }

    private static var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>(quantityReads.map { HKQuantityType($0) })
        for id in categoryReads { types.insert(HKCategoryType(id)) }
        types.insert(HKObjectType.activitySummaryType())
        types.insert(HKObjectType.workoutType())
        types.insert(HKSampleType.stateOfMindType())
        return types
    }

    /// Connected before Daily Metrics read everything (7 Dec): Apple Health's sheet again, once, for the new
    /// kinds only (it lists just those). Called as Daily Metrics opens, never in the background.
    @MainActor
    static func askForNewKinds() async {
        guard isAvailable, asked, UserDefaults.standard.bool(forKey: ProfileKeys.watchConnected) else { return }
        guard (try? await store.statusForAuthorizationRequest(toShare: [], read: readTypes)) == .shouldRequest else { return }
        _ = try? await store.requestAuthorization(toShare: [], read: readTypes)
        _ = await refresh(force: true)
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

    private var calendar: Calendar { Day.calendar }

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
            detail.fellAsleepIn = lastNight.fellAsleep ?? 0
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
        detail.ringsFromWatch = summary != nil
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
            .init(name: "Steps", progress: share(stepsToday, DailyGoals.steps), color: "blue"),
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

        await more(into: &detail, nights: nights, sleepGoalMinutes: sleepGoalMinutes, today: today, now: now, week: week)
        if detail.sleepScore != nil || !(detail.activityMore ?? []).isEmpty || !(detail.mobility ?? []).isEmpty
            || !(detail.mindHearing ?? []).isEmpty || detail.vitalTrends.count > vitals.count || !detail.overnight.isEmpty {
            result.found = true
        }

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
        /// Minutes from getting into bed to sleep; nil when nothing recorded being in bed.
        var fellAsleep: Int?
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
        /// When the person got into bed, if a source recorded "in bed" (most iPhones' Sleep Schedule and some apps do).
        var inBedStart: Date?
        var stages: [(start: Date, end: Date, stage: Int)] = []
        for sample in samples.sorted(by: { $0.startDate < $1.startDate }) {
            let minutes = sample.endDate.timeIntervalSince(sample.startDate) / 60
            guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { continue }
            switch value {
            case .asleepDeep: night.deep += minutes; stages.append((sample.startDate, sample.endDate, 0))
            case .asleepCore, .asleepUnspecified: night.core += minutes; stages.append((sample.startDate, sample.endDate, 1))
            case .asleepREM: night.rem += minutes; stages.append((sample.startDate, sample.endDate, 2))
            case .awake: night.awake += minutes; night.awakenings += 1; stages.append((sample.startDate, sample.endDate, 3))
            case .inBed: inBedStart = min(inBedStart ?? sample.startDate, sample.startDate); continue
            default: continue
            }
            if value != .awake {
                night.asleepMinutes += minutes
                asleepStart = min(asleepStart ?? sample.startDate, sample.startDate)
                asleepEnd = max(asleepEnd ?? sample.endDate, sample.endDate)
            }
        }
        if let asleepStart, let asleepEnd {
            // Fell asleep: from getting into bed to the first sleep, only when "in bed" was recorded.
            if let inBedStart, asleepStart > inBedStart {
                night.fellAsleep = Int((asleepStart.timeIntervalSince(inBedStart) / 60).rounded())
            }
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

// MARK: - Everything else Apple Health has (7 Dec)

// Every reading here is optional: it's added only when Apple Health returned samples for it in its window,
// so a person with an iPhone alone, an older watch or no third-party apps sees only what they have.

private extension Reader {
    typealias Vital = MetricsDetailData.Vital

    func more(into detail: inout MetricsDetailData, nights: [String: Night], sleepGoalMinutes: Int, today: Date, now: Date, week: [Date]) async {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        let weekStart = week.first ?? today
        let monthStart = calendar.date(byAdding: .day, value: -30, to: today) ?? today
        let seasonStart = calendar.date(byAdding: .day, value: -90, to: today) ?? today
        var ignored = false
        func series(_ values: [String: Double]) -> [Double] { week.map { values[MetricsData.key($0)] ?? 0 } }
        let bpm = HKUnit.count().unitDivided(by: .minute())

        // Sleep: the score, and what was measured while asleep.
        detail.sleepScore = sleepScore(nights: nights, goalMinutes: sleepGoalMinutes, today: today)
        var overnight: [Vital] = []
        if let night = nights[MetricsData.key(today)] {
            if let value = await average(.heartRate, bpm, from: night.start, to: night.end) {
                overnight.append(Vital(name: "Heart rate asleep", value: "\(Int(value.rounded()))", unit: "bpm", normal: "Average while asleep", status: "",
                                       symbol: "heart.fill", color: "red", week: []))
            }
            if let value = await average(.respiratoryRate, bpm, from: night.start, to: night.end) {
                overnight.append(Vital(name: "Breathing asleep", value: value.formatted(.number.precision(.fractionLength(0...1))), unit: "/min",
                                       normal: "Typical 12–20", status: "", symbol: "lungs.fill", color: "blue", week: []))
            }
            if let value = await average(.oxygenSaturation, .percent(), from: night.start, to: night.end) {
                overnight.append(Vital(name: "Blood oxygen asleep", value: "\(Int((value * 100).rounded()))", unit: "%", normal: "Typical 95–100", status: "",
                                       symbol: "drop.fill", color: "orange", week: []))
            }
        }
        // Wrist temperature as Apple shows it: last night against your own usual (from three earlier nights).
        let wrist = await daily(.appleSleepingWristTemperature, .degreeCelsius(), options: .discreteAverage, from: monthStart, to: tomorrow, locked: &ignored)
        if let last = wrist.keys.max(), let value = wrist[last], last >= MetricsData.key(weekStart) {
            let earlier = wrist.filter { $0.key < last }.map(\.value)
            let weekValues = series(wrist)
            if earlier.count >= 3 {
                let change = value - earlier.reduce(0, +) / Double(earlier.count)
                let text = (change >= 0 ? "+" : "−") + abs(change).formatted(.number.precision(.fractionLength(1)))
                overnight.append(Vital(name: "Wrist temperature", value: text, unit: "°C", normal: "Against your usual", status: "",
                                       symbol: "thermometer.medium", color: "orange", week: weekValues))
            } else {
                overnight.append(Vital(name: "Wrist temperature", value: value.formatted(.number.precision(.fractionLength(1))), unit: "°C",
                                       normal: "Your usual shows after a few nights", status: "", symbol: "thermometer.medium", color: "orange", week: weekValues))
            }
        }
        let disturbances = await daily(.appleSleepingBreathingDisturbances, .count(), options: .discreteAverage, from: monthStart, to: tomorrow, locked: &ignored)
        if let last = disturbances.keys.max(), let value = disturbances[last], last >= MetricsData.key(weekStart) {
            overnight.append(Vital(name: "Breathing disturbances", value: value.formatted(.number.precision(.fractionLength(0...1))), unit: "/h",
                                   normal: "While asleep", status: "", symbol: "lungs", color: "purple", week: series(disturbances)))
        }
        if !overnight.isEmpty { detail.overnight = overnight }

        // Heart and vitals: added to the rows after resting heart rate, HRV, blood oxygen and breathing.
        let walking = await daily(.walkingHeartRateAverage, bpm, options: .discreteAverage, from: weekStart, to: tomorrow, locked: &ignored)
        if let value = latestValue(walking, endingOn: today) {
            detail.vitalTrends.append(Vital(name: "Walking heart rate", value: "\(Int(value.rounded()))", unit: "bpm", normal: "Average while walking",
                                            status: "", symbol: "figure.walk", color: "red", week: series(walking)))
        }
        if case let (value, date)? = await latest(.heartRateRecoveryOneMinute, bpm, since: monthStart) {
            detail.vitalTrends.append(Vital(name: "Heart rate recovery", value: "\(Int(value.rounded()))", unit: "bpm", normal: "Drop 1 min after a workout · \(short(date))",
                                            status: "", symbol: "arrow.down.heart.fill", color: "red", week: []))
        }
        if case let (value, date)? = await latest(.vo2Max, HKUnit(from: "ml/kg*min"), since: seasonStart) {
            detail.vitalTrends.append(Vital(name: "Cardio fitness", value: value.formatted(.number.precision(.fractionLength(1))), unit: "VO₂ max",
                                            normal: "Measured \(short(date))", status: "", symbol: "figure.run", color: "green", week: []))
        }
        if case let (systolic, date)? = await latest(.bloodPressureSystolic, .millimeterOfMercury(), since: monthStart),
           case let (diastolic, _)? = await latest(.bloodPressureDiastolic, .millimeterOfMercury(), since: monthStart) {
            let status = systolic < 120 && diastolic < 80 ? "Normal" : systolic < 130 && diastolic < 80 ? "Elevated" : "High"
            detail.vitalTrends.append(Vital(name: "Blood pressure", value: "\(Int(systolic.rounded()))/\(Int(diastolic.rounded()))", unit: "mmHg",
                                            normal: "Under 120/80 · \(short(date))", status: status, symbol: "heart.text.square.fill", color: "red", week: []))
        }
        if case let (value, date)? = await latest(.bloodGlucose, HKUnit(from: "mg/dL"), since: monthStart) {
            detail.vitalTrends.append(Vital(name: "Blood glucose", value: "\(Int(value.rounded()))", unit: "mg/dL", normal: "Latest reading · \(short(date))",
                                            status: "", symbol: "drop.halffull", color: "purple", week: []))
        }
        if case let (value, date)? = await latest(.bodyTemperature, .degreeCelsius(), since: monthStart) {
            detail.vitalTrends.append(Vital(name: "Body temperature", value: value.formatted(.number.precision(.fractionLength(1))), unit: "°C",
                                            normal: "Typical 36.1–37.2 · \(short(date))", status: (36.1...37.2).contains(value) ? "Normal" : "Check",
                                            symbol: "thermometer.medium", color: "orange", week: []))
        }
        if case let (value, date)? = await latest(.atrialFibrillationBurden, .percent(), since: monthStart) {
            let percent = value * 100
            detail.vitalTrends.append(Vital(name: "AFib history", value: percent < 2 ? "Under 2" : "\(Int(percent.rounded()))", unit: "%",
                                            normal: "Time in AFib · week of \(short(date))", status: "", symbol: "waveform.path.ecg.rectangle.fill", color: "red", week: []))
        }

        // Heart alerts over the last 30 days: only the ones that happened.
        var alerts: [MetricsDetailData.Alert] = []
        let kinds: [(HKCategoryTypeIdentifier, String, String, String)] = [
            (.highHeartRateEvent, "High heart rate", "Above your alert while resting", "arrow.up.heart.fill"),
            (.lowHeartRateEvent, "Low heart rate", "Below your alert", "arrow.down.heart.fill"),
            (.irregularHeartRhythmEvent, "Irregular rhythm", "Possible AFib, worth showing your doctor", "waveform.path.ecg"),
            (.sleepApneaEvent, "Sleep apnoea", "Signs of breathing disturbances while asleep", "lungs.fill"),
        ]
        for (id, name, detailText, symbol) in kinds {
            let count = await events(id, since: monthStart)
            if count > 0 { alerts.append(.init(name: name, detail: detailText, symbol: symbol, color: "red", count: count)) }
        }
        detail.heartAlerts = alerts.isEmpty ? nil : alerts

        // Activity: today's other numbers.
        var activity: [Vital] = []
        func todayTile(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, scale: Double = 1, name: String, unitLabel: String, note: String,
                       symbol: String, color: String, digits: Int = 0) async {
            guard let value = await total(id, unit, from: today, to: now), value > 0 else { return }
            let shown = value * scale
            activity.append(Vital(name: name, value: digits == 0 ? Int(shown.rounded()).formatted() : shown.formatted(.number.precision(.fractionLength(digits))),
                                  unit: unitLabel, normal: note, status: "", symbol: symbol, color: color, week: []))
        }
        await todayTile(.basalEnergyBurned, .kilocalorie(), name: "Resting energy", unitLabel: "kcal", note: "Burned at rest", symbol: "bed.double.fill", color: "orange")
        await todayTile(.appleStandTime, .minute(), name: "Stand", unitLabel: "min", note: "Time standing", symbol: "figure.stand", color: "blue")
        await todayTile(.appleMoveTime, .minute(), name: "Move time", unitLabel: "min", note: "Moving today", symbol: "figure.walk.motion", color: "orange")
        await todayTile(.distanceCycling, .meterUnit(with: .kilo), name: "Cycling", unitLabel: "km", note: "Distance today", symbol: "figure.outdoor.cycle", color: "green", digits: 1)
        await todayTile(.distanceSwimming, .meter(), name: "Swimming", unitLabel: "m", note: "Distance today", symbol: "figure.pool.swim", color: "blue")
        await todayTile(.timeInDaylight, .minute(), name: "Daylight", unitLabel: "min", note: "Time outdoors in daylight", symbol: "sun.max.fill", color: "yellow")
        let effortUnit = HKUnit.kilocalorie().unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .hour()))
        if let value = await average(.physicalEffort, effortUnit, from: today, to: now) {
            activity.append(Vital(name: "Physical effort", value: value.formatted(.number.precision(.fractionLength(1))), unit: "METs", normal: "Average today",
                                  status: "", symbol: "bolt.heart.fill", color: "purple", week: []))
        }
        detail.activityMore = activity.isEmpty ? nil : activity

        // Mobility: the iPhone measures these while you walk with it; most update every few days.
        var mobility: [Vital] = []
        let speedUnit = HKUnit.meter().unitDivided(by: .second())
        let walkingSpeed = await daily(.walkingSpeed, speedUnit, options: .discreteAverage, from: monthStart, to: tomorrow, locked: &ignored)
        if let value = latest(of: walkingSpeed) {
            mobility.append(Vital(name: "Walking speed", value: (value * 3.6).formatted(.number.precision(.fractionLength(1))), unit: "km/h",
                                  normal: "Your usual pace", status: "", symbol: "figure.walk", color: "green", week: series(walkingSpeed)))
        }
        let stepLength = await daily(.walkingStepLength, .meter(), options: .discreteAverage, from: monthStart, to: tomorrow, locked: &ignored)
        if let value = latest(of: stepLength) {
            mobility.append(Vital(name: "Step length", value: "\(Int((value * 100).rounded()))", unit: "cm", normal: "Average stride", status: "",
                                  symbol: "shoeprints.fill", color: "blue", week: series(stepLength)))
        }
        let asymmetry = await daily(.walkingAsymmetryPercentage, .percent(), options: .discreteAverage, from: monthStart, to: tomorrow, locked: &ignored)
        if let value = latest(of: asymmetry) {
            let percent = value * 100
            mobility.append(Vital(name: "Walking asymmetry", value: percent.formatted(.number.precision(.fractionLength(0...1))), unit: "%",
                                  normal: "Typical under 10", status: percent < 10 ? "Normal" : "Check", symbol: "arrow.left.and.right", color: "purple", week: series(asymmetry)))
        }
        let support = await daily(.walkingDoubleSupportPercentage, .percent(), options: .discreteAverage, from: monthStart, to: tomorrow, locked: &ignored)
        if let value = latest(of: support) {
            let percent = value * 100
            mobility.append(Vital(name: "Double support time", value: percent.formatted(.number.precision(.fractionLength(0...1))), unit: "%",
                                  normal: "Typical 20–40", status: (20...40).contains(percent) ? "Normal" : "Check", symbol: "figure.stand.line.dotted.figure.stand", color: "yellow", week: series(support)))
        }
        if case let (value, date)? = await latest(.appleWalkingSteadiness, .percent(), since: seasonStart) {
            let percent = value * 100
            mobility.append(Vital(name: "Walking steadiness", value: "\(Int(percent.rounded()))", unit: "%", normal: "Measured \(short(date))",
                                  status: percent >= 40 ? "OK" : percent >= 20 ? "Low" : "Very low", symbol: "figure.walk.diamond.fill", color: "green", week: []))
        }
        if case let (value, date)? = await latest(.stairAscentSpeed, speedUnit, since: monthStart) {
            mobility.append(Vital(name: "Stair speed up", value: value.formatted(.number.precision(.fractionLength(2))), unit: "m/s", normal: "Measured \(short(date))",
                                  status: "", symbol: "figure.stairs", color: "orange", week: []))
        }
        if case let (value, date)? = await latest(.stairDescentSpeed, speedUnit, since: monthStart) {
            mobility.append(Vital(name: "Stair speed down", value: value.formatted(.number.precision(.fractionLength(2))), unit: "m/s", normal: "Measured \(short(date))",
                                  status: "", symbol: "figure.stairs", color: "orange", week: []))
        }
        if case let (value, date)? = await latest(.sixMinuteWalkTestDistance, .meter(), since: seasonStart) {
            mobility.append(Vital(name: "Six-minute walk", value: "\(Int(value.rounded()))", unit: "m", normal: "Estimated \(short(date))",
                                  status: "", symbol: "figure.walk.circle.fill", color: "green", week: []))
        }
        detail.mobility = mobility.isEmpty ? nil : mobility

        // Mind and hearing, and water from other apps.
        var mind: [Vital] = []
        let mindful = await categoryMinutes(.mindfulSession, from: weekStart, to: now)
        if mindful.total > 0 {
            mind.append(Vital(name: "Mindful minutes", value: "\(Int(mindful.total.rounded()))", unit: "min", normal: "This week", status: "",
                              symbol: "brain.head.profile", color: "green", week: series(mindful.byDay)))
        }
        if let mood = await stateOfMind(since: weekStart) {
            mind.append(Vital(name: "State of Mind", value: mood.label, unit: "", normal: "Logged \(short(mood.date))", status: "",
                              symbol: "face.smiling", color: "purple", week: []))
        }
        let dbUnit = HKUnit.decibelAWeightedSoundPressureLevel()
        let noise = await daily(.environmentalAudioExposure, dbUnit, options: .discreteAverage, from: weekStart, to: tomorrow, locked: &ignored)
        if let value = latestValue(noise, endingOn: today) {
            mind.append(Vital(name: "Noise level", value: "\(Int(value.rounded()))", unit: "dB", normal: "Under 80 is OK", status: value < 80 ? "OK" : "Loud",
                              symbol: "ear.fill", color: "yellow", week: series(noise)))
        }
        let headphones = await daily(.headphoneAudioExposure, dbUnit, options: .discreteAverage, from: weekStart, to: tomorrow, locked: &ignored)
        if let value = latestValue(headphones, endingOn: today) {
            mind.append(Vital(name: "Headphone level", value: "\(Int(value.rounded()))", unit: "dB", normal: "Under 80 is OK", status: value < 80 ? "OK" : "Loud",
                              symbol: "headphones", color: "blue", week: series(headphones)))
        }
        let water = await daily(.dietaryWater, .liter(), options: .cumulativeSum, from: weekStart, to: tomorrow, locked: &ignored)
        if let value = water[MetricsData.key(today)] {
            mind.append(Vital(name: "Water", value: value.formatted(.number.precision(.fractionLength(0...1))), unit: "L", normal: "Logged today in Apple Health",
                              status: "", symbol: "drop.fill", color: "blue", week: series(water)))
        }
        detail.mindHearing = mind.isEmpty ? nil : mind
    }

    // MARK: Sleep score

    /// Veya's sleep score on Apple's three parts: duration (50: asleep against your goal), bedtime (30: how close
    /// last night's bedtime was to your usual over the two weeks before) and interruptions (20: time awake and
    /// times woken). Apple's own score isn't open to apps; this follows the same parts, so it lands close.
    func sleepScore(nights: [String: Night], goalMinutes: Int, today: Date) -> MetricsDetailData.SleepScore? {
        func parts(for day: Date) -> (Int, Int, Int)? {
            guard let night = nights[MetricsData.key(day)], night.asleepMinutes > 0 else { return nil }
            let earlier = (1...14).compactMap { back -> Double? in
                guard let date = calendar.date(byAdding: .day, value: -back, to: day) else { return nil }
                return nights[MetricsData.key(date)].map { clock($0.start) }
            }
            guard earlier.count >= 2 else { return nil }
            let p = SleepScoring.parts(asleepMinutes: night.asleepMinutes, goalMinutes: goalMinutes, bedtime: clock(night.start),
                                       earlierBedtimes: earlier, awakeMinutes: night.awake, awakenings: night.awakenings)
            return (p.duration, p.bedtime, p.interruptions)
        }
        guard let last = parts(for: today) else { return nil }
        let week: [Int?] = (0..<7).reversed().map { back in
            guard let day = calendar.date(byAdding: .day, value: -back, to: today), let p = parts(for: day) else { return nil }
            return p.0 + p.1 + p.2
        }
        return .init(total: last.0 + last.1 + last.2, duration: last.0, bedtime: last.1, interruptions: last.2, week: week)
    }

    // MARK: Queries

    /// The newest sample's value and when it was taken, since a date; nil when there's none.
    func latest(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, since start: Date) async -> (Double, Date)? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: .now))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let sample = try? await descriptor.result(for: store).first else { return nil }
        return (sample.quantity.doubleValue(for: unit), sample.endDate)
    }

    /// The average over a window; nil when there's nothing in it.
    func average(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, from start: Date, to end: Date) async -> Double? {
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: end)), options: .discreteAverage)
        guard let value = try? await descriptor.result(for: store)?.averageQuantity()?.doubleValue(for: unit), value > 0 else { return nil }
        return value
    }

    /// How many alerts of a kind since a date.
    func events(_ id: HKCategoryTypeIdentifier, since start: Date) async -> Int {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: .now))],
            sortDescriptors: [])
        return (try? await descriptor.result(for: store).count) ?? 0
    }

    /// Minutes of a category (mindful sessions) in a window, and by day.
    func categoryMinutes(_ id: HKCategoryTypeIdentifier, from start: Date, to end: Date) async -> (total: Double, byDay: [String: Double]) {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(id), predicate: HKQuery.predicateForSamples(withStart: start, end: end))],
            sortDescriptors: [])
        guard let samples = try? await descriptor.result(for: store) else { return (0, [:]) }
        var byDay: [String: Double] = [:]
        for sample in samples { byDay[MetricsData.key(sample.startDate), default: 0] += sample.endDate.timeIntervalSince(sample.startDate) / 60 }
        return (byDay.values.reduce(0, +), byDay)
    }

    /// The newest State of Mind logged (in Health or Mindfulness), in Apple's words.
    func stateOfMind(since start: Date) async -> (label: String, date: Date)? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.stateOfMind(HKQuery.predicateForSamples(withStart: start, end: .now))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        guard let mood = try? await descriptor.result(for: store).first else { return nil }
        let label = switch mood.valenceClassification {
        case .veryUnpleasant: "Very unpleasant"
        case .unpleasant: "Unpleasant"
        case .slightlyUnpleasant: "Slightly unpleasant"
        case .neutral: "Neutral"
        case .slightlyPleasant: "Slightly pleasant"
        case .pleasant: "Pleasant"
        case .veryPleasant: "Very pleasant"
        @unknown default: "Logged"
        }
        return (label, mood.endDate)
    }

    /// The newest day's value in a by-day series.
    func latest(of values: [String: Double]) -> Double? {
        values.keys.max().flatMap { values[$0] }
    }

    /// "3 Dec".
    func short(_ date: Date) -> String {
        calendar.isDateInToday(date) ? "today" : date.formatted(.dateTime.day().month(.abbreviated))
    }
}
