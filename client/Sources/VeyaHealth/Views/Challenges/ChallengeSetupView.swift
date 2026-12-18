import Inject
import SwiftData
import SwiftUI

/// "Quit Smoking Challenge" and friends: a guided form in the orange card, one
/// question at a time. Steps appear only when they apply: custom challenges are
/// named first, heavy smokers are offered a gentler start, heavy drinkers are told
/// to see a doctor first, caps and step goals are asked only where they mean
/// something, and the reminder time only if they want a reminder.
struct ChallengeSetupView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let kind: ChallengeKind
    var onStarted: (PersonalChallenge) -> Void = { _ in }

    private enum Step: Hashable { case name, length, baseline, approach, advice, target, reasons, reminder, time, review }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \SymptomNote.createdAt, order: .reverse) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]
    @Query(sort: \Medication.createdAt) private var medications: [Medication]
    /// "Your Own Challenge": ideas from the Health Profile (with reasons), then Care+'s.
    /// The challenge just saved, handed on once the button has shown "Started".
    @State private var begun: PersonalChallenge?
    @State private var ideas: [GoalSuggestion] = []
    @State private var careIdeas: [String] = []
    @State private var loadingIdeas = false
    @State private var draft: ChallengeDraft
    @State private var step: Step
    @State private var forward = true
    /// Steps answered so far, for the plan card.
    @State private var visited: Set<Step> = []
    /// Why the chosen idea was suggested, for the plan card.
    @State private var chosenReason: String?
    /// A preset's usual length: offered among the lengths, never picked for you.
    @State private var presetDays: Int?
    @FocusState private var nameFocused: Bool

    /// The form takes the challenge's own colours (Digital Detox purple, and so on).
    private var tint: DepthTint {
        let colors = ChallengeStyle.colors(kind.gradientIndex)
        return DepthTint(base: colors.first ?? Theme.Goal.form, light: colors.last ?? Theme.Goal.form)
    }

    init(kind: ChallengeKind, preset: String? = nil, onStarted: @escaping (PersonalChallenge) -> Void = { _ in }) {
        self.kind = kind
        self.onStarted = onStarted
        var draft = ChallengeDraft(kind: kind)
        // A "For women" challenge from the chooser: named, with its usual length.
        if kind == .custom, let preset {
            draft.customTitle = preset
            // Its usual length is offered, not picked: nothing is chosen for you.
            _presetDays = State(initialValue: PresetChallenge.named(preset)?.days)
            _chosenReason = State(initialValue: PresetChallenge.named(preset)?.reason)
        }
        _draft = State(initialValue: draft)
        _step = State(initialValue: kind == .custom ? .name : .length)
    }

    private var steps: [Step] {
        var steps: [Step] = []
        if kind == .custom { steps.append(.name) }
        steps.append(.length)
        if kind.baseline != nil { steps.append(.baseline) }
        if draft.asksApproach { steps.append(.approach) }
        if draft.needsDoctorAdvice { steps.append(.advice) }
        if kind.target != nil { steps.append(.target) }
        steps += [.reasons, .reminder]
        if draft.wantsReminder == true { steps.append(.time) }
        steps.append(.review)
        return steps
    }

    private var index: Int { steps.firstIndex(of: step) ?? 0 }

    /// What's missing on this step, for the toast when Continue is tapped too soon.
    private var missingNote: String {
        switch step {
        case .name: "Give your challenge a name."
        case .length: "Choose how many days."
        case .approach: "Choose how you'll go about it."
        case .advice: "Tick that you've read the advice."
        case .reasons: "Pick at least one reason."
        case .reminder: "Choose whether you want a reminder."
        default: "Pick an answer to go on."
        }
    }

    private var canContinue: Bool {
        switch step {
        case .name: !draft.customTitle.trimmingCharacters(in: .whitespaces).isEmpty
        case .length: draft.goalDays != nil
        case .baseline, .target, .time, .review: true
        case .approach: draft.approach != nil
        case .advice: draft.acknowledgedAdvice
        case .reasons: !draft.reasons.isEmpty
        case .reminder: draft.wantsReminder != nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ChallengeHeader(onBack: back)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(kind == .custom ? "Your Own Custom Challenge" : "\(draft.title) Challenge")
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .accessibilityAddTraits(.isHeader)
                    card
                        .padding(.top, 24)
                    planCard
                        .padding(.top, 16)
                }
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            // The page ends above the button and fades out there: the plan grows a row a step, and its last rows
            // used to show through behind "Continue".
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 24)
                }
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))

            // Below the page, not over it (it was a bottom inset the page scrolled under).
            AsyncButton(
                label: step == .review ? "Start challenge" : "Continue",
                symbol: step == .review ? "flag.checkered" : "arrow.right",
                tone: step == .review ? ChallengeStyle.accent(kind.gradientIndex) : (photoTheme?.cream ?? Theme.ink),
                savingLine: "Starting your challenge…",
                savedLabel: "Started",
                savedLine: "Your challenge is on",
                instant: step != .review,
                showsLine: step == .review,
                action: { if step == .review { try start() } else { advance() } },
                onSaved: { if let begun { onStarted(begun) } }
            )
            .opacity(canContinue ? 1 : 0.25)
            .frame(maxWidth: .infinity)
            .missingInput(canContinue ? nil : missingNote)
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 8)
            .padding(.bottom, 8)
            .animation(.snappy, value: canContinue)
            .animation(.snappy, value: step)
        }
        .skyBackground(.challenges, entrance: .zoom)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .enableInjection()
    }

    // MARK: Card

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Progress: a segment per step, then the step's icon and count.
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
                case .name: nameStep
                case .length: lengthStep
                case .baseline: baselineStep
                case .approach: approachStep
                case .advice: adviceStep
                case .target: targetStep
                case .reasons: reasonsStep
                case .reminder: reminderStep
                case .time: timeStep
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
        .sensoryFeedback(.selection, trigger: step)
    }

    // MARK: Plan

    /// "Your plan": the challenge's art and title, then a row per answer that fills
    /// in as you go (faint until answered), and the chosen length as a dot per day.
    private var planCard: some View {
        let accent = tint.base
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                LottieArt(kind.art, animates: false)
                    .frame(width: 56, height: 56)
                    .background(accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your plan")
                        .font(Typography.eyebrow)
                        .eyebrowStyle()
                        .foregroundStyle(accent)
                    Text(draft.title)
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 8)

            planRow("calendar", "Length", value: draft.goalDays.map { days in
                let end = Day.calendar.date(byAdding: .day, value: days - 1, to: .now) ?? .now
                return "\(days) days, until \(end.formatted(.dateTime.day().month(.abbreviated)))"
            }, accent: accent)
            if let goalDays = draft.goalDays {
                DayDots(count: goalDays, color: accent)
                    .padding(.leading, 42)
                    .padding(.bottom, 8)
            }
            if let baseline = kind.baseline {
                planRow("chart.bar.fill", "Starting point", value: answered(.baseline) ? baseline.format(draft.baseline) : nil, accent: accent)
            }
            if draft.asksApproach {
                planRow("point.topleft.down.to.point.bottomright.curvepath.fill", "Approach", value: draft.approach?.title, accent: accent)
            }
            if let target = kind.target {
                planRow("target", "Daily limit", value: answered(.target) ? target.format(draft.target) : nil, accent: accent)
            }
            if kind == .custom, let chosenReason, !draft.customTitle.isEmpty {
                planRow("sparkles", "Suggested because", value: chosenReason, accent: accent)
            }
            planRow("heart.fill", "Why", value: draft.reasons.isEmpty ? nil : draft.reasons.sorted().joined(separator: ", "), accent: accent)
            planRow("bell.fill", "Reminder", value: draft.wantsReminder.map { $0 ? "Every day at \(MedicationText.time(draft.reminderMinute))" : "Off" }, accent: accent)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 28, shadow: false)
        .animation(.snappy, value: draft.goalDays)
    }

    /// Whether a step's answer counts yet: it's been passed, or it's on screen.
    private func answered(_ step: Step) -> Bool {
        visited.contains(step) || self.step == step
    }

    private func planRow(_ symbol: String, _ label: String, value: String?, accent: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(Typography.caption)
                .foregroundStyle(value == nil ? (photoTheme?.soft ?? Theme.subtle) : accent)
                .frame(width: 30, height: 30)
                .background((value == nil ? (photoTheme?.cream ?? Theme.ink) : accent).opacity(0.08), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                Text(value ?? "Not set yet")
                    .font(Typography.subtext)
                    .foregroundStyle(value == nil ? (photoTheme?.soft ?? Theme.subtle).opacity(0.7) : (photoTheme?.cream ?? Theme.ink))
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func symbol(for step: Step) -> String {
        switch step {
        case .name: "character.cursor.ibeam"
        case .length: "calendar"
        case .baseline: "chart.bar.fill"
        case .approach: "point.topleft.down.to.point.bottomright.curvepath.fill"
        case .advice: "stethoscope"
        case .target: "target"
        case .reasons: "heart.fill"
        case .reminder: "bell.fill"
        case .time: "clock.fill"
        case .review: "flag.checkered"
        }
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            question("What's your challenge?")
            TextField("", text: $draft.customTitle, prompt: Text("e.g. No Sugar").foregroundStyle(.white.opacity(0.55)))
                .font(Typography.cardTitle)
                .textInputAutocapitalization(.words)
                .submitLabel(.next)
                .focused($nameFocused)
                .tint(.white)
                .onSubmit { if canContinue { advance() } }
                .onChange(of: draft.customTitle) {
                    // A name typed by hand isn't one of the ideas any more.
                    let name = draft.customTitle
                    if !ideas.contains(where: { $0.text == name }) && !careIdeas.contains(name) { chosenReason = nil }
                }
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.6)).frame(height: 1) }

            ideasList
        }
        .onAppear { nameFocused = true }
        .task { await loadIdeas() }
    }

    /// Ideas for "Your Own Challenge": first from the Health Profile, each with
    /// why; then Care+'s, written with the profile in mind. Filtered as you type;
    /// tapping one names the challenge and moves on.
    @ViewBuilder
    private var ideasList: some View {
        let typed = draft.customTitle.trimmingCharacters(in: .whitespaces).lowercased()
        let fromProfile = ideas.filter { typed.isEmpty || $0.text.lowercased().contains(typed) }
        let fromCare = careIdeas.filter { typed.isEmpty || $0.lowercased().contains(typed) }
        if !fromProfile.isEmpty || !fromCare.isEmpty || loadingIdeas {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                    Text("Ideas from your Health Profile")
                    if loadingIdeas {
                        ProgressView().controlSize(.mini).tint(.white)
                    }
                }
                .font(Typography.caption)
                .opacity(0.9)
                .padding(.top, 4)
                ForEach(fromProfile) { idea in
                    ideaRow(idea.text, reason: idea.reason, symbol: idea.symbol)
                }
                ForEach(fromCare, id: \.self) { title in
                    ideaRow(title, reason: "Care+ idea, with your whole profile in mind", symbol: "sparkles")
                }
            }
        }
    }

    private func ideaRow(_ title: String, reason: String, symbol: String) -> some View {
        Button {
            draft.customTitle = title
            chosenReason = reason
            advance()
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Typography.subtext)
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: symbol)
                    Text(reason)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(Typography.caption)
                .opacity(0.85)
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.18)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
    }

    private func loadIdeas() async {
        guard kind == .custom, ideas.isEmpty, !loadingIdeas else { return }
        let profile = GoalContext(notes: notes, documents: documents, medications: medications)
        ideas = profile.challengeIdeas()
        loadingIdeas = true
        let hints = ideas.map(\.text).joined(separator: ", ")
        let written = await GoalAdvisor.challengeIdeas(context: profile.text, hints: hints) ?? []
        let known = Set(ideas.map { $0.text.lowercased() })
        withAnimation(.snappy) {
            careIdeas = written.filter { !known.contains($0.lowercased()) }
            loadingIdeas = false
        }
    }

    private var lengthStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("How long do you want to go?")
            FlowChips(Array(Set([7, 14, 21, 31, 60, 90] + [draft.goalDays, presetDays].compactMap { $0 })).sorted(), selected: draft.goalDays) { days in
                draft.goalDays = days
                advance()
            } label: { "\($0) days" }
            Text("Every day counts, so start with a length you can see yourself finishing.")
                .font(Typography.caption)
                .opacity(0.85)
                .padding(.top, 6)
        }
    }

    @ViewBuilder private var baselineStep: some View {
        if let metric = kind.baseline {
            VStack(alignment: .leading, spacing: 14) {
                question(kind.baselineQuestion)
                ValueStepper(label: nil, value: $draft.baseline, metric: metric)
                // Heavy drinkers see the withdrawal warning as soon as the number is high.
                if draft.needsDoctorAdvice {
                    Label("At this amount, talk to a doctor before you stop. The next step says why.", systemImage: "exclamationmark.triangle.fill")
                        .font(Typography.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.opacity)
                }
            }
            .animation(.snappy, value: draft.needsDoctorAdvice)
        }
    }

    private var approachStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("How do you want to stop?")
            ForEach(QuitApproach.allCases) { approach in
                GuidedOption(title: approach.title, selected: draft.approach == approach) {
                    draft.approach = approach
                    advance()
                }
            }
            Text("Easing off counts a day as kept when you stay at half or less.")
                .font(Typography.caption)
                .opacity(0.85)
                .padding(.top, 4)
        }
    }

    private var adviceStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            question("Talk to a doctor first")
            Text(AlcoholSafety.advice)
                .font(Typography.subtext)
                .fixedSize(horizontal: false, vertical: true)
            GuidedOption(title: "I understand", selected: draft.acknowledgedAdvice) {
                draft.acknowledgedAdvice = true
                advance()
            }
        }
    }

    @ViewBuilder private var targetStep: some View {
        if let metric = kind.target {
            VStack(alignment: .leading, spacing: 14) {
                question(kind.targetQuestion)
                ValueStepper(label: nil, value: $draft.target, metric: metric)
                if kind == .dailyMove, draft.target > draft.baseline * 2 {
                    Text("That's more than double your usual. Ramping up slowly is easier to keep.")
                        .font(Typography.caption)
                        .opacity(0.85)
                }
            }
        }
    }

    private var reasonsStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("Why does it matter to you?")
            FlowLayout(spacing: 8) {
                ForEach(ChallengeKind.reasons, id: \.self) { reason in
                    let isOn = draft.reasons.contains(reason)
                    Button {
                        if isOn { draft.reasons.remove(reason) } else { draft.reasons.insert(reason) }
                    } label: {
                        Text(reason)
                            .font(Typography.subtext)
                            .foregroundStyle(isOn ? (photoTheme?.deep ?? tint.base) : .white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(isOn ? (photoTheme?.cream ?? Color.white) : Color.white.opacity(photoTheme == nil ? 0.18 : 0.1), in: Capsule())
                    }
                    .buttonStyle(CardButtonStyle())
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            Text("Pick as many as you like.")
                .font(Typography.caption)
                .opacity(0.85)
        }
    }

    private var reminderStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("Remind you to log each day?")
            GuidedOption(title: "Yes, remind me", selected: draft.wantsReminder == true) {
                draft.wantsReminder = true
                advance()
            }
            GuidedOption(title: "No reminders", selected: draft.wantsReminder == false) {
                draft.wantsReminder = false
                advance()
            }
        }
    }

    private var timeStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            question("What time?")
            ValueStepper(
                label: nil,
                value: Binding(get: { Double(draft.reminderMinute) }, set: { draft.reminderMinute = Int($0) }),
                metric: GoalMetric(id: "reminder", name: "Reminder time", phrase: "", unit: "", input: .time(start: draft.reminderMinute))
            )
            Text("Evening works best: you can say how the whole day went.")
                .font(Typography.caption)
                .opacity(0.85)
        }
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your challenge")
                .font(Typography.caption)
                .opacity(0.8)
            Text(draft.summary)
                .font(Typography.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
            if !draft.reasons.isEmpty {
                Text("For: \(draft.reasons.sorted().joined(separator: ", "))")
                    .font(Typography.subtext)
            }
            if draft.wantsReminder == true {
                Label("Daily reminder", systemImage: "bell")
                    .font(Typography.subtext)
            }
            Text("Keep every day to pass. Streaks unlock power-ups that can help.")
                .font(Typography.caption)
                .opacity(0.8)
        }
    }

    private func question(_ text: String) -> some View {
        Text(text)
            .font(Typography.cardTitle)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Actions

    private func advance() {
        let steps = steps
        guard canContinue, let current = steps.firstIndex(of: step), current + 1 < steps.count else { return }
        nameFocused = false
        forward = true
        visited.insert(step)
        withAnimation(.snappy) { step = steps[current + 1] }
    }

    private func back() {
        let steps = steps
        if let current = steps.firstIndex(of: step), current > 0 {
            forward = false
            withAnimation(.snappy) { step = steps[current - 1] }
        } else {
            dismiss()
        }
    }

    /// Saves the challenge; the button then shows "Started" and hands it on.
    private func start() throws {
        // Answers from steps that no longer apply don't carry over.
        if !draft.asksApproach { draft.approach = nil }
        let challenge = PersonalChallenge(draft: draft)
        context.insert(challenge)
        try context.save()
        begun = challenge
        if challenge.reminderMinute >= 0 {
            Task {
                _ = await MedicationReminders.requestPermission()
                ChallengeReminders.schedule(challenge)
            }
        }
    }
}

#Preview {
    ChallengeSetupView(kind: .quitSmoking)
        .modelContainer(for: [PersonalChallenge.self, ChallengeLog.self], inMemory: true)
}

/// A dot per day of the challenge, 15 to a row.
private struct DayDots: View {
    let count: Int
    let color: Color

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(9), spacing: 6), count: 15), alignment: .leading, spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Circle()
                    .fill(color.opacity(index == 0 ? 1 : 0.35))
                    .frame(width: 9, height: 9)
            }
        }
        .accessibilityHidden(true)
    }
}
