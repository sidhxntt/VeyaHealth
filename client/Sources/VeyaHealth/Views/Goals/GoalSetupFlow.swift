import Inject
import SwiftData
import SwiftUI

/// The guided setup after "Care+ Setting" or "Manual Setting": choose areas, then
/// one page per area. Care+ Setting: pick from Care+'s suggestions. Manual
/// Setting: build your own with the custom goal form, as many as you like.
/// Shared by Personal Goals and Checks and Fitness Goals and Checks.
struct GoalSetupFlow: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let program: GoalProgram
    let mode: GoalSetupMode
    var onFinish: () -> Void = {}

    private struct Slot: Hashable {
        let area: TrackArea
        let kind: GoalKind
    }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \SymptomNote.createdAt, order: .reverse) private var notes: [SymptomNote]
    @Query(sort: \MedicalDocument.createdAt, order: .reverse) private var documents: [MedicalDocument]
    @Query private var existing: [PersonalGoal]
    @Query(sort: \Medication.createdAt) private var medications: [Medication]

    @State private var areas: Set<TrackArea>
    /// nil while choosing areas; otherwise the index into `chosen`.
    @State private var page: Int?
    @State private var kind: GoalKind = .goal
    /// Bumped after each custom goal is added, so the form starts fresh.
    @State private var formRound = 0
    @State private var suggestions: [Slot: [String]] = [:]
    @State private var custom: [Slot: [String]] = [:]
    @State private var picked: [Slot: Set<String>] = [:]
    @State private var careTexts: Set<String> = []
    /// Suggestions built from the Health Profile, by text: their reasons.
    @State private var reasons: [String: GoalSuggestion] = [:]
    @State private var healthContext: GoalContext?
    @State private var loading: Set<TrackArea> = []
    @State private var careUnavailable = false

    private let margin = ScreenLayout.margin
    private var chosen: [TrackArea] { program.areas.filter(areas.contains) }

    init(program: GoalProgram, mode: GoalSetupMode, onFinish: @escaping () -> Void = {}) {
        self.program = program
        self.mode = mode
        self.onFinish = onFinish
        // Nothing is picked for you: every area starts unpicked.
        _areas = State(initialValue: [])
    }
    private var isLastPage: Bool { page == chosen.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if let page, chosen.indices.contains(page) {
                    areaPage(chosen[page])
                        .id(chosen[page])
                } else {
                    areaPicker
                }
            }
            .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .skyBackground(program == .health ? .goals : .workouts, entrance: .zoom)
        .safeAreaInset(edge: .bottom) { bottomBar }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme == nil ? .light : .dark)
        .enableInjection()
    }

    // MARK: Chrome

    private var header: some View {
        HStack {
            Button(action: back) {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Spacer()
            // Progress: the area picker, then a segment per area.
            HStack(spacing: 4) {
                ForEach(0...chosen.count, id: \.self) { index in
                    Capsule()
                        .fill(index <= (page ?? -1) + 1 ? (photoTheme?.cream ?? Theme.ink) : Theme.Metric.track.opacity(0.6))
                        .frame(width: index == (page ?? -1) + 1 ? 22 : 12, height: 5)
                }
            }
            .animation(.snappy, value: page)
            .animation(.snappy, value: chosen.count)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \((page ?? -1) + 2) of \(chosen.count + 1)")
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .padding(.horizontal, margin)
    }

    private var bottomBar: some View {
        let enabled = !(page == nil && areas.isEmpty)
        let title: String
        if page == nil {
            title = areas.isEmpty ? "Pick at least one" : "Continue with \(areas.count)"
        } else {
            title = isLastPage ? "Save" : "Next"
        }
        return HStack(spacing: 10) {
            if page != nil {
                // Always its full size; the button takes what's left.
                KindToggle(kind: $kind)
                    .fixedSize()
                    .layoutPriority(1)
            }
            AsyncButton(
                label: title,
                symbol: page != nil && isLastPage ? "checkmark" : "arrow.right",
                tone: (photoTheme?.cream ?? Theme.ink),
                stretches: true,
                instant: true,
                showsLine: false
            ) {
                next()
            }
            .opacity(enabled ? 1 : 0.25)
            .missingInput(enabled ? nil : "Pick at least one area.")
        }
        .padding(.horizontal, margin)
        .padding(.bottom, 8)
    }

    // MARK: Choose areas

    /// The areas as the same card deck as the symptom notes (Construct's aura deck), each card a Tonic tile in
    /// the area's colour with a drawing that moves and a pick mark top right. The pill under the deck picks
    /// or unpicks the front one; Select all and the count stay above it.
    private var areaPicker: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Choose what you want to track")
                .font(Typography.heading)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .accessibilityAddTraits(.isHeader)
            Text(mode == .care ? "Pick one or more. Care+ will suggest goals and checks for each." : "Pick one or more.")
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)

            HStack {
                Text("\(areas.count) of \(program.areas.count) picked")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                Spacer()
                Button(areas.count == program.areas.count ? "Clear" : "Select all") {
                    withAnimation(.snappy) {
                        areas = areas.count == program.areas.count ? [] : Set(program.areas)
                    }
                }
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            }
            .padding(.top, 20)

            CardDeck(
                items: program.areas,
                key: { $0.rawValue },
                cardHeight: { _ in 380 },
                glow: { areaTint($0).base },
                words: CardDeckWords(title: "Areas", one: "area", many: "areas"),
                action: CardDeckAction(
                    title: { areas.contains($0) ? "Picked · \($0.title)" : "Pick \($0.title)" },
                    short: "Pick",
                    ink: .white,
                    label: "Pick or unpick this area",
                    perform: { area in
                        withAnimation(.snappy) {
                            if areas.contains(area) { areas.remove(area) } else { areas.insert(area) }
                        }
                    }
                ),
                describe: { "\($0.title). \($0.blurb)\(areas.contains($0) ? ". Picked" : "")" },
                card: { area, front in
                    ToolTile(
                        title: area.title,
                        line: area.blurb,
                        number: "",
                        unit: "",
                        words: [areas.contains(area) ? "Picked" : "Tap Pick to add"],
                        drawing: Self.drawing(for: area),
                        ground: .from([areaTint(area).light, areaTint(area).base]),
                        value: 0,
                        front: front,
                        picked: areas.contains(area)
                    )
                },
                info: { area in
                    // One line, never cut: whether it's picked, with the area's glyph.
                    HStack(spacing: 6) {
                        Image(systemName: area.symbol).foregroundStyle(areaTint(area).base)
                        Text(areas.contains(area) ? "\(area.title) is picked" : "Not picked yet").lineLimit(1)
                    }
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                },
                panel: { area in
                    Text(area.blurb)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .adaptiveGlass(radius: 22)
                }
            )
            .frame(maxHeight: .infinity)
            .padding(.top, 8)
            .sensoryFeedback(.selection, trigger: areas)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .padding(.horizontal, margin)
        .padding(.bottom, 8)
    }

    private func areaTint(_ area: TrackArea) -> DepthTint {
        Theme.Depth.palette[(program.areas.firstIndex(of: area) ?? 0) % Theme.Depth.palette.count]
    }

    /// Each area's own 3D illustration (client/scripts/fitness-art; see DESIGN.md › Illustrations).
    private static func drawing(for area: TrackArea) -> ToolTile.Drawing {
        switch area {
        case .sleep: .art("AreaSleep")
        case .fatigue: .art("AreaFatigue")
        case .restingHeartRate: .art("AreaRestingHeart")
        case .medicationTiming: .art("AreaMedicationTiming")
        case .symptoms: .art("AreaSymptoms")
        case .labs: .art("AreaLabs")
        case .mind: .art("AreaMind")
        case .womensHealth: .art("AreaWomensHealth")
        case .mensHealth: .art("AreaMensHealth")
        case .fatLoss: .art("AreaFatLoss")
        case .weightGain: .art("AreaWeightGain")
        case .bodyRecomposition: .art("AreaBodyRecomposition")
        case .leanBulking: .art("AreaLeanBulking")
        case .endurance: .art("AreaEndurance")
        case .cardio: .art("AreaCardio")
        }
    }

    // MARK: One area

    private func areaPage(_ area: TrackArea) -> some View {
        let slot = Slot(area: area, kind: kind)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Set Goals & Checks for \(area.title)")
                    .font(Typography.heading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .accessibilityAddTraits(.isHeader)

                if mode == .manual {
                    manualPage(area, slot: slot)
                } else if loading.contains(area) {
                    Text("Care+ is writing suggestions from what you've logged…")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .padding(.top, 20)
                    grid(Array(repeating: "Sleep at least seven hours on five nights per week.", count: 6), slot: slot)
                        .redacted(reason: .placeholder)
                        .allowsHitTesting(false)
                } else {
                    profileCard(area)
                        .padding(.top, 16)
                    grid(suggestions[slot] ?? [], slot: slot)
                }
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, margin)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .onAppear { load(area) }
    }

    /// Manual Setting: the custom goal form for this area and kind, then what's
    /// been added (tap one to leave it out).
    @ViewBuilder
    private func manualPage(_ area: TrackArea, slot: Slot) -> some View {
        let mine = custom[slot] ?? []
        let kept = mine.filter { picked[slot]?.contains($0) == true }.count
        Text("Build your own \(kind.singular.lowercased()): choose what to measure, set the target and add it. Add as many as you like.")
            .font(Typography.subtext)
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)

        CustomGoalForm(area: area, kind: kind) { text in
            withAnimation(.snappy) {
                add(text, to: slot)
                formRound += 1
            }
        }
        // The form takes the area's colour, as on its card in the picker and the list.
        .environment(\.formTint, Theme.Depth.palette[(program.areas.firstIndex(of: area) ?? 0) % Theme.Depth.palette.count])
        .id("\(area.rawValue)-\(kind.rawValue)-\(formRound)")
        .padding(.top, 20)
        .transition(.opacity.combined(with: .scale(scale: 0.97)))

        HStack(alignment: .firstTextBaseline) {
            Text("Your \(kind.title.lowercased())")
                .font(Typography.button)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if !mine.isEmpty {
                Text("\(kept) of \(mine.count) kept")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
        }
        .padding(.top, 28)

        if mine.isEmpty {
            Text("Nothing added yet. Each \(kind.singular.lowercased()) you add shows up here.")
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .adaptiveGlass(radius: 22, shadow: false)
                .padding(.top, 12)
        } else {
            grid(mine, slot: slot)
        }
    }

    private func grid(_ items: [String], slot: Slot) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, text in
                let isPicked = picked[slot]?.contains(text) ?? false
                Button {
                    withAnimation(.snappy) {
                        if isPicked { picked[slot]?.remove(text) } else { picked[slot, default: []].insert(text) }
                    }
                } label: {
                    GoalCard(
                        text: text,
                        tint: Theme.Depth.palette[index % Theme.Depth.palette.count],
                        selected: isPicked,
                        fromCare: careTexts.contains(text) || reasons[text] != nil,
                        reason: reasons[text]
                    )
                }
                .buttonStyle(CardButtonStyle())
            }
        }
        .padding(.top, 20)
        .sensoryFeedback(.selection, trigger: picked[slot])
    }

    // MARK: Actions

    private func back() {
        if let page {
            withAnimation(.snappy) { self.page = page == 0 ? nil : page - 1 }
        } else {
            dismiss()
        }
    }

    private func next() {
        guard let page else {
            guard !chosen.isEmpty else { return }
            kind = .goal
            withAnimation(.snappy) { self.page = 0 }
            return
        }
        if isLastPage {
            save()
            onFinish()
        } else {
            kind = .goal
            withAnimation(.snappy) { self.page = page + 1 }
        }
    }

    private func add(_ text: String, to slot: Slot) {
        if !(custom[slot] ?? []).contains(text) { custom[slot, default: []].insert(text, at: 0) }
        picked[slot, default: []].insert(text)
    }

    /// Fills in suggestions for an area the first time its page shows.
    private func load(_ area: TrackArea) {
        let slots = GoalKind.allCases.map { Slot(area: area, kind: $0) }
        guard slots.contains(where: { suggestions[$0] == nil }), !loading.contains(area) else { return }

        // Manual Setting builds its own; only Care+ Setting suggests.
        guard mode == .care else { return }

        loading.insert(area)
        let profile = healthContext ?? GoalContext(notes: notes, documents: documents, medications: medications)
        healthContext = profile
        Task {
            for slot in slots {
                // From the Health Profile first, each with its reason; then Care+
                // writes more with the whole profile in mind; then the built-in ones.
                let personal = profile.suggestions(for: area, kind: slot.kind)
                for suggestion in personal { reasons[suggestion.text] = suggestion }
                let hints = personal.map { "- \($0.text) (because: \($0.reason))" }.joined(separator: "\n")
                let written = await GoalAdvisor.suggestions(for: area, kind: slot.kind, context: profile.text, hints: hints)
                if written == nil { careUnavailable = true }
                var seen: Set<String> = []
                let items = (personal.map(\.text) + (written ?? []) + area.suggestions(slot.kind))
                    .filter { seen.insert($0.lowercased()).inserted }
                suggestions[slot] = Array(items.prefix(max(6, personal.count + 3)))
                if let written { careTexts.formUnion(written) }
                // Nothing is picked for you: every suggestion starts unpicked.
            }
            withAnimation { _ = loading.remove(area) }
        }
    }

    /// What this area's suggestions were built from in the Health Profile, each
    /// record with its source; or a note that there was nothing to go on.
    @ViewBuilder
    private func profileCard(_ area: TrackArea) -> some View {
        let used = healthContext?.reasons(for: area) ?? []
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                SourceStack(sources: HealthSource.allCases, size: 24)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Built from your Health Profile")
                        .font(Typography.subtext)
                    Text(careUnavailable
                         ? "Care+ needs Apple Intelligence to write more, so the rest are Veya Health's standard ones."
                         : "Care+ adds more with your whole profile in mind. Tap to pick or unpick.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if used.isEmpty {
                Text("Nothing in your records for \(area.title.lowercased()) yet, so these are general suggestions.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(used) { item in
                    Label {
                        Text(item.reason)
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: item.symbol)
                            .foregroundStyle(item.color)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 22, shadow: false)
    }

    private func save() {
        let already = Set(existing.map { "\($0.areaID)|\($0.kindID)|\($0.text)" })
        for area in chosen {
            for kind in GoalKind.allCases {
                let slot = Slot(area: area, kind: kind)
                let ordered = (custom[slot] ?? []) + (suggestions[slot] ?? [])
                for text in ordered where picked[slot]?.contains(text) == true {
                    guard !already.contains("\(area.rawValue)|\(kind.rawValue)|\(text)") else { continue }
                    let goal = PersonalGoal(area: area, kind: kind, text: text, isFromCare: careTexts.contains(text) || reasons[text] != nil)
                    goal.reason = reasons[text]?.reason ?? ""
                    context.insert(goal)
                }
            }
        }
        try? context.save()
    }
}

// MARK: - Pieces

/// "Goals | Checks" capsule switch.
struct KindToggle: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @Binding var kind: GoalKind
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 0) {
            ForEach(GoalKind.allCases) { option in
                Button {
                    withAnimation(.snappy) { kind = option }
                } label: {
                    Text(option.title)
                        .font(Typography.button)
                        .foregroundStyle(kind == option ? (photoTheme?.deep ?? .white) : (photoTheme?.cream ?? Theme.ink))
                        .fixedSize()
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .background {
                            if kind == option {
                                Capsule()
                                    .fill((photoTheme?.cream ?? Theme.ink))
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(kind == option ? .isSelected : [])
            }
        }
        .padding(3)
        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Theme.surface), in: Capsule())
        .sensoryFeedback(.selection, trigger: kind)
    }
}

/// A coloured goal card. `selected` nil means not selectable (the goals list).
struct GoalCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let text: String
    let tint: DepthTint
    var selected: Bool?
    var fromCare = false
    var isCheck = false
    /// Why it's suggested, from the Health Profile.
    var reason: GoalSuggestion?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text)
                .font(Typography.subtext)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let reason {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: reason.symbol)
                    Text(reason.reason)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(Typography.caption)
                .opacity(0.75)
                .padding(.top, 8)
            }
            Spacer(minLength: 6)
            HStack(spacing: 8) {
                if isCheck {
                    Label("Check", systemImage: "bell")
                        .font(Typography.caption)
                }
                if fromCare {
                    Label("Care+", systemImage: "sparkles")
                        .font(Typography.caption)
                }
                Spacer(minLength: 0)
                if let selected {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(Typography.button)
                }
            }
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .adaptiveDepthCard(tint, radius: 22)
        .overlay {
            if selected == true {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke((photoTheme?.cream ?? Theme.ink), lineWidth: 3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(selected == true ? .isSelected : [])
    }
}
