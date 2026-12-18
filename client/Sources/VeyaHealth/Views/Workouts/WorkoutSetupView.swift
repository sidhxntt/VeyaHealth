import Inject
import SwiftData
import SwiftUI

/// "Build Your Workout Plan": a guided form in the goal's colour, one question at
/// a time (goal, level, days, time, equipment, what you enjoy, what to work
/// around, how to split the strength days), with what the plan takes from the Health Profile underneath. Builds
/// (or rebuilds) the plan with `WorkoutPlanner`. See DESIGN.md › Personal Workout Plans.
struct WorkoutSetupView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var onDone: () -> Void = {}

    private enum Step: Hashable, CaseIterable { case goal, level, days, minutes, equipment, likes, limits, split, review }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]

    /// Nothing is picked for you: a new plan starts with no days, likes or limits, and the one-answer
    /// questions show no answer until you give one (`answered`).
    @State private var answers: WorkoutAnswers = {
        var blank = WorkoutAnswers()
        blank.days = []
        blank.likes = []
        blank.limits = []
        return blank
    }()
    /// The questions you've answered. Adjusting a saved plan starts with all of them.
    @State private var answered: Set<Step> = []
    @State private var step: Step = .goal
    @State private var forward = true
    @State private var started = false
    @State private var profile = PlanContext()
    @State private var confirmingDelete = false

    private var steps: [Step] { Step.allCases }
    private var index: Int { steps.firstIndex(of: step) ?? 0 }

    /// Each page of the form in its own colour, in the palette's order: orange, blue, green, purple, pink,
    /// brown, then round again. (It used to follow the goal's area, so with no goal picked yet every page
    /// stayed orange.)
    private var tint: DepthTint {
        Theme.Depth.palette[index % Theme.Depth.palette.count]
    }

    /// What's missing on this step, for the toast when Continue is tapped too soon.
    private var missingNote: String {
        switch step {
        case .days: "Pick at least one day."
        case .likes: "Pick at least one thing you like doing."
        case .split: answered.contains(.split) ? "\(chosenSplit.title) doesn't fit your days any more. Pick another split." : "Pick a split to go on."
        default: "Pick an answer to go on."
        }
    }

    private var canContinue: Bool {
        switch step {
        case .days: !answers.days.isEmpty
        case .likes: !answers.likes.isEmpty
        case .goal, .level, .minutes, .equipment, .limits: answered.contains(step)
        case .split: answered.contains(.split) && WorkoutPlanner.fit(chosenSplit, answers: answers, context: profile) != nil
        case .review: true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: back) {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .foregroundStyle(photoTheme?.cream ?? Color.primary)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(plans.isEmpty ? "Build Your Workout Plan" : "Adjust Your Workout Plan")
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    card
                        .padding(.top, 24)
                    profileCard
                        .padding(.top, 16)

                    // Adjusting an existing plan can also remove it.
                    if let plan = plans.first {
                        Button { confirmingDelete = true } label: {
                            Label("Delete plan", systemImage: "trash")
                                .font(Typography.subtext)
                                .foregroundStyle(Theme.Metric.red)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .background(Theme.Metric.red.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(CardButtonStyle())
                        .padding(.top, 16)
                        .confirmationDialog("Delete your workout plan?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button("Delete plan", role: .destructive) { delete(plan) }
                        } message: {
                            Text("Its sessions and workout history are removed. Your workout goals stay.")
                        }
                    }
                }
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .skyBackground(.workouts, entrance: .zoom)
        .safeAreaInset(edge: .bottom) {
            AsyncButton(
                label: step == .review ? (plans.isEmpty ? "Build my plan" : "Rebuild my plan") : "Continue",
                symbol: step == .review ? "sparkles" : "arrow.right",
                tone: step == .review ? tint.base : (photoTheme?.cream ?? Theme.ink),
                savingLine: "Building your plan…",
                savedLabel: "Plan ready",
                savedLine: "Your plan is ready",
                instant: step != .review,
                showsLine: step == .review,
                action: { if step == .review { try build() } else { advance() } },
                onSaved: onDone
            )
            .opacity(canContinue ? 1 : 0.25)
            .frame(maxWidth: .infinity)
            .missingInput(canContinue ? nil : missingNote)
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.bottom, 8)
            .animation(.snappy, value: canContinue)
            .animation(.snappy, value: step)
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .onAppear(perform: start)
        .enableInjection()
    }

    // MARK: Card

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                ForEach(steps.indices, id: \.self) { position in
                    Capsule()
                        .fill(.white.opacity(position <= index ? 1 : 0.28))
                        .frame(height: 4)
                }
            }
            .animation(.snappy, value: index)
            .accessibilityHidden(true)

            HStack(spacing: 10) {
                Image(systemName: symbol(for: step))
                    .font(Typography.subtext)
                    .foregroundStyle(tint.base)
                    .frame(width: 38, height: 38)
                    .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white), in: Circle())
                    .contentTransition(.symbolEffect(.replace))
                Spacer()
                Text("Step \(index + 1) of \(steps.count)")
                    .font(Typography.caption)
                    .opacity(0.85)
            }
            .padding(.top, 18)

            Group {
                switch step {
                case .goal: goalStep
                case .level: levelStep
                case .days: daysStep
                case .minutes: minutesStep
                case .equipment: equipmentStep
                case .likes: likesStep
                case .limits: limitsStep
                case .split: splitStep
                case .review: reviewStep
                }
            }
            .id(step)
            .transition(.asymmetric(
                insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
            ))
            .padding(.top, 16)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        .adaptiveDepthCard(tint, radius: 36)
        .environment(\.formTint, tint)
        .animation(.snappy, value: step)
        .sensoryFeedback(.selection, trigger: step)
    }

    private func question(_ text: String, _ detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text)
                .font(Typography.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .font(Typography.caption)
                    .opacity(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, 6)
    }

    private var goalStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("What are you training for?")
            ForEach(TrainingGoal.allCases) { goal in
                GuidedOption(title: goal.title, selected: answered.contains(.goal) && answers.goal == goal) {
                    answers.goal = goal
                    answered.insert(.goal)
                    advance()
                }
            }
        }
    }

    private var levelStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("Where are you starting from?")
            ForEach(TrainingLevel.allCases) { level in
                GuidedOption(title: "\(level.title) · \(level.detail)", selected: answered.contains(.level) && answers.level == level) {
                    answers.level = level
                    answered.insert(.level)
                    advance()
                }
            }
        }
    }

    private var daysStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            question("Which days can you train?", "Pick up to 6. Rest days matter as much as workouts.")
            HStack(spacing: 6) {
                // Monday first.
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { weekday in
                    let isOn = answers.days.contains(weekday)
                    Button {
                        if isOn { answers.days.remove(weekday) } else if answers.days.count < 6 { answers.days.insert(weekday) }
                    } label: {
                        Text(Calendar.current.veryShortWeekdaySymbols[weekday - 1])
                            .font(Typography.subtext)
                            .foregroundStyle(isOn ? (photoTheme?.deep ?? tint.base) : .white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(isOn ? (photoTheme?.cream ?? Color.white) : Color.white.opacity(photoTheme == nil ? 0.18 : 0.1), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Calendar.current.weekdaySymbols[weekday - 1])
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            Text("\(answers.days.count) day\(answers.days.count == 1 ? "" : "s") a week")
                .font(Typography.caption)
                .opacity(0.9)
        }
    }

    private var minutesStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("How long per session?", "Warm-up and cool-down included.")
            FlowChips([20, 30, 45, 60, 75, 90, 120], selected: answered.contains(.minutes) ? answers.minutes : nil) { minutes in
                answers.minutes = minutes
                answered.insert(.minutes)
                advance()
            } label: { "\($0) min" }
        }
    }

    private var equipmentStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("What can you use?")
            ForEach(Equipment.allCases) { equipment in
                GuidedOption(title: equipment.title, selected: answered.contains(.equipment) && answers.equipment == equipment) {
                    answers.equipment = equipment
                    answered.insert(.equipment)
                    advance()
                }
            }
        }
    }

    private var likesStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("What do you enjoy?", "Pick any. Cardio days use these.")
            FlowLayout(spacing: 8) {
                ForEach(Activity.allCases) { activity in
                    toggleChip(activity.title, symbol: activity.symbol, isOn: answers.likes.contains(activity)) {
                        if answers.likes.contains(activity) { answers.likes.remove(activity) } else { answers.likes.insert(activity) }
                    }
                }
            }
        }
    }

    private var limitsStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question(
                "Anything to work around?",
                profile.suggestedLimits.isEmpty
                    ? "The plan swaps exercises to avoid these."
                    : "Your records mention \(profile.suggestedLimits.map { $0.title.lowercased() }.sorted().joined(separator: " and ")). Pick it if the plan should work around it."
            )
            FlowLayout(spacing: 8) {
                toggleChip("Nothing", symbol: "checkmark", isOn: answered.contains(.limits) && answers.limits.isEmpty) {
                    answers.limits = []
                    answered.insert(.limits)
                }
                ForEach(BodyLimit.allCases) { limit in
                    toggleChip(limit.title, symbol: nil, isOn: answers.limits.contains(limit)) {
                        if answers.limits.contains(limit) { answers.limits.remove(limit) } else { answers.limits.insert(limit) }
                        // Unpicking the last one leaves the question unanswered again.
                        if answers.limits.isEmpty { answered.remove(.limits) } else { answered.insert(.limits) }
                    }
                }
            }
        }
    }

    /// The split picked (a plan from before splits is full body).
    private var chosenSplit: WorkoutSplit { answers.split ?? .fullBody }

    /// How the strength days divide the body: every split, with what its days train. The one that suits the days,
    /// level and goal is marked Recommended (and why is said under the question); one that needs more strength days
    /// than the week has says so, and a tap on it explains instead of picking it.
    private var splitStep: some View {
        let recommended = WorkoutPlanner.recommendedSplit(answers, context: profile)
        return VStack(alignment: .leading, spacing: 10) {
            question("How should your strength days be split?",
                     "Recommended: \(recommended.title). \(WorkoutPlanner.recommendation(answers, context: profile))")
            ForEach(WorkoutSplit.allCases) { split in
                splitOption(split, recommended: split == recommended)
            }
        }
    }

    private func splitOption(_ split: WorkoutSplit, recommended: Bool) -> some View {
        let fit = WorkoutPlanner.fit(split, answers: answers, context: profile)
        let selected = fit != nil && answered.contains(.split) && chosenSplit == split
        let ink: Color = selected ? (photoTheme?.deep ?? tint.base) : .white
        let strength = WorkoutPlanner.fit(.fullBody, answers: answers, context: profile)?.strengthDays ?? 0
        return Button {
            answers.split = split
            answered.insert(.split)
            advance()
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(split.title)
                        .font(Typography.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if recommended {
                        Text("Recommended")
                            .font(Typography.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(ink.opacity(0.16), in: Capsule())
                            .fixedSize()
                    }
                }
                Text(split.detail)
                    .font(Typography.caption)
                    .opacity(0.85)
                    .fixedSize(horizontal: false, vertical: true)
                if fit == nil {
                    Text("Needs \(split.strengthDays) strength days a week; yours has room for \(strength).")
                        .font(Typography.caption)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let fit, fit.fromCardio + fit.fromMobility > 0 {
                    Text([fit.fromCardio == 0 ? nil : fit.fromCardio == 1 ? "One cardio day becomes a strength day." : "\(fit.fromCardio) cardio days become strength days.",
                          fit.fromMobility == 0 ? nil : "Your mobility day becomes a strength day."].compactMap { $0 }.joined(separator: " "))
                        .font(Typography.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? (photoTheme?.cream ?? Color.white) : Color.white.opacity(photoTheme == nil ? 0.18 : 0.1),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .opacity(fit == nil ? 0.5 : 1)
        .missingInput(fit == nil ? "\(split.title) needs \(split.strengthDays) strength days a week. Pick more days, or another split." : nil)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(recommended ? "Recommended" : "")
    }

    private var reviewStep: some View {
        let preview = WorkoutPlanner.build(answers, context: profile)
        return VStack(alignment: .leading, spacing: 14) {
            Text("Your plan")
                .font(Typography.caption)
                .opacity(0.8)
            Text(preview.summary)
                .font(Typography.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(preview.sessions) { session in
                    HStack(spacing: 10) {
                        Text(Calendar.current.shortWeekdaySymbols[session.weekday - 1])
                            .font(Typography.caption)
                            .frame(width: 34, alignment: .leading)
                        Image(systemName: session.kind.symbol)
                            .font(Typography.caption)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.title)
                                .font(Typography.subtext)
                                .fixedSize(horizontal: false, vertical: true)
                            // A strength day says what it trains: "Chest · shoulders · triceps".
                            if session.kind == .strength {
                                Text(session.focus)
                                    .font(Typography.caption)
                                    .opacity(0.8)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.16)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text("Not medical advice. Check with your doctor before starting a new exercise plan, especially with a health condition.")
                .font(Typography.caption)
                .opacity(0.85)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func toggleChip(_ title: String, symbol: String?, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(Typography.subtext)
            .foregroundStyle(isOn ? (photoTheme?.deep ?? tint.base) : .white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isOn ? (photoTheme?.cream ?? Color.white) : Color.white.opacity(photoTheme == nil ? 0.18 : 0.1), in: Capsule())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func symbol(for step: Step) -> String {
        switch step {
        case .goal: "target"
        case .level: "chart.bar.fill"
        case .days: "calendar"
        case .minutes: "clock.fill"
        case .equipment: "dumbbell.fill"
        case .likes: "heart.fill"
        case .limits: "bandage.fill"
        case .split: "rectangle.split.3x1"
        case .review: "sparkles"
        }
    }

    // MARK: Health Profile

    /// What the plan takes from the user's records, so they can see why.
    private var profileCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                SourceStack(sources: HealthSource.allCases, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text("From your Health Profile")
                        .font(Typography.button)
                    Text("The plan works around these")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            ForEach(profile.notes) { note in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: note.symbol)
                        .font(Typography.caption)
                        .foregroundStyle(tint.base)
                        .frame(width: 30, height: 30)
                        .background(tint.base.opacity(0.12), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.source)
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        Text(note.text)
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 28, shadow: false)
    }

    // MARK: Actions

    private func start() {
        guard !started else { return }
        started = true
        profile = PlanContext.build(notes: notes, documents: documents)
        if let plan = plans.first {
            // Your own saved answers, not picks made for you.
            answers = plan.answers
            answered = Set(Step.allCases)
        }
        // A new plan: nothing picked from the profile. It shows what it read underneath instead.
    }

    private func advance() {
        guard canContinue, index + 1 < steps.count else { return }
        forward = true
        withAnimation(.snappy) { step = steps[index + 1] }
    }

    private func back() {
        if index > 0 {
            forward = false
            withAnimation(.snappy) { step = steps[index - 1] }
        } else {
            dismiss()
        }
    }

    private func delete(_ plan: WorkoutPlan) {
        context.delete(plan)
        try? context.save()
        onDone()
    }

    /// Builds the plan; an existing plan is rebuilt in place, keeping its history.
    /// Builds and saves the plan; the button then shows "Plan ready" and calls `onDone`.
    private func build() throws {
        let content = WorkoutPlanner.build(answers, context: profile)
        if let plan = plans.first {
            plan.answers = answers
            plan.content = content
        } else {
            context.insert(WorkoutPlan(answers: answers, content: content))
        }
        try context.save()
    }
}
