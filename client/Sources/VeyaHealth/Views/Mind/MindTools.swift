import SwiftData
import SwiftUI

// The Mindfulness sheets: a check-in (one question at a time), breathing,
// 5-4-3-2-1 grounding and a thought check. See DESIGN.md › Mind.

/// A check-in, one question per page with its answers as big buttons, then the
/// score, its band and what to do. A yes to the self-harm question shows the
/// help lines straight away, before anything else.
struct MindCheckSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let check: MindCheck

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @State private var answers: [Int?]
    @State private var page = 0
    @State private var saved = false

    init(check: MindCheck) {
        self.check = check
        _answers = State(initialValue: Array(repeating: nil, count: check.questions.count))
    }

    private var done: Bool { !answers.contains(where: { $0 == nil }) }
    private var score: Int { answers.compactMap { $0 }.reduce(0, +) }
    private var safety: Bool { check.safetyIndex.map { (answers[$0] ?? 0) > 0 } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(check.title)
                        .font(Typography.cardTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(saved ? "Your result" : "Question \(page + 1) of \(check.questions.count)")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                Spacer(minLength: 8)
                Button(saved ? "Done" : "Cancel") { dismiss() }
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 24)

            ProgressView(value: saved ? 1 : Double(page) / Double(check.questions.count))
                .tint(MindStyle.accent)
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.top, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if saved {
                        result
                    } else {
                        let question = check.questions[page]
                        Text(check.intro)
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                        // Room for three lines whatever the question, so the answers under it stay where they were
                        // from one question to the next (they jumped with the question's length, 18 Dec).
                        Text(question.text)
                            .font(Typography.cardTitle)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: 84, alignment: .topLeading)
                            .id(page)
                            .transition(.opacity)
                        ForEach(Array(question.answers.enumerated()), id: \.offset) { _, answer in
                            let isOn = answers[page] == answer.1
                            Button { pick(answer.1) } label: {
                                Text(answer.0)
                                    .font(Typography.subtext)
                                    .foregroundStyle(answerInk(isOn))
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(16)
                                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                                    .background(answerFill(isOn), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(CardButtonStyle())
                        }
                        if page == check.safetyIndex, safety {
                            MindHelpLines(title: "Thank you for telling us. Please talk to someone today.")
                            AsyncButton(label: page < check.questions.count - 1 ? "Continue" : "See my result", symbol: "arrow.right", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                                advance()
                            }
                            .frame(maxWidth: .infinity)
                        }
                        if page > 0 {
                            Button("Back") { withAnimation(.snappy) { page -= 1 } }
                                .font(Typography.subtext)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .padding(.top, 4)
                        }
                    }
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.vertical, 20)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.symptoms, entrance: .zoom)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .sensoryFeedback(.selection, trigger: page)
    }

    private func answerInk(_ on: Bool) -> Color {
        on ? (photoTheme?.deep ?? Color.white) : (photoTheme?.cream ?? Theme.ink)
    }

    /// Frosted white on a light photograph, a faint cream wash on a dark one.
    private func answerFill(_ on: Bool) -> Color {
        if on { return photoTheme?.cream ?? MindStyle.accent }
        guard let photoTheme else { return Color.white.opacity(0.75) }
        return photoTheme.light ? Color.white.opacity(0.62) : photoTheme.cream.opacity(0.1)
    }

    private func pick(_ value: Int) {
        answers[page] = value
        // The self-harm question waits, so the help shows before moving on.
        if page == check.safetyIndex, value > 0 { return }
        advance()
    }

    private func advance() {
        if page < check.questions.count - 1 {
            withAnimation(.snappy) { page += 1 }
        } else if done {
            context.insert(MindLog(kind: check.kind, values: answers.map { Double($0 ?? 0) }))
            try? context.save()
            MindCache.refresh(in: context)
            withAnimation(.snappy) { saved = true }
        }
    }

    @ViewBuilder
    private var result: some View {
        let band = check.band(score)
        // A yes to the self-harm question outranks the score: the help lines lead, and a low score's green
        // "keep doing what helps" isn't said beside them (18 Dec).
        let tone = safety ? Theme.Metric.orange : band.color
        if safety {
            MindHelpLines(title: "You mentioned thoughts of harming yourself. Please reach out today.")
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(score)")
                    .font(Typography.numeral(64))
                    .foregroundStyle(tone)
                Text("of \(check.maxScore)")
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            Text(band.title)
                .font(Typography.cardTitle)
                .foregroundStyle(tone)
            Text(safety ? "Whatever the score, those thoughts are worth talking through today, with a doctor or someone you trust." : band.advice)
                .font(Typography.subtext)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 24, shadow: false)
        Text(check.source)
            .font(Typography.caption)
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The help lines as buttons, for check-ins.
struct MindHelpLines: View {
    @Environment(\.photoTheme) private var photoTheme
    let title: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Typography.subtext)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(MindHelp.lines, id: \.self) { line in
                Button {
                    if let url = MindHelp.url(line.number) { openURL(url) }
                } label: {
                    Label("\(line.name) · \(line.number)", systemImage: "phone.fill")
                        .font(Typography.subtext)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(line.name == "Emergency" ? Theme.Metric.red : MindStyle.accent, in: Capsule())
                }
                .buttonStyle(CardButtonStyle())
            }
            if !MindHelp.hasLocalLine {
                Link(destination: MindHelp.directory) {
                    Label("Find a free helpline in your country", systemImage: "globe")
                        .font(Typography.subtext)
                        .foregroundStyle(photoTheme.map { $0.light ? MindStyle.deep : MindStyle.light } ?? MindStyle.accent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
        .padding(16)
        .background(Theme.Metric.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// Breathe (`BreathingSheet`) is in MindSessions.swift, in Construct Design's breathe frame.
