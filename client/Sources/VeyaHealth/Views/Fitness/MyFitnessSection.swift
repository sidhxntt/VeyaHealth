import SwiftData
import SwiftUI

/// My Fitness's tools, on the same rearrangeable board as My Health's.
enum FitnessTile: String, BoardTile, CaseIterable {
    case food, workouts, weight, goals, activity, challenge

    var wide: Bool { self == .activity || self == .challenge }

    var faceHeight: CGFloat {
        switch self {
        case .food, .workouts, .weight, .goals: 178
        case .activity: 300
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
    /// The cards hidden from the arrow by the title (7 Dec); any of them can be.
    @AppStorage(HiddenCards.myFitnessKey) private var hiddenRaw = ""
    private let profileWatch = ProfileWatch()
    /// The intro's third photograph, which My Health stands this side on (DESIGN.md › Home › On the photograph).
    @Environment(\.photoTheme) private var photoEnvironment
    private var photo: PhotoTheme { photoEnvironment ?? .fitness }

    var body: some View {
        let _ = profileWatch.stamp
        let summary = FitnessSummary(foods: foods.map(\.snapshot), weights: weights.map(\.snapshot))
        let targets = FitnessTargets.today
        let hide = UserProfile.current.details.hideCalories ?? false

        VStack(spacing: gap) {
            // Today's food and Fitness history are lights in the blur contexts above now (5 Dec, MyHealthView).
            let hidden = HiddenCards.decode(hiddenRaw)
            let tiles = FitnessTile.standard.filter { !hidden.contains($0.rawValue) }
            HealthBoard(
                tiles: tiles,
                storageKey: "myFitness.cardOrder",
                gap: gap,
                revealDelay: 0.14,
                lead: AnyView(Eyebrow("\(firstName) · My Fitness", color: photo.cream.opacity(0.78))),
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
            if tiles.isEmpty {
                Text("All of My Fitness's cards are hidden. Tap the arrow by My Fitness to show them again.")
                    .font(Typography.subtext)
                    .foregroundStyle(photo.soft)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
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
        // "First" only for someone who's never logged one ("Log your first meal" on a 64-day streak, 18 Dec).
        if today.isEmpty { return summary.foods.isEmpty ? "Log your first meal" : "Nothing logged yet today" }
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
        .foregroundStyle(photo.cream)
        .padding(.horizontal, 22)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: trailing ? .topTrailing : .topLeading)
        .photoGlass(radius: 28)
        .keyFace(edge: photo.lip, radius: 28, hollow: true)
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
        // Construct's hub routes (5 Dec): what Activity reads (the watch, the phone, the plan) running into it,
        // and what it gives (active kcal, steps, the food target) running out. Today's own figures under it.
        let foot: String = watchConnected
            ? "\(steps.map { $0.formatted() } ?? "–") steps · \(active.map { Int($0).formatted() } ?? "–") active kcal"
            : "Connect your watch"
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Activity")
                    .font(Typography.cardTitle)
                Spacer(minLength: 8)
                Text(watchConnected ? ready.title : "No watch yet")
                    .font(Typography.caption)
                    .opacity(0.85)
                    .lineLimit(1)
            }
            HubRoutes(
                inputs: ["Watch", "Phone", "Plan"],
                outputs: ["Active kcal", "Steps", "Food"],
                accent: FitnessStyle.calories,
                ink: photo.cream,
                tile: photo.cream.opacity(0.12),
                pillFill: photo.deep.opacity(0.55)
            )
            .frame(maxWidth: .infinity)
            HStack(spacing: 7) {
                Circle().fill(FitnessStyle.calories).frame(width: 6, height: 6)
                Text(foot.uppercased())
                    .font(Typography.eyebrow)
                    .tracking(0.6)
                    .opacity(0.7)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .foregroundStyle(photo.cream)
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .photoGlass(radius: 30)
        .keyFace(edge: photo.lip, radius: 30, hollow: true)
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
            Label(running.map { "\($0.title) · \($0.streak)-day streak" } ?? "Start a fitness challenge", systemImage: running == nil ? "plus.circle.fill" : "flame.fill")
                .font(Typography.caption)
                .lineLimit(2)
                .frame(maxWidth: 150, alignment: .leading)
        }
        .foregroundStyle(photo.cream)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .frame(height: 170)
        .photoGlass(radius: 30)
        .overlay(alignment: .trailing) {
            // Construct's orbit text (5 Dec, in place of the streak flame, as on Personal Challenges): "Fitness
            // Challenges" round the ring in the photograph's light, the running one and its streak turning the
            // other way on the inked disc, a sparkle in the middle. It plays by itself; the card opens it.
            // "A fitness challenge": a health challenge may be running, and this card isn't about that one (18 Dec).
            let streak = running.map { "\($0.title) · \($0.streak)-day streak" } ?? "Start a fitness challenge"
            OrbitText(
                text: "Fitness Challenges",
                inner: streak,
                glyph: .sparkle,
                ink: Color(hex: 0x16150F),
                ring: photo.cream,
                paper: photo.cream,
                interactive: false,
                label: "Fitness Challenges. \(streak)."
            )
            .frame(width: 124, height: 124)
            .padding(.trailing, 22)
        }
        .keyFace(edge: photo.lip, radius: 30, hollow: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fitness Challenges")
        .accessibilityValue(running.map { "\($0.title), \($0.streak)-day streak" } ?? "Not started")
        .accessibilityAddTraits(.isButton)
    }
}

/// Today's food against the target: the calorie ring, what's left, and the three macros.
struct FitnessTodayCard: View {
    let today: Nutrients
    let targets: FitnessTargets
    var hide = false
    var steps: Int?
    var onOpen: () -> Void = {}
    /// On My Fitness's photograph: words in its light, its smoked glass.
    @Environment(\.photoTheme) private var photo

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
                                .foregroundStyle(photo?.cream ?? Theme.ink)
                                .contentTransition(.numericText())
                            Text(left >= 0 ? "kcal left" : "kcal over")
                                .font(Typography.caption)
                                .foregroundStyle(photo?.soft ?? Theme.subtle)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 9) {
                    Eyebrow("Today", color: photo.map { $0.cream.opacity(0.78) } ?? FitnessStyle.deep)
                    MacroBar(title: "Protein", value: today.protein, target: Double(targets.protein), color: FitnessStyle.protein, hide: hide)
                    MacroBar(title: "Carbs", value: today.carbs, target: Double(targets.carbs), color: FitnessStyle.carbs, hide: hide)
                    MacroBar(title: "Fat", value: today.fat, target: Double(targets.fat), color: FitnessStyle.fat, hide: hide)
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveGlass(radius: 26)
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
    @Environment(\.photoTheme) private var photo

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(Typography.caption)
                    .foregroundStyle(photo?.cream ?? Theme.ink)
                Spacer(minLength: 6)
                Text("\(FoodText.grams(value))\(hide ? "" : " / \(FoodText.grams(target))") g")
                    .font(Typography.caption)
                    .foregroundStyle(photo?.soft ?? Theme.subtle)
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
        // Only the person's own numbers say how ready they are: never the demo account's samples.
        guard data.isReal else {
            return Today(read: .unknown, title: data.isSample ? "Sample numbers, not yours" : "Connect Apple Health",
                         detail: "Connect Apple Health in Daily Metrics: your resting heart rate and sleep tell how ready you are to train.")
        }
        let calendar = Day.calendar
        let now = data.exactDay(.now) ?? MetricDay()
        let usualDays = (7..<35).compactMap { offset -> Double? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: .now) else { return nil }
            let value = data.exactDay(day)?.restingHeartRate ?? 0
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
