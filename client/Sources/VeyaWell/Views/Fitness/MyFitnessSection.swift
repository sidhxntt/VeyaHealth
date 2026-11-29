import SwiftData
import SwiftUI

/// My Fitness's tools, on the same rearrangeable board as My Health's.
enum FitnessTile: String, BoardTile, CaseIterable {
    case food, workouts, weight, goals, activity, challenge

    var wide: Bool { self == .activity || self == .challenge }

    var faceHeight: CGFloat {
        switch self {
        case .food, .workouts, .weight, .goals: 178
        case .activity: 150
        case .challenge: 170
        }
    }

    static let standard: [FitnessTile] = [.food, .workouts, .weight, .goals, .activity, .challenge]
}

/// The My Fitness side of My Health: today's food at a glance, the history row, and the board
/// (Food and Calories, Workout Plans, Weight and Body, Fitness Goals, Activity, Fitness Challenges).
/// The hero above it is My Health's, saying MY FITNESS. See DESIGN.md › My Fitness.
struct MyFitnessSection: View {
    var gap: CGFloat = 14
    var appeared: Bool
    @Binding var boardHolding: Bool
    var onOpen: (MyHealthView.Section) -> Void

    @Query(sort: \FoodEntry.day) private var foods: [FoodEntry]
    @Query(sort: \WeightEntry.day) private var weights: [WeightEntry]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var workoutPlans: [WorkoutPlan]
    @Query private var goals: [PersonalGoal]
    @Query(sort: \PersonalChallenge.createdAt, order: .reverse) private var challenges: [PersonalChallenge]
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @AppStorage(ProfileKeys.name) private var name = ""
    @AppStorage(ProfileKeys.watchConnected) private var watchConnected = false
    private let profileWatch = ProfileWatch()

    var body: some View {
        let _ = profileWatch.stamp
        let summary = FitnessSummary(foods: foods.map(\.snapshot), weights: weights.map(\.snapshot))
        let targets = FitnessTargets.today
        let hide = UserProfile.current.details.hideCalories ?? false

        VStack(spacing: gap) {
            FitnessTodayCard(today: summary.total(on: .now), targets: targets, hide: hide, steps: FitnessActivity.stepsToday) {
                onOpen(.food)
            }
            .reveal(appeared, delay: 0.09, rise: 20)

            historyButton(summary)
                .reveal(appeared, delay: 0.11, rise: 20)

            HealthBoard(
                tiles: FitnessTile.standard,
                storageKey: "myFitness.cardOrder",
                gap: gap,
                revealDelay: 0.14,
                lead: AnyView(Eyebrow("\(firstName) · My Fitness")),
                isHolding: $boardHolding,
                appeared: appeared,
                onOpen: { open($0) }
            ) { tile in
                switch tile {
                case .food:
                    face("Food and\nCalories", line: foodLine(summary, targets: targets, hide: hide), tint: Theme.Depth.food, trailing: false)
                case .workouts:
                    face("Personal\nWorkout\nPlans", line: workoutLine, tint: Theme.Depth.workouts, trailing: true)
                case .weight:
                    face("Weight\nand Body", line: weightLine(summary), tint: Theme.Depth.weight, trailing: false)
                case .goals:
                    face("Fitness\nGoals and\nChecks", line: goalsLine, tint: Theme.Depth.fitnessGoals, trailing: true)
                case .activity:
                    activityCard
                case .challenge:
                    challengeCard
                }
            }
        }
    }

    private var firstName: String {
        name.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? "You"
    }

    private func open(_ tile: FitnessTile) {
        guard !boardHolding else { return }
        switch tile {
        case .food: onOpen(.food)
        case .workouts: onOpen(.workouts)
        case .weight: onOpen(.weight)
        case .goals: onOpen(.fitnessGoals)
        case .activity: onOpen(.activity)
        case .challenge: onOpen(.fitnessChallenges)
        }
    }

    // MARK: Lines

    private func foodLine(_ summary: FitnessSummary, targets: FitnessTargets, hide: Bool) -> String {
        let today = summary.total(on: .now)
        if today.isEmpty { return "Log your first meal" }
        if hide { return "\(summary.foods(on: .now).count) logged today" }
        return "\(FoodText.kcal(today.calories)) of \(targets.calories.formatted()) kcal"
    }

    private var workoutLine: String {
        guard let plan = workoutPlans.first else { return "Build your plan" }
        return "Week \(plan.week) · \(plan.doneThisWeek)/\(plan.content.sessions.count) this week"
    }

    private func weightLine(_ summary: FitnessSummary) -> String {
        guard let latest = summary.latestWeight else { return "Log a weigh-in" }
        if let change = summary.trendChange(days: 7), abs(change) >= 0.05 {
            return "\(FoodText.kg(latest.kg)) kg · \(change > 0 ? "+" : "−")\(FoodText.kg(abs(change))) this week"
        }
        return "\(FoodText.kg(latest.kg)) kg"
    }

    private var goalsLine: String {
        let set = goals.filter { $0.area.program == .workout }
        if set.isEmpty { return "Set a fitness goal" }
        let areas = Set(set.map(\.area)).count
        return "\(set.count) set · \(areas) area\(areas == 1 ? "" : "s")"
    }

    // MARK: Faces

    /// A tool's card face, as My Health's. The board handles tap (open) and hold (move).
    private func face(_ title: String, line: String, tint: DepthTint, trailing: Bool) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 0) {
            Text(title)
                .font(Typography.cardTitle)
                .multilineTextAlignment(trailing ? .trailing : .leading)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 14)
            Text(line)
                .font(Typography.caption)
                .opacity(0.92)
                .multilineTextAlignment(trailing ? .trailing : .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 22)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: trailing ? .topTrailing : .topLeading)
        .depthCard(tint)
        .keyFace(tint, radius: 28)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title.replacingOccurrences(of: "\n", with: " "))
        .accessibilityValue(line)
        .accessibilityAddTraits(.isButton)
    }

    /// Activity, full width: steps and active calories from the watch, and the day's read on training.
    private var activityCard: some View {
        let steps = FitnessActivity.stepsToday
        let active = FitnessActivity.activeToday
        let ready = FitnessReadiness.today
        return HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Activity")
                    .font(Typography.cardTitle)
                Spacer(minLength: 10)
                Text(watchConnected ? ready.title : "Connect your watch")
                    .font(Typography.caption)
                    .opacity(0.92)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if watchConnected {
                VStack(alignment: .trailing, spacing: 6) {
                    stat(steps.map { $0.formatted() } ?? "–", "steps")
                    stat(active.map { Int($0).formatted() } ?? "–", "active kcal")
                }
            } else {
                Image(systemName: "applewatch")
                    .font(Typography.cardTitle)
                    .opacity(0.9)
            }
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .depthCard(Theme.Depth.activity, radius: 30)
        .keyFace(Theme.Depth.activity, radius: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Activity")
        .accessibilityValue(watchConnected ? "\(steps ?? 0) steps, \(Int(active ?? 0)) active calories. \(ready.title)" : "Connect your watch")
        .accessibilityAddTraits(.isButton)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(value)
                .font(Typography.numeral(26))
                .contentTransition(.numericText())
            Text(label)
                .font(Typography.caption)
                .opacity(0.85)
        }
    }

    /// Fitness Challenges: the running fitness challenge with the best streak, with the flame, or an
    /// invitation. Opens Personal Challenges, where Fitness has its own row in the chooser.
    private var challengeCard: some View {
        let running = challenges
            .filter { $0.outcome == .active && ($0.kind == .dailyMove || ($0.kind == .custom && PresetChallenge.fitnessTitles.contains($0.title))) }
            .max { $0.streak < $1.streak }
        return VStack(alignment: .leading, spacing: 0) {
            Text("Fitness\nChallenges")
                .font(Typography.cardTitle)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 14)
            Label(running.map { "\($0.title) · \($0.streak)-day streak" } ?? "Start a challenge", systemImage: running == nil ? "plus.circle.fill" : "flame.fill")
                .font(Typography.caption)
                .lineLimit(2)
                .frame(maxWidth: 150, alignment: .leading)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(height: 170)
        .depthCard(Theme.Depth.fitnessChallenges, radius: 30)
        .overlay(alignment: .bottomTrailing) {
            StreakFlame(week: Self.week(of: running), streak: running?.streak ?? 0, showsCount: false, onColor: true, flameScale: 1.4)
                .fixedSize()
                .scaleEffect(0.66, anchor: .bottom)
                .frame(width: 176, height: 186, alignment: .bottom)
                .padding(.trailing, 10)
                .padding(.bottom, 10)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .keyFace(Theme.Depth.fitnessChallenges, radius: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fitness Challenges")
        .accessibilityValue(running.map { "\($0.title), \($0.streak)-day streak" } ?? "Not started")
        .accessibilityAddTraits(.isButton)
    }

    private static func week(of challenge: PersonalChallenge?) -> [StreakFlame.Day] {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        let today = calendar.startOfDay(for: .now)
        guard let monday = calendar.dateInterval(of: .weekOfYear, for: today)?.start else { return Array(repeating: .todo, count: 7) }
        return (0..<7).map { i in
            let day = calendar.date(byAdding: .day, value: i, to: monday) ?? monday
            guard let challenge else { return day == today ? .today : .todo }
            if challenge.kept(on: day) { return .done }
            if day == today { return .today }
            if day < today && day >= calendar.startOfDay(for: challenge.startDate) { return .missed }
            return .todo
        }
    }

    /// Fitness history: the weeks at a glance and the monthly report.
    private func historyButton(_ summary: FitnessSummary) -> some View {
        let days = summary.recent(14) { $0.calories }.reversed().map(\.value)
        return Button { onOpen(.fitnessHistory) } label: {
            HStack(spacing: 14) {
                Image(systemName: "calendar.badge.clock")
                    .font(Typography.subtext)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(LinearGradient(colors: [FitnessStyle.light, FitnessStyle.deep], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Fitness history")
                        .font(Typography.button)
                        .foregroundStyle(Theme.ink)
                    Text("Your weeks · training, food and weight · monthly report")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                if days.count > 1 {
                    Sparkline(values: Array(days), color: FitnessStyle.deep)
                        .frame(width: 56, height: 24)
                        .accessibilityHidden(true)
                }
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.subtle.opacity(0.7))
            }
            .padding(14)
            .glassCard(radius: 24)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityHint("Your weeks of training, food and weight, and the monthly report")
    }
}

/// Today's food against the target: the calorie ring, what's left, and the three macros.
struct FitnessTodayCard: View {
    let today: Nutrients
    let targets: FitnessTargets
    var hide = false
    var steps: Int?
    var onOpen: () -> Void = {}

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 18) {
                ZStack {
                    ProgressRing(progress: hide ? 0 : today.calories / Double(max(targets.calories, 1)), lineWidth: 10, color: FitnessStyle.calories, track: FitnessStyle.calories.opacity(0.16))
                        .frame(width: 104, height: 104)
                    VStack(spacing: 0) {
                        if hide {
                            Image(systemName: "fork.knife")
                                .font(Typography.cardTitle)
                                .foregroundStyle(FitnessStyle.calories)
                        } else {
                            let left = Double(targets.calories) - today.calories
                            Text(FoodText.kcal(abs(left)))
                                .font(Typography.numeral(26))
                                .foregroundStyle(Theme.ink)
                                .contentTransition(.numericText())
                            Text(left >= 0 ? "kcal left" : "kcal over")
                                .font(Typography.caption)
                                .foregroundStyle(Theme.subtle)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 9) {
                    Eyebrow("Today", color: FitnessStyle.deep)
                    MacroBar(title: "Protein", value: today.protein, target: Double(targets.protein), color: FitnessStyle.protein, hide: hide)
                    MacroBar(title: "Carbs", value: today.carbs, target: Double(targets.carbs), color: FitnessStyle.carbs, hide: hide)
                    MacroBar(title: "Fat", value: today.fat, target: Double(targets.fat), color: FitnessStyle.fat, hide: hide)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: 26)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Today's food")
        .accessibilityValue(hide ? "\(Int(today.protein)) grams protein" : "\(Int(today.calories)) of \(targets.calories) calories, \(Int(today.protein)) of \(targets.protein) grams protein")
        .accessibilityHint("Opens Food and Calories")
    }
}

/// A macro's grams against its target, as a slim bar.
struct MacroBar: View {
    let title: String
    let value: Double
    let target: Double
    let color: Color
    var hide = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(Typography.caption)
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 6)
                Text("\(FoodText.grams(value))\(hide ? "" : " / \(FoodText.grams(target))") g")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
                    .monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.16))
                    Capsule().fill(color)
                        .frame(width: geo.size.width * min(1, target > 0 ? value / target : 0))
                }
            }
            .frame(height: 6)
            .animation(.snappy, value: value)
        }
    }
}

/// How ready the body looks for training today, from resting heart rate and last night's sleep
/// (the watch's numbers in Daily Metrics). A nudge, not a rule.
@MainActor
enum FitnessReadiness {
    enum Read { case train, steady, easy, unknown }

    struct Today {
        let read: Read
        let title: String
        let detail: String
    }

    static var today: Today {
        guard FitnessActivity.connected else {
            return Today(read: .unknown, title: "Connect your watch", detail: "Resting heart rate and sleep tell how ready you are to train.")
        }
        let data = MetricsData.shared
        let calendar = Calendar.current
        let now = data.day(.now)
        let usualDays = (7..<35).compactMap { offset -> Double? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: .now) else { return nil }
            let value = data.day(day).restingHeartRate
            return value > 0 ? value : nil
        }
        let usual = usualDays.isEmpty ? nil : usualDays.reduce(0, +) / Double(usualDays.count)
        let sleep = now.sleep
        let rhr = now.restingHeartRate
        guard rhr > 0 || sleep > 0 else {
            return Today(read: .unknown, title: "No watch data today yet", detail: "It reads your resting heart rate and sleep once they sync.")
        }
        let raised = usual.map { rhr > 0 && rhr >= $0 + 5 } ?? false
        let short = sleep > 0 && sleep < 6
        let rested = sleep >= 7 && !(usual.map { rhr > $0 + 2 } ?? false)
        let sleepText = sleep > 0 ? HealthProfileEngine.hours(sleep) : "no sleep data"
        let rhrText = rhr > 0 ? "\(Int(rhr.rounded())) bpm" + (usual.map { " (usual \(Int($0.rounded())))" } ?? "") : "no resting heart rate"
        if raised || short {
            return Today(read: .easy, title: "Go easy today", detail: "Resting heart rate \(rhrText), sleep \(sleepText). A walk, stretching or a light session suits today.")
        }
        if rested {
            return Today(read: .train, title: "Good day to train", detail: "Resting heart rate \(rhrText), sleep \(sleepText). You look recovered.")
        }
        return Today(read: .steady, title: "Steady day", detail: "Resting heart rate \(rhrText), sleep \(sleepText). Train as planned and see how you feel.")
    }
}
