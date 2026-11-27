import Inject
import SwiftUI

/// "Choose Your Challenge": the challenges as the deck (`CardDeck`, as on the Symptom
/// Registry): a pile you flick through, a hand you fan out, and the front card lifting
/// to show how it works. The pill under the deck, in the front challenge's colour,
/// starts setting it up.
struct ChallengeChooserView: View {
    var onContinue: (ChallengeKind) -> Void = { _ in }
    /// A "For women" challenge, by name (Women-friendly).
    var onPreset: (String) -> Void = { _ in }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // No scrolling: the deck takes the room under the title, its bar at the bottom.
        VStack(alignment: .leading, spacing: 0) {
            ChallengeHeader(onBack: { dismiss() })

            Text("Choose Your Challenge")
                .font(Typography.heading)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, ScreenLayout.margin)

            forWomen

            CardDeck(
                items: ChallengeKind.allCases,
                key: { $0.rawValue },
                // The cards keep the carousel's 400pt: 210pt art, then the title and line.
                cardHeight: { _ in 400 },
                glow: { ChallengeStyle.accent($0.gradientIndex) },
                words: CardDeckWords(title: "Challenges", one: "challenge", many: "challenges"),
                action: CardDeckAction(
                    title: { "Set up \($0.title)" },
                    short: "Set it up",
                    ink: .white,
                    label: "Set up this challenge",
                    perform: onContinue
                ),
                describe: { "\($0.title). \($0.tagline)" },
                card: { kind, front in
                    // A Tonic tile (as Mind's tools): the challenge's colours as living colour, its art
                    // as the drawing that moves. Only the front card plays, so the deck stays smooth.
                    ToolTile(
                        title: kind.title,
                        line: kind.tagline,
                        number: "",
                        unit: "",
                        words: ["7 to 90 days"],
                        drawing: .art(kind.art),
                        ground: .from(ChallengeStyle.colors(kind.gradientIndex)),
                        value: 0,
                        front: front
                    )
                },
                info: { kind in
                    let tint = ChallengeStyle.accent(kind.gradientIndex)
                    // One line, never cut: the daily question, or the length when it's too long.
                    ViewThatFits(in: .horizontal) {
                        infoLine("hand.tap.fill", "Each day: \"\(kind.logQuestion)\"", tint: tint)
                        infoLine("calendar", "7 to 90 days, you choose", tint: tint)
                    }
                },
                panel: { kind in howItWorks(kind) }
            )
            .frame(maxHeight: .infinity)
            .padding(.top, 8)
        }
        .foregroundStyle(Theme.ink)
        .skyBackground(.challenges)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
        .enableInjection()
    }
}

extension ChallengeChooserView {
    /// What the front challenge asks of you, under it when it's lifted: the daily
    /// question, the length, and what it unlocks.
    fileprivate func howItWorks(_ kind: ChallengeKind) -> some View {
        let tint = ChallengeStyle.accent(kind.gradientIndex)
        return VStack(alignment: .leading, spacing: 12) {
            row("hand.tap.fill", "Each day: \"\(kind.logQuestion)\"", tint: tint)
            row("calendar", "7 to 90 days, you choose", tint: tint)
            row("trophy.fill", "Streaks unlock badges and power-ups", tint: tint)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 22, shadow: false)
    }

    /// Women-friendly and Men-friendly: ready-made challenges, each starting
    /// Your Own Challenge already named.
    @ViewBuilder
    fileprivate var forWomen: some View {
        presetRow("For women", PresetChallenge.women, tint: CyclePhase.menstrual.color)
        presetRow("For men", PresetChallenge.men, tint: MenStyle.accent)
    }

    @ViewBuilder
    private func presetRow(_ title: String, _ presets: [PresetChallenge], tint: Color) -> some View {
        if !presets.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(title, color: Sky.challenges.eyebrow)
                    .padding(.horizontal, ScreenLayout.margin)
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(presets) { preset in
                            Button { onPreset(preset.title) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: preset.symbol)
                                        .foregroundStyle(tint)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(preset.title)
                                            .font(Typography.subtext)
                                            .fontWeight(.semibold)
                                        Text("\(preset.days) days")
                                            .font(Typography.caption)
                                            .foregroundStyle(Theme.subtle)
                                    }
                                    .fixedSize()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .glassCard(radius: 18, shadow: false)
                            }
                            .buttonStyle(CardButtonStyle())
                            .accessibilityHint(preset.reason)
                        }
                    }
                }
                .contentMargins(.horizontal, ScreenLayout.margin, for: .scrollContent)
                .scrollIndicators(.hidden)
            }
            .padding(.top, 18)
        }
    }

    /// The line under the deck about the front challenge.
    fileprivate func infoLine(_ symbol: String, _ text: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(Typography.caption)
                .foregroundStyle(tint)
            Text(text)
                .font(Typography.caption)
                .foregroundStyle(Theme.subtle)
                .fixedSize()
        }
    }

    private func row(_ symbol: String, _ text: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(Typography.caption)
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.14), in: Circle())
            Text(text)
                .font(Typography.subtext)
                .fontWeight(.medium)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ChallengeChooserView()
}
