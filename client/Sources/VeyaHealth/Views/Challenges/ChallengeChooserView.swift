import Inject
import SwiftUI

/// "Choose Your Challenge": the challenges as the deck (`CardDeck`, as on the Symptom
/// Registry): a pile you flick through, a hand you fan out, and the front card lifting
/// to show how it works. The pill under the deck, in the front challenge's colour,
/// starts setting it up.
struct ChallengeChooserView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    /// Where it was opened from: My Health shows the challenge kinds as the deck and the health presets for
    /// women and men; My Fitness the fitness challenges for everyone as the deck and the fitness ones for
    /// women and men. See DESIGN.md › My Fitness › Challenges.
    enum Context: Hashable { case health, fitness }

    var context: Context = .health
    var onContinue: (ChallengeKind) -> Void = { _ in }
    /// The side My Health is on (its bottom bar): whichever way Challenges was reached, My Fitness's side
    /// gets the fitness presets.
    @AppStorage("myHealth.mode") private var healthMode = "health"
    @AppStorage(HealthDetails.key) private var detailsJSON = ""

    private var showsFitness: Bool {
        UserProfile.current.fitnessEnabled && (context == .fitness || healthMode == "fitness")
    }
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

            // My Health: the challenge kinds. My Fitness: the fitness challenges for everyone.
            Group {
                if showsFitness { fitnessDeck } else { healthDeck }
            }
            .frame(maxHeight: .infinity)
            .padding(.top, 8)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .skyBackground(.challenges)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme == nil ? .light : .dark)
        .enableInjection()
    }

    /// My Health's deck: the challenge kinds, each set up from scratch.
    private var healthDeck: some View {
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
    }

    /// My Fitness's deck: the five fitness challenges for everyone (`PresetChallenge.fitness`), each
    /// starting Your Own Challenge already named and sized, as the For women and For men rows above do.
    private var fitnessDeck: some View {
        CardDeck(
            items: PresetChallenge.fitness,
            key: { $0.title },
            cardHeight: { _ in 400 },
            glow: { ChallengeStyle.accent($0.deckIndex) },
            words: CardDeckWords(title: "Challenges", one: "challenge", many: "challenges"),
            action: CardDeckAction(
                title: { "Set up \($0.title)" },
                short: "Set it up",
                ink: .white,
                label: "Set up this challenge",
                perform: { onPreset($0.title) }
            ),
            describe: { "\($0.title). \($0.reason)" },
            card: { preset, front in
                ToolTile(
                    title: preset.title,
                    line: preset.line,
                    number: "",
                    unit: "",
                    words: preset.checksItself ? ["\(preset.days) days", "Ticks itself"] : ["\(preset.days) days"],
                    drawing: .art(preset.art),
                    ground: .from(ChallengeStyle.colors(preset.deckIndex)),
                    value: 0,
                    front: front
                )
            },
            info: { preset in
                let tint = ChallengeStyle.accent(preset.deckIndex)
                ViewThatFits(in: .horizontal) {
                    if preset.checksItself {
                        infoLine("checkmark.seal.fill", "Ticks itself from your food log", tint: tint)
                    } else {
                        infoLine("hand.tap.fill", "Each day: \"\(ChallengeKind.custom.logQuestion)\"", tint: tint)
                    }
                    infoLine("calendar", "\(preset.days) days, or choose your own", tint: tint)
                }
            },
            panel: { preset in presetHow(preset) }
        )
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
        .adaptiveGlass(radius: 22, shadow: false)
    }

    /// What a fitness challenge asks of you, under it when it's lifted.
    fileprivate func presetHow(_ preset: PresetChallenge) -> some View {
        let tint = ChallengeStyle.accent(preset.deckIndex)
        return VStack(alignment: .leading, spacing: 12) {
            row(preset.symbol, preset.reason, tint: tint)
            row("calendar", "\(preset.days) days, or choose your own", tint: tint)
            row("trophy.fill", "Streaks unlock badges and power-ups", tint: tint)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 22, shadow: false)
    }

    /// Women-friendly and Men-friendly: ready-made challenges, each starting
    /// Your Own Challenge already named.
    @ViewBuilder
    fileprivate var forWomen: some View {
        if showsFitness {
            presetRow("For women", PresetChallenge.fitnessWomen, tint: CyclePhase.menstrual.color)
            presetRow("For men", PresetChallenge.fitnessMen, tint: MenStyle.accent)
        } else {
            presetRow("For women", PresetChallenge.women, tint: CyclePhase.menstrual.color)
            presetRow("For men", PresetChallenge.men, tint: MenStyle.accent)
        }
    }

    @ViewBuilder
    private func presetRow(_ title: String, _ presets: [PresetChallenge], tint: Color) -> some View {
        if !presets.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(title, color: photoTheme?.tone ?? Sky.challenges.eyebrow)
                    .padding(.horizontal, ScreenLayout.margin)
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(presets) { preset in
                            Button { onPreset(preset.title) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: preset.symbol)
                                        .foregroundStyle(photoTheme?.cream ?? tint)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(preset.title)
                                            .font(Typography.subtext)
                                        Text(preset.checksItself ? "\(preset.days) days · ticks itself" : "\(preset.days) days")
                                            .font(Typography.caption)
                                            .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                                    }
                                    .fixedSize()
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .adaptiveGlass(radius: 18, shadow: false)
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
                .foregroundStyle(photoTheme?.cream ?? tint)
            Text(text)
                .font(Typography.caption)
                .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                .fixedSize()
        }
    }

    private func row(_ symbol: String, _ text: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(Typography.caption)
                .foregroundStyle(photoTheme?.cream ?? tint)
                .frame(width: 30, height: 30)
                .background((photoTheme?.cream ?? tint).opacity(0.14), in: Circle())
            Text(text)
                .font(Typography.subtext)
                .foregroundStyle(photoTheme?.cream ?? Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    ChallengeChooserView()
}

/// A fitness challenge as a deck card: its art, its colour and its short line.
private extension PresetChallenge {
    var deckIndex: Int { PresetChallenge.fitness.firstIndex(of: self) ?? 0 }

    var art: String {
        // Made for these cards: client/scripts/fitness-art (see DESIGN.md › Illustrations).
        switch title {
        case PresetChallenge.logEveryMeal: "LogEveryMeal"
        case PresetChallenge.noAddedSugar: "NoAddedSugar"
        case PresetChallenge.noFriedFood: "NoFriedFood"
        case PresetChallenge.kitchenClosed: "KitchenClosed"
        default: "PushUpLadder"
        }
    }

    /// The reason up to its colon: "Breakfast, lunch and dinner logged", not how it's ticked.
    var line: String { reason.components(separatedBy: ":").first ?? reason }
}
