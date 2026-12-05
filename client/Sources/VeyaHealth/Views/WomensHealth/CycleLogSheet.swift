import SwiftData
import SwiftUI

/// Log a day: bleeding (with drops), how you feel (symptoms for your life
/// stage, then the rest), and a note. Saves into `CycleEntry` and refreshes the
/// cycle everywhere. See DESIGN.md › Women's health.
struct CycleLogSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let day: Date
    let stage: LifeStage?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var entries: [CycleEntry]

    /// Nothing is picked for you: no bleeding answer until you tap one (saved as none if you don't).
    @State private var flow: Flow?
    @State private var symptoms: Set<BodySymptom> = []
    @State private var note = ""
    @State private var showAll = false
    @State private var loaded = false

    private let rose = CyclePhase.menstrual.color

    private var existing: CycleEntry? {
        let key = Day.key(for: day)
        return entries.first { $0.day == key }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Calendar.current.isDateInToday(day) ? "Today" : day.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .font(Typography.cardTitle)
                            .accessibilityAddTraits(.isHeader)
                        Text("How's your body?")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }

                if stage != .pregnant && stage != .menopause {
                    label("Bleeding")
                    // Construct's marble pick, as Mind's mood: five dips from no bleeding to heavy, the drops
                    // over each word, the marble in the flow's own shade of rose. Nothing is picked until you
                    // touch it (saved as none if you don't).
                    MarblePick(
                        options: Flow.allCases.map(\.title),
                        marks: Flow.allCases.map(Self.dropsMark),
                        colors: Flow.allCases.map(flowColor),
                        selected: flow.flatMap { Flow.allCases.firstIndex(of: $0) },
                        label: "Bleeding"
                    ) { index in
                        withAnimation(.snappy) { flow = Flow.allCases[index] }
                    }
                    .padding(.top, 4)
                } else if stage == .pregnant {
                    Label("Any bleeding in pregnancy is worth a call to your doctor.", systemImage: "phone.fill")
                        .font(Typography.caption)
                        .foregroundStyle(rose)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 18)
                }

                label("How you feel")
                let common = BodySymptom.common(for: stage)
                let shown = showAll ? common + BodySymptom.allCases.filter { !common.contains($0) } : common
                FlowLayout(spacing: 8) {
                    ForEach(shown) { symptom in
                        let isOn = symptoms.contains(symptom)
                        Button {
                            withAnimation(.snappy) { if isOn { symptoms.remove(symptom) } else { symptoms.insert(symptom) } }
                        } label: {
                            Label(symptom.title, systemImage: symptom.symbol)
                                .font(Typography.subtext)
                                .foregroundStyle(isOn ? (photoTheme?.deep ?? Color.white) : (photoTheme?.cream ?? Theme.ink))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(isOn ? (photoTheme?.cream ?? Sky.myHealth.eyebrow) : (photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: Capsule())
                        }
                        .buttonStyle(CardButtonStyle())
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
                if !showAll {
                    Button("More") { withAnimation(.snappy) { showAll = true } }
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.tone ?? Sky.myHealth.eyebrow))
                        .padding(.top, 10)
                }

                label("Note")
                TextField("Anything else? (optional)", text: $note, axis: .vertical)
                    .font(Typography.subtext)
                    .lineLimit(2...5)
                    .padding(14)
                    .adaptiveGlass(radius: 18, shadow: false)

                AsyncButton(
                    label: "Save",
                    symbol: "checkmark",
                    tone: (photoTheme?.cream ?? Theme.ink),
                    savingLine: "Saving your day…",
                    savedLine: "Day saved",
                    action: { try save() },
                    onSaved: { dismiss() }
                )
                .frame(maxWidth: .infinity)
                .padding(.top, 24)

                if existing != nil {
                    Button(role: .destructive) {
                        if let existing { context.delete(existing) }
                        try? context.save()
                        CycleCache.refresh(in: context)
                        NotificationPrefs.scheduleCycle()
                        dismiss()
                    } label: {
                        Text("Remove this day's log")
                            .font(Typography.subtext)
                            .foregroundStyle(Theme.Metric.red)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                    }
                    .buttonStyle(.plain)
                }

                Text("Kept private to your account, encrypted.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .skyBackground(.labs, entrance: .zoom)
        .preferredColorScheme(photoTheme == nil ? .light : .dark)
        .sensoryFeedback(.selection, trigger: flow)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let existing {
                flow = existing.flow
                symptoms = Set(existing.symptoms)
                note = existing.note
            }
        }
    }

    /// The drops over a flow's word: a slashed circle for none, an outlined drop for spotting, then one to
    /// three filled drops.
    private static func dropsMark(_ option: Flow) -> Text {
        switch option {
        case .dry: Text(Image(systemName: "circle.slash"))
        case .spotting: Text(Image(systemName: "drop"))
        default: (0..<option.drops).reduce(Text("")) { text, _ in text + Text(Image(systemName: "drop.fill")) }
        }
    }

    /// Each flow's shade of rose, from grey for none to deep rose for heavy: the marble wears it.
    private func flowColor(_ option: Flow) -> Color {
        switch option {
        case .dry: (photoTheme?.soft ?? Theme.subtle).opacity(0.7)
        case .spotting: rose.mix(with: .white, by: 0.45)
        case .light: rose.mix(with: .white, by: 0.2)
        case .medium: rose
        case .heavy: rose.mix(with: .black, by: 0.22)
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(Typography.eyebrow)
            .eyebrowStyle()
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            .padding(.leading, 4)
            .padding(.top, 24)
            .padding(.bottom, 10)
    }

    /// Saves the day; the button then shows "Saved" and closes the sheet.
    private func save() throws {
        let ordered = BodySymptom.allCases.filter { symptoms.contains($0) }
        if let existing {
            existing.flow = flow ?? existing.flow
            existing.symptoms = ordered
            existing.note = note
        } else {
            context.insert(CycleEntry(day: day, flow: flow ?? .dry, symptoms: ordered, note: note))
        }
        try context.save()
        CycleCache.refresh(in: context)
        NotificationPrefs.scheduleCycle()
    }
}
