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
        #expect(Calendar.current.isDate(read, inSameDayAs: born))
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
        #expect(Birthday.date(in: defaults).map { Calendar.current.isDate($0, inSameDayAs: born) } == true)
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
        // The samples went with Apple Health's numbers: they're asked for again from the start.
        #expect(data.needsSamples)
        data.samplesAsked()
        #expect(!data.needsSamples)
        data.clear()
    }

    @Test func aDayAheadNeverStandsInForToday() {
        let data = MetricsData.shared
        data.clear()
        let ahead = Calendar.current.date(byAdding: .day, value: 50, to: .now) ?? .now
        data.apply(kind: "metric_day", id: MetricsData.key(ahead), payload: ["sleep": 7, "steps": 10793, "restingHeartRate": 60])
        // Only a day still to come is here (18 Dec: it showed as today's 10,793 steps on every screen).
        #expect(data.day(.now).steps == 0)
        #expect(data.exactDay(.now) == nil)
        #expect(data.needsSamples)
        data.apply(kind: "metric_day", id: MetricsData.key(.now), payload: ["sleep": 7, "steps": 5522, "restingHeartRate": 63])
        #expect(data.day(.now).steps == 5522)
        #expect(!data.needsSamples)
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

/// Strength sessions list only the gym set (the 23 exercises with a demo), and a plan from before it moves onto it.
struct GymSetTests {
    @Test func strengthSessionsUseOnlyExercisesWithADemo() {
        for minutes in [20, 30, 45, 60] {
            var answers = WorkoutAnswers()
            answers.goal = .leanBulking
            answers.days = [2, 3, 4, 5, 6, 7]
            answers.minutes = minutes
            let plan = WorkoutPlanner.build(answers, context: PlanContext())
            let main = plan.sessions.filter { $0.kind == .strength }.flatMap(\.main)
            #expect(!main.isEmpty)
            #expect(plan.exerciseSet == WorkoutPlanner.gymSet)
            for exercise in main {
                #expect(ExerciseDemos.all[exercise.name.lowercased()] != nil, "\(exercise.name) has no demo")
            }
        }
    }

    @Test func anOlderPlanMovesOntoTheGymSetAndKeepsItsSessions() {
        let warmup = [PlanExercise(id: "march", name: "Marching on the spot", minutes: 3)]
        let strength = PlanSession(id: "strengthA-2", weekday: 2, kind: .strength, title: "Full body A", focus: "Legs, push and core", minutes: 30, warmup: warmup, main: [PlanExercise(id: "squat", name: "Goblet squat", sets: 3, reps: "10")], cooldown: [])
        let cardio = PlanSession(id: "cardio-4", weekday: 4, kind: .cardio, title: "Brisk walk", focus: "Heart", minutes: 30, warmup: warmup, main: [PlanExercise(id: "walk", name: "Brisk walk", minutes: 25)], cooldown: [])
        let old = PlanContent(title: "Old", sessions: [strength, cardio])
        let moved = WorkoutPlanner.withGymSet(old, answers: WorkoutAnswers(), context: PlanContext())
        #expect(moved.exerciseSet == WorkoutPlanner.gymSet)
        #expect(moved.sessions.map(\.id) == ["strengthA-2", "cardio-4"])
        #expect(moved.sessions[0].warmup == warmup)
        #expect(moved.sessions[1] == cardio)
        #expect(!moved.sessions[0].main.isEmpty)
        #expect(moved.sessions[0].main.allSatisfy { ExerciseDemos.all[$0.name.lowercased()] != nil })
    }
}

/// Workout splits: each split's days in order, a split that needs more strength days takes cardio days (never the
/// one a fat-loss plan keeps) or isn't offered, the recommendation, and the body limits still deciding the moves.
struct WorkoutSplitTests {
    private func answers(_ goal: TrainingGoal, days: Set<Int>, level: TrainingLevel = .regular, split: WorkoutSplit? = nil) -> WorkoutAnswers {
        var answers = WorkoutAnswers()
        answers.goal = goal
        answers.days = days
        answers.level = level
        answers.minutes = 45
        answers.likes = [.walking]
        answers.split = split
        return answers
    }

    @Test func eachSplitGoesThroughItsDaysInOrder() {
        let six: Set<Int> = [2, 3, 4, 5, 6, 7]
        let ppl = WorkoutPlanner.build(answers(.leanBulking, days: six, split: .pushPullLegs), context: PlanContext())
        // Lean bulking on six days has four strength days: Push, Pull, Legs, then Push again.
        #expect(ppl.sessions.filter { $0.kind == .strength }.map(\.title) == ["Push day", "Pull day", "Legs day", "Push day"])
        let bro = WorkoutPlanner.build(answers(.leanBulking, days: six, split: .bro), context: PlanContext())
        // Bro split needs five: one cardio day becomes a strength day, and the plan says so.
        #expect(bro.sessions.filter { $0.kind == .strength }.map(\.title) == ["Chest day", "Back day", "Legs day", "Shoulders day", "Arms day"])
        #expect(bro.notes.first?.source == "Your split")
        // The second Push day of the week isn't the first one again.
        let pushes = ppl.sessions.filter { $0.title == "Push day" }.map { $0.main.map(\.name) }
        #expect(pushes.count == 2 && pushes[0] != pushes[1])
        // Every split day is made from the gym set.
        for split in WorkoutSplit.allCases {
            let plan = WorkoutPlanner.build(answers(.leanBulking, days: six, split: split), context: PlanContext())
            for exercise in plan.sessions.filter({ $0.kind == .strength }).flatMap(\.main) {
                #expect(ExerciseDemos.all[exercise.name.lowercased()] != nil, "\(exercise.name) has no demo")
            }
        }
    }

    @Test func aSplitThatDoesntFitIsntBuilt() {
        // Fat loss on three days: two strength days and the one cardio day it keeps. Push / Pull / Legs can't fit.
        let short = answers(.fatLoss, days: [2, 4, 6], split: .pushPullLegs)
        #expect(WorkoutPlanner.fit(.pushPullLegs, answers: short, context: PlanContext()) == nil)
        #expect(WorkoutPlanner.fit(.upperLower, answers: short, context: PlanContext()) == WorkoutPlanner.SplitFit(strengthDays: 2, fromCardio: 0))
        // A saved split that no longer fits is built as full body.
        let plan = WorkoutPlanner.build(short, context: PlanContext())
        #expect(plan.sessions.filter { $0.kind == .strength }.allSatisfy { $0.title.hasPrefix("Full body") })
        #expect(plan.sessions.contains { $0.kind == .cardio })
    }

    @Test func theRecommendationFollowsTheWeek() {
        #expect(WorkoutPlanner.recommendedSplit(answers(.leanBulking, days: [2, 4, 6], level: .new), context: PlanContext()) == .fullBody)
        #expect(WorkoutPlanner.recommendedSplit(answers(.leanBulking, days: [2, 3, 4, 5]), context: PlanContext()) == .pushPullLegs)
        #expect(WorkoutPlanner.recommendedSplit(answers(.leanBulking, days: [2, 3, 4, 5, 6, 7]), context: PlanContext()) == .upperLower)
        #expect(WorkoutPlanner.recommendedSplit(answers(.cardio, days: [2, 3, 4, 5, 6, 7]), context: PlanContext()) == .fullBody)
        // The recommended split never takes a cardio day.
        for goal in TrainingGoal.allCases {
            for count in 1...6 {
                let week = answers(goal, days: Set([2, 3, 4, 5, 6, 7].prefix(count)))
                let fit = WorkoutPlanner.fit(WorkoutPlanner.recommendedSplit(week, context: PlanContext()), answers: week, context: PlanContext())
                #expect(fit?.fromCardio == 0)
            }
        }
    }

    @Test func limitsStillDecideTheMoves() {
        var bro = answers(.leanBulking, days: [2, 3, 4, 5, 6, 7], split: .bro)
        bro.limits = [.shoulders]
        let plan = WorkoutPlanner.build(bro, context: PlanContext())
        let names = plan.sessions.filter { $0.kind == .strength }.flatMap(\.main).map(\.name)
        for unsafe in ["Machine shoulder press", "Smith machine bench press", "Smith machine incline press", "Overhead cable triceps extension"] {
            #expect(!names.contains(unsafe))
        }
        // Shoulders day keeps to shoulders (and core): fewer moves, one more set each, never a leg move.
        let shoulders = plan.sessions.first { $0.title == "Shoulders day" }?.main ?? []
        #expect(!shoulders.isEmpty && shoulders.allSatisfy { ($0.sets ?? 0) == 4 })
        #expect(shoulders.allSatisfy { !Self.legMoves.contains($0.name) })
    }

    private static let legMoves: Set<String> = ["Leg press", "Leg extension", "Smith machine Romanian deadlift", "Lying leg curl",
                                                "Hip abduction machine", "Cable glute kickback", "Seated calf raise"]

    @Test func aDayOnlyTrainsItsOwnMuscles() {
        let six: Set<Int> = [2, 3, 4, 5, 6, 7]
        for minutes in [20, 30, 45, 60] {
            var week = answers(.leanBulking, days: six, split: .pushPullLegs)
            week.minutes = minutes
            let plan = WorkoutPlanner.build(week, context: PlanContext())
            // Push and Pull days have no leg move; Legs day has nothing else but core.
            for session in plan.sessions where session.title == "Push day" || session.title == "Pull day" {
                #expect(session.main.allSatisfy { !Self.legMoves.contains($0.name) }, "\(session.title) at \(minutes) min")
            }
            let upper = ["Smith machine bench press", "Smith machine incline press", "Pec deck", "Lat pulldown", "Seated cable row", "Machine shoulder press",
                         "Cable lateral raise", "Reverse pec deck", "Cable biceps curl", "Cable triceps pushdown", "Rope hammer curl",
                         "Overhead cable triceps extension", "Machine preacher curl"]
            for session in plan.sessions where session.title == "Legs day" {
                #expect(session.main.allSatisfy { !upper.contains($0.name) })
            }
        }
        // The two-day Push / Pull shares the legs out, and says so in its day names.
        let twoDay = WorkoutPlanner.build(answers(.leanBulking, days: six, split: .pushPull), context: PlanContext())
        #expect(Set(twoDay.sessions.filter { $0.kind == .strength }.map(\.title)) == ["Push and quads", "Pull and hamstrings"])
    }

    @Test func aMobilityDayCanBecomeASplitDayButNotForABack() {
        // Fat loss on four days with yoga: strength, cardio, strength, mobility. Push / Pull / Legs takes the mobility day.
        var week = answers(.fatLoss, days: [2, 4, 6, 7], split: .pushPullLegs)
        week.likes = [.yoga]
        #expect(WorkoutPlanner.fit(.pushPullLegs, answers: week, context: PlanContext()) == WorkoutPlanner.SplitFit(strengthDays: 3, fromCardio: 0, fromMobility: 1))
        let plan = WorkoutPlanner.build(week, context: PlanContext())
        #expect(plan.sessions.filter { $0.kind == .strength }.map(\.title) == ["Push day", "Pull day", "Legs day"])
        #expect(plan.sessions.contains { $0.kind == .cardio })
        // With a back problem the mobility day stays, so it doesn't fit.
        var back = PlanContext()
        back.backCare = true
        #expect(WorkoutPlanner.fit(.pushPullLegs, answers: week, context: back) == nil)
    }
}

/// Every exercise drawer has a "How to" (7 Dec): no exercise is left with only its name.
struct ExerciseGuideTests {
    /// What the general guide for an unknown exercise says first.
    private let general = ExerciseGuides.guide(for: "Something no plan has ever had").steps

    @Test func theDemoAccountsExercisesHaveTheirOwnGuides() {
        // The names in server/app/seed/fitness.py that have no demo.
        for name in ["Marching on the spot", "Arm circles", "Brisk walk", "Faster walk", "Walk or cycle", "Hamstring and hip stretch"] {
            let guide = ExerciseGuides.guide(for: name)
            #expect(!guide.steps.isEmpty && guide.steps != general, "\(name)")
        }
        #expect(ExerciseGuides.guide(for: "Marching on the spot") == ExerciseGuides.guide(for: "March in place"))
    }

    @Test func thePlannersOwnExercisesHaveTheirOwnGuides() {
        for name in ["March in place", "Easy walk or spin", "Arm circles and leg swings", "Easy walk", "Slow breathing, seated",
                     "Slow breathing, lying down", "Steady run", "Long steady swim", "Cycle intervals", "Pelvic floor squeezes"] {
            #expect(ExerciseGuides.guide(for: name).steps != general, "\(name)")
        }
    }

    @Test func anyOtherNameStillGetsAHowTo() {
        #expect(!general.isEmpty)
        // By its kind, on whole words: a spine stretch is a stretch, never a bike ride.
        #expect(ExerciseGuides.guide(for: "Spine stretch") == ExerciseGuides.guide(for: "Calf stretch"))
        #expect(ExerciseGuides.guide(for: "Spine stretch") != ExerciseGuides.guide(for: "Easy spin"))
    }
}
