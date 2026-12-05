import SwiftUI

/// The card (in the goal area's colour, `formTint`) for building a custom goal or check: one question at a time,
/// each step shaped by the answers before it (time measures get time windows,
/// reminders skip the value step), ending with the sentence to add.
struct CustomGoalForm: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let area: TrackArea
    let kind: GoalKind
    let onAdd: (String) -> Void

    private enum Step: Hashable { case metric, rule, values, cadence, review }

    @State private var draft: GoalDraft
    @State private var step: Step
    @State private var forward = true
    /// The card's colour: the goal area's, set by the setup flow.
    @Environment(\.formTint) private var tint

    init(area: TrackArea, kind: GoalKind, onAdd: @escaping (String) -> Void) {
        self.area = area
        self.kind = kind
        self.onAdd = onAdd
        var draft = GoalDraft(kind: kind, area: area)
        if area.metrics.count == 1 { Self.choose(area.metrics[0], in: &draft) }
        _draft = State(initialValue: draft)
        _step = State(initialValue: area.metrics.count == 1 ? .rule : .metric)
    }

    /// The steps this goal needs, given the answers so far.
    private var steps: [Step] {
        var steps: [Step] = []
        if area.metrics.count > 1 { steps.append(.metric) }
        steps.append(.rule)
        if draft.rule?.needsValue ?? true { steps.append(.values) }
        steps += [.cadence, .review]
        return steps
    }

    private var index: Int { steps.firstIndex(of: step) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if index > 0 {
                    Button(action: back) {
                        Label("Back", systemImage: "chevron.left")
                            .font(Typography.caption)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
                Text("Step \(index + 1) of \(steps.count)")
                    .font(Typography.caption)
                    .opacity(0.8)
            }
            .frame(height: 24)

            Group {
                switch step {
                case .metric: metricStep
                case .rule: ruleStep
                case .values: valuesStep
                case .cadence: cadenceStep
                case .review: reviewStep
                }
            }
            .id(step)
            .transition(.asymmetric(
                insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
            ))
            .padding(.top, 18)

            Spacer(minLength: 16)

            if step != .review, draft.rule != nil {
                Text(draft.sentence)
                    .font(Typography.caption)
                    .opacity(0.85)
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        .adaptiveDepthCard(tint, radius: 36)
        .sensoryFeedback(.selection, trigger: step)
    }

    // MARK: Steps

    private var metricStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("What do you want to measure?")
            ForEach(area.metrics) { metric in
                option(metric.name, selected: draft.metric == metric) {
                    Self.choose(metric, in: &draft)
                    advance()
                }
            }
        }
    }

    private var ruleStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question(kind == .goal ? "What should it be?" : "When should Care+ step in?")
            if let metric = draft.metric {
                ForEach(GoalRule.options(for: kind, metric: metric), id: \.self) { rule in
                    option(rule.title(for: metric), selected: draft.rule == rule) {
                        draft.rule = rule
                        draft.cadence = nil
                        advance()
                    }
                }
            }
        }
    }

    private var valuesStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let metric = draft.metric {
                question(draft.rule == .between ? (metric.isTime ? "Set the window" : "Set the range") : "Set the value")
                if draft.rule == .between {
                    ValueStepper(label: "From", value: $draft.low, metric: metric)
                    ValueStepper(label: "To", value: $draft.high, metric: metric)
                } else {
                    ValueStepper(label: nil, value: $draft.low, metric: metric)
                }
                continueButton
            }
        }
        .onChange(of: draft.low) { _, low in if draft.high < low { draft.high = low } }
        .onChange(of: draft.high) { _, high in if draft.low > high { draft.low = high } }
    }

    private var cadenceStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question(kind == .goal ? "How often?" : "How soon?")
            if let rule = draft.rule, let metric = draft.metric {
                ForEach(GoalCadence.options(for: kind, rule: rule, metric: metric), id: \.self) { cadence in
                    option(cadence.title(dayWord: area.dayWord), selected: draft.cadence == cadence) {
                        draft.cadence = cadence
                        advance()
                    }
                }
            }
        }
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Your \(kind.singular.lowercased())")
                .font(Typography.caption)
                .opacity(0.8)
            Text(draft.sentence)
                .font(Typography.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
            AsyncButton(label: "Add \(kind.singular)", symbol: "plus", tone: .white, ink: tint.base, instant: true, showsLine: false, compact: true) {
                onAdd(draft.sentence)
            }
        }
    }

    // MARK: Pieces

    private func question(_ text: String) -> some View {
        Text(text)
            .font(Typography.cardTitle)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func option(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Typography.subtext)
                .foregroundStyle(selected ? (photoTheme?.deep ?? tint.base) : .white)
                .padding(.horizontal, 18)
                .padding(.vertical, 13)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(selected ? (photoTheme?.cream ?? Color.white) : Color.white.opacity(photoTheme == nil ? 0.18 : 0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var continueButton: some View {
        AsyncButton(label: "Continue", symbol: "arrow.right", tone: .white, ink: tint.base, instant: true, showsLine: false, compact: true) {
            advance()
        }
        .padding(.top, 6)
    }

    // MARK: Navigation

    private func advance() {
        let steps = steps
        guard let current = steps.firstIndex(of: step), current + 1 < steps.count else { return }
        forward = true
        withAnimation(.snappy) { step = steps[current + 1] }
    }

    private func back() {
        let steps = steps
        guard let current = steps.firstIndex(of: step), current > 0 else { return }
        forward = false
        withAnimation(.snappy) { step = steps[current - 1] }
    }

    private static func choose(_ metric: GoalMetric, in draft: inout GoalDraft) {
        draft.metric = metric
        draft.rule = nil
        draft.cadence = nil
        draft.low = metric.start
        draft.high = min(metric.start + metric.step * 4, metric.range.upperBound)
    }
}

/// − value + on a tinted row; adjustable with VoiceOver swipes. Shared by the guided forms.
struct ValueStepper: View {
    let label: String?
    @Binding var value: Double
    let metric: GoalMetric

    var body: some View {
        HStack {
            button("minus", enabled: value > metric.range.lowerBound) { move(-1) }
            Spacer()
            VStack(spacing: 2) {
                if let label {
                    Text(label)
                        .font(Typography.caption)
                        .opacity(0.8)
                }
                Text(metric.format(value))
                    .font(Typography.heading)
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            Spacer()
            button("plus", enabled: value < metric.range.upperBound) { move(1) }
        }
        .padding(10)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label ?? metric.name)
        .accessibilityValue(metric.format(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(1)
            case .decrement: move(-1)
            @unknown default: break
            }
        }
    }

    private func button(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.button)
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.22), in: Circle())
        }
        .buttonStyle(CardButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
    }

    private func move(_ direction: Double) {
        let next = ((value + direction * metric.step) / metric.step).rounded() * metric.step
        withAnimation(.snappy) {
            value = min(max(next, metric.range.lowerBound), metric.range.upperBound)
        }
    }
}
