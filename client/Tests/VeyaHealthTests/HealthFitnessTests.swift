import Foundation
import Testing
@testable import VeyaHealth

/// The date of birth (before 1970 included), the calorie and protein targets' safety rules, input
/// limits, and Daily Metrics' real-or-sample flag.
struct BirthdayTests {
    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    @Test func negativeSecondsAreARealDate() throws {
        let born = date(1958, 3, 14)
        #expect(born.timeIntervalSince1970 < 0)
        let read = try #require(Birthday.date(NSNumber(value: born.timeIntervalSince1970)))
        #expect(abs(read.timeIntervalSince(born)) < 1)
    }

    @Test func missingIsNotSet() {
        #expect(Birthday.date(nil) == nil)
        #expect(Birthday.stored(nil) == nil)
    }

    @Test func legacyZeroIsNotSet() {
        #expect(Birthday.date(NSNumber(value: 0.0)) == nil)
    }

    @Test func numbersAsTextStillRead() throws {
        let read = try #require(Birthday.date("-315576000"))
        #expect(Calendar.current.component(.year, from: read) == 1960)
        #expect(Birthday.date("not a number") == nil)
    }

    @Test func savesAndClearsTheKey() {
        let defaults = UserDefaults(suiteName: "BirthdayTests.\(UUID().uuidString)")!
        let born = date(1949, 8, 15)
        Birthday.set(born, in: defaults)
        #expect(Birthday.date(in: defaults).map { abs($0.timeIntervalSince(born)) < 1 } == true)
        Birthday.set(nil, in: defaults)
        #expect(defaults.object(forKey: ProfileKeys.birthday) == nil)
        #expect(Birthday.date(in: defaults) == nil)
    }

    @Test func olderPeopleHaveAnAgeAndARestingBurn() {
        let born = date(1950, 1, 2)
        let person = UserProfile(name: "", birthday: born, heightCm: 165, weightKg: 70, bloodGroup: nil, details: HealthDetails(sex: .female))
        let age = Birthday.age(born)
        #expect(person.age == age)
        #expect(age >= 75)
        let targets = FitnessTargets.build(person: person)
        #expect(targets.bmr != nil)
        #expect(!targets.missing.contains("date of birth"))
    }

    @Test func ageBasedScreeningsReachOlderWomen() {
        // Born in 1960: 66, so the mammogram and the bone scan both apply.
        let sixties = UserProfile(name: "", birthday: date(1960, 6, 1), heightCm: 160, weightKg: 60, bloodGroup: nil,
                                  details: HealthDetails(sex: .female, lifeStage: .menopause))
        let ids = Screening.applying(to: sixties).map(\.screening.id)
        #expect(ids.contains("mammogram"))
        #expect(ids.contains("bone"))
    }

    @Test func under18IsAMinor() {
        let teen = UserProfile(name: "", birthday: Calendar.current.date(byAdding: .year, value: -15, to: .now), heightCm: nil, weightKg: nil, bloodGroup: nil, details: HealthDetails())
        #expect(teen.isMinor)
        let unknown = UserProfile(name: "", birthday: nil, heightCm: nil, weightKg: nil, bloodGroup: nil, details: HealthDetails())
        #expect(!unknown.isMinor)
    }
}

struct FitnessSafetyTests {
    private func person(age: Int = 35, sex: BiologicalSex = .female, cm: Int = 165, kg: Double = 75, _ change: (inout HealthDetails) -> Void = { _ in }) -> UserProfile {
        var details = HealthDetails(sex: sex, activity: .light)
        details.fitnessGoal = .loseFat
        change(&details)
        let born = Calendar.current.date(byAdding: .year, value: -age, to: .now).flatMap { Calendar.current.date(byAdding: .day, value: -10, to: $0) }
        return UserProfile(name: "", birthday: born, heightCm: cm, weightKg: kg, bloodGroup: nil, details: details)
    }

    @Test func anAdultLosingWeightGetsAGentleGap() {
        let targets = FitnessTargets.build(person: person())
        #expect(targets.shift < 0)
        #expect(targets.noDeficit == nil)
        #expect(targets.calories >= targets.safeFloor)
    }

    @Test func noGapUnder18() {
        let targets = FitnessTargets.build(person: person(age: 16))
        #expect(targets.shift == 0)
        #expect(targets.noDeficit != nil)
        #expect(targets.calories >= targets.burn)
    }

    @Test func noGapWhenUnderweight() {
        // 45 kg at 170 cm is a BMI of about 15.6.
        let targets = FitnessTargets.build(person: person(cm: 170, kg: 45))
        #expect(targets.shift == 0)
        #expect(targets.noDeficit?.contains("18.5") == true)
    }

    @Test func noGapAfterAnEatingDisorder() {
        let targets = FitnessTargets.build(person: person { $0.eatingDisorderHistory = true })
        #expect(targets.shift == 0)
        #expect(targets.noDeficit != nil)
    }

    @Test func noGapInPregnancy() {
        let targets = FitnessTargets.build(person: person { $0.womensHealthOn = true; $0.lifeStage = .pregnant })
        #expect(targets.shift == 0)
    }

    @Test func breastfeedingAddsEnergy() {
        let base = person { $0.womensHealthOn = true; $0.lifeStage = .postpartum; $0.fitnessGoal = .keepFit; $0.babyBorn = Calendar.current.date(byAdding: .month, value: -2, to: .now) }
        var feeding = base
        feeding.details.breastfeeding = true
        let without = FitnessTargets.build(person: base)
        let with = FitnessTargets.build(person: feeding)
        #expect(with.burn - without.burn == 600)
        #expect(with.calories > without.calories)
    }

    @Test func ownTargetUnderTheFloorWarns() {
        let low = FitnessTargets.build(person: person { $0.calorieTarget = 900 })
        #expect(low.calories == 900)
        #expect(low.belowSafeFloor)
        #expect(low.notes.contains { $0.hasPrefix("Your own target") })
        let fine = FitnessTargets.build(person: person { $0.calorieTarget = 2200 })
        #expect(!fine.belowSafeFloor)
    }

    @Test func kidneyDiseaseKeepsProteinModest() {
        let usual = FitnessTargets.build(person: person())
        let kidney = FitnessTargets.build(person: person { $0.conditions = [.kidneyDisease] })
        #expect(kidney.protein < usual.protein)
        #expect(kidney.protein == Int((75 * 0.8).rounded()))
        #expect(kidney.notes.contains { $0.contains("kidney") })
    }

    @Test func insulinGetsANote() {
        let targets = FitnessTargets.build(person: person { $0.conditions = [.diabetes]; $0.insulin = true })
        #expect(targets.notes.contains { $0.contains("insulin") })
    }

    @Test func goalWeightUnderTheHealthyRangeWarns() {
        // 165 cm: healthy from about 50.4 kg.
        #expect(FitnessTargets.goalWeightWarning(person { $0.goalWeightKg = 45 }) != nil)
        #expect(FitnessTargets.goalWeightWarning(person { $0.goalWeightKg = 58 }) == nil)
    }

    @Test func bmiCaveats() {
        #expect(person(age: 15).bmiCaveat?.contains("growth charts") == true)
        #expect(person { $0.womensHealthOn = true; $0.lifeStage = .pregnant }.bmiCaveat?.contains("pregnancy") == true)
        #expect(person().bmiCaveat == nil)
    }

    @Test func dietPlansWarnForMedicalDiets() {
        #expect(DietPlanKind.protein.caution(for: person { $0.conditions = [.kidneyDisease] }) != nil)
        #expect(DietPlanKind.fuel.caution(for: person { $0.conditions = [.diabetes] }) != nil)
        #expect(DietPlanKind.lean.caution(for: person(age: 16)) != nil)
        #expect(DietPlanKind.balanced.caution(for: person()) == nil)
    }

    @Test func inputLimits() {
        #expect(FitnessLimits.problem(grams: 150) == nil)
        #expect(FitnessLimits.problem(grams: 10_000) != nil)
        #expect(FitnessLimits.problem(quickCalories: 600, macros: [30, 50, 20]) == nil)
        #expect(FitnessLimits.problem(quickCalories: 60_000, macros: []) != nil)
        #expect(FitnessLimits.problem(bodyFat: 22, waistCm: 84) == nil)
        #expect(FitnessLimits.problem(bodyFat: 150, waistCm: nil) != nil)
        #expect(FitnessLimits.problem(bodyFat: nil, waistCm: 900) != nil)
    }
}

struct OtherAppsFoodTests {
    private let noon = Date(timeIntervalSince1970: 1_780_000_000)

    @Test func theSameMealFromTwoAppsCountsOnce() {
        let entries = [
            LoggedFood(source: "com.myfitnesspal", name: "Poha", time: noon, amount: 250),
            LoggedFood(source: "com.cronometer", name: "poha", time: noon.addingTimeInterval(600), amount: 260),
        ]
        #expect(LoggedFood.deduplicated(entries).count == 1)
    }

    @Test func secondsFromTheSameAppStay() {
        let entries = [
            LoggedFood(source: "com.myfitnesspal", name: "Roti", time: noon, amount: 120),
            LoggedFood(source: "com.myfitnesspal", name: "Roti", time: noon.addingTimeInterval(300), amount: 120),
        ]
        #expect(LoggedFood.deduplicated(entries).count == 2)
    }

    @Test func differentMealsStay() {
        let entries = [
            LoggedFood(source: "a", name: "Dal", time: noon, amount: 200),
            LoggedFood(source: "b", name: "Dal", time: noon.addingTimeInterval(4 * 3600), amount: 200),
            LoggedFood(source: "b", name: "Rice", time: noon, amount: 200),
        ]
        #expect(LoggedFood.deduplicated(entries).count == 3)
    }

    @Test func barcodeNumbersNoFoodCanHaveAreTurnedAway() {
        #expect(OpenFoodFacts.implausible(Nutrients(calories: 380, protein: 8, carbs: 70, fat: 6, sugar: 12)) == nil)
        #expect(OpenFoodFacts.implausible(Nutrients(calories: 2400, protein: 8, carbs: 70, fat: 6)) != nil)
        #expect(OpenFoodFacts.implausible(Nutrients(calories: 500, protein: 40, carbs: 80, fat: 30)) != nil)
        #expect(OpenFoodFacts.implausible(Nutrients(calories: 300, protein: 5, carbs: 20, fat: 2, sugar: 60)) != nil)
    }
}

@MainActor
struct MetricsFlagTests {
    private func days(_ count: Int, sleep: Double, steps: Double) -> [DaySnapshot] {
        (0..<count).map { DaySnapshot(date: Date(timeIntervalSince1970: Double($0) * 86_400), sleepHours: sleep, steps: steps, restingHeartRate: 60,
                                      symptomNotes: 0, fatigue: false, dosesDue: 0, dosesTaken: 0) }
    }

    @Test func samplesNeverMoveTheScore() {
        let score = HealthProfileEngine.score(from: days(7, sleep: 3, steps: 500), metricsAreReal: false)
        #expect(!score.components.contains { $0.name == "Sleep" || $0.name == "Activity" })
        let real = HealthProfileEngine.score(from: days(7, sleep: 3, steps: 500), metricsAreReal: true)
        #expect(real.components.contains { $0.name == "Sleep" })
        #expect(real.overall < score.overall)
    }

    @Test func noMetricsLeavesOutTheirInsights() {
        let cards = HealthProfileEngine.cards(from: days(14, sleep: 7, steps: 8000), score: ProfileScore(overall: 1, components: []), goalCount: 0, count: 10, metrics: .none)
        #expect(cards.allSatisfy { !$0.usesSampleData })
    }

    @Test func disagreeingSignalsAreNamed() {
        let score = ProfileScore(overall: 0.6, components: [ScoreComponent(name: "Medicines", value: 1), ScoreComponent(name: "Symptoms", value: 0.2)])
        let mixed = HealthProfileEngine.disagreement(score)
        #expect(mixed?.text.contains("Medicines") == true)
        #expect(HealthProfileEngine.disagreement(ProfileScore(overall: 0.9, components: [ScoreComponent(name: "A", value: 0.9), ScoreComponent(name: "B", value: 0.85)])) == nil)
    }

    @Test func samplesThenAppleHealth() {
        let data = MetricsData.shared
        data.clear()
        #expect(data.source == .none)
        data.apply(kind: "metric_day", id: "2026-12-01", payload: ["sleep": 7.5, "steps": 9000, "restingHeartRate": 61])
        #expect(data.isSample)
        #expect(!data.isReal)

        data.record(days: [MetricsData.key(.now): MetricDay(sleep: 6, steps: 4000, restingHeartRate: 70)], detail: MetricsDetailData())
        #expect(data.isReal)
        // The server's samples are ignored once Apple Health is in, and never mix with it.
        data.apply(kind: "metric_day", id: "2026-12-02", payload: ["sleep": 9, "steps": 20000, "restingHeartRate": 50])
        #expect(data.isReal)
        #expect(data.exactDay(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 2)) ?? .now) == nil)
        #expect(data.exactDay(.now)?.steps == 4000)

        data.forgetAppleHealth()
        #expect(data.source == .none)
        data.clear()
    }

    @Test func checksNeverFireOnSamples() {
        let data = MetricsData.shared
        data.clear()
        for offset in 0..<5 {
            let day = Calendar.current.date(byAdding: .day, value: -offset, to: .now) ?? .now
            data.apply(kind: "metric_day", id: MetricsData.key(day), payload: ["sleep": 4, "steps": 1000, "restingHeartRate": 110])
        }
        let goal = PersonalGoal(area: .restingHeartRate, kind: .check, text: "Alert me if resting heart rate goes above 80 bpm for 3 days in a row.", isFromCare: false)
        let records = CheckEngine.Records(notes: [], documents: [], medications: [], plan: nil, goals: [goal])
        #expect(CheckEngine.status(for: goal, records: records).state == .unsupported)

        data.record(days: Dictionary(uniqueKeysWithValues: (0..<5).map { offset in
            (MetricsData.key(Calendar.current.date(byAdding: .day, value: -offset, to: .now) ?? .now), MetricDay(sleep: 4, steps: 1000, restingHeartRate: 110))
        }), detail: MetricsDetailData())
        #expect(CheckEngine.status(for: goal, records: records).state == .triggered)
        data.clear()
    }

    @Test func firedMarksMergeWithoutRepeats() {
        #expect(CheckEngine.mergedMarks(["a@1", "b@1"], ["b@1", "c@2"]) == ["a@1", "b@1", "c@2"])
    }
}

@MainActor
struct SleepWeekTests {
    private func nights(_ hours: [Double]) -> [SleepNight] {
        hours.enumerated().map { SleepNight(id: $0.offset, hours: $0.element, bedtime: 23, wake: 23 + $0.element) }
    }

    @Test func aWeekWithNoSleepRecordedAveragesZero() {
        #expect(SleepTab.averageHours([]) == 0)
        #expect(SleepTab.averageHours(nights([0, 0, 0, 0, 0, 0, 0])) == 0)
    }

    @Test func onlyTheNightsMeasuredCountTowardsTheAverage() {
        #expect(SleepTab.averageHours(nights([0, 0, 0, 0, 0, 7, 8])) == 7.5)
        #expect(SleepTab.averageHours(nights([6, 8])) == 7)
    }
}

@MainActor
struct MetricsEmptyTests {
    @Test func nothingReadMeansEveryTabIsEmpty() {
        let data = MetricsData.shared
        data.clear()
        data.record(days: [:], detail: MetricsDetailData())
        #expect(!MetricsSample.hasSleep)
        #expect(!MetricsSample.hasActivity)
        #expect(!MetricsSample.hasVitals)
        #expect(!MetricsSample.hasAnything)
        data.clear()
    }

    @Test func aTabWithSomethingInItIsNotEmpty() {
        let data = MetricsData.shared
        data.clear()
        var detail = MetricsDetailData()
        detail.nights = [.init(hours: 7.5, bedtime: 23, wake: 30.5)]
        detail.weekSteps = [0, 0, 0, 0, 0, 0, 4000]
        data.record(days: [:], detail: detail)
        #expect(MetricsSample.hasSleep)
        #expect(MetricsSample.hasActivity)
        #expect(!MetricsSample.hasVitals)
        #expect(MetricsSample.hasAnything)
        data.clear()
    }
}
