import SwiftData
import SwiftUI

/// Log one men's reading: blood pressure, waist, the two-question mood check-in
/// (PHQ-2) or the prostate symptom score (IPSS). Saves a `MensLog` and refreshes
/// `MensCache`. See DESIGN.md › Men-friendly.
struct MensLogSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let kind: MensLogKind

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue

    @State private var systolic: Double = 120
    @State private var diastolic: Double = 80
    @State private var waist: Double = 90
    @State private var mood: [Int] = [-1, -1]
    @State private var prostate: [Int] = Array(repeating: -1, count: 7)
    @State private var note = ""
    @State private var loaded = false

    private let accent = MenStyle.accent

    private var ready: Bool {
        switch kind {
        case .bloodPressure: systolic > diastolic
        case .waist: true
        case .mood: !mood.contains(-1)
        case .prostate: !prostate.contains(-1)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title)
                            .font(Typography.cardTitle)
                            .accessibilityAddTraits(.isHeader)
                        Text(subtitle)
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Button("Cancel") { dismiss() }
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }

                switch kind {
                case .bloodPressure: bloodPressureForm
                case .waist: waistForm
                case .mood: moodForm
                case .prostate: prostateForm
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
                    tone: ready ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.cream ?? Theme.ink).opacity(0.3),
                    savingLine: "Saving your reading…",
                    savedLine: "Reading saved",
                    action: { try save() },
                    onSaved: { dismiss() }
                )
                .frame(maxWidth: .infinity)
                .missingInput(ready ? nil : (kind == .bloodPressure ? "The top number should be higher than the bottom one." : "Answer every question."))
                .padding(.top, 24)

                Text("Kept private to your account, encrypted.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .skyBackground(.metrics, entrance: .zoom)
        .preferredColorScheme(photoTheme == nil ? .light : .dark)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let cm = UserProfile.resolvedDetails(detailsJSON, gender: genderRaw).waistCm { waist = Double(cm) }
            if let last = MensCache.summary.latest {
                systolic = Double(last.systolic)
                diastolic = Double(last.diastolic)
            }
        }
    }

    private var subtitle: String {
        switch kind {
        case .bloodPressure: "Sit quietly for 5 minutes first, arm resting at heart height."
        case .waist: "Measure halfway between your lowest rib and the top of your hip, after breathing out."
        case .mood: "Over the last two weeks, how often have you been bothered by…"
        case .prostate: "Over the last month, how often have you had…"
        }
    }

    // MARK: Forms

    private var bloodPressureForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            label("Top number (systolic)")
            NumberStepper(value: $systolic, range: 70...250, unit: "mmHg", tint: accent)
            label("Bottom number (diastolic)")
            NumberStepper(value: $diastolic, range: 40...150, unit: "mmHg", tint: accent)
            let band = MensSummary.band(Int(systolic), Int(diastolic))
            resultLine(band.title, color: band.color, text: bloodPressureAdvice(Int(systolic), Int(diastolic)))
        }
    }

    private func bloodPressureAdvice(_ s: Int, _ d: Int) -> String {
        if s >= 180 || d >= 120 { return "Very high. Sit quietly and measure again in 5 minutes. If it's still this high, or you have chest pain, a bad headache or trouble seeing, get medical help now." }
        if s >= 140 || d >= 90 { return "High. One reading isn't a diagnosis: measure on a few mornings this week and show your doctor." }
        if s >= 130 || d >= 80 { return "A little raised. Less salt, more walking and less alcohol all bring it down." }
        if s < 90 || d < 60 { return "On the low side. Fine if you feel well; mention it if you feel dizzy or faint." }
        return "A healthy reading. Keep checking now and then."
    }

    private var waistForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            label("Waist")
            NumberStepper(value: $waist, range: 50...170, unit: "cm", tint: accent)
            let band = MensSummary.waistBand(waist)
            resultLine(band.title, color: band.color, text: waist >= 102
                ? "Over 102 cm raises the risk of diabetes and heart disease. Losing even 5 cm helps."
                : waist >= 90 ? "For men, 94 cm (90 cm for South Asian men) is where the risk starts to rise. Walking and less sugar help." : "A healthy waist for men.")
        }
    }

    private var moodForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<2, id: \.self) { index in
                label(MensQuestions.mood[index])
                choices(MensQuestions.moodAnswers, selected: mood[index]) { mood[index] = $0 }
            }
            if !mood.contains(-1) {
                let total = mood.reduce(0, +)
                resultLine(total >= 3 ? "Worth a talk" : "Coping", color: total >= 3 ? Theme.Metric.orange : Theme.good, text: total >= 3
                    ? "Thanks for being honest. Feeling like this is common, and it's treatable. Talk to your doctor, or someone you trust, soon. If you ever think about harming yourself, call your local emergency number now."
                    : "Sounds like you're coping. Check in again in a couple of weeks, sooner if things change.")
            }
            Text("These are the two questions doctors use as a first check (PHQ-2). They aren't a diagnosis.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
    }

    private var prostateForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<6, id: \.self) { index in
                label(MensQuestions.prostate[index])
                choices(MensQuestions.prostateAnswers, selected: prostate[index]) { prostate[index] = $0 }
            }
            label(MensQuestions.night)
            choices(MensQuestions.nightAnswers, selected: prostate[6]) { prostate[6] = $0 }
            if !prostate.contains(-1) {
                let total = prostate.reduce(0, +)
                let band = MensQuestions.prostateBand(total)
                resultLine("\(band.title) · \(total) of 35", color: band.color, text: band.advice)
            }
            Text("The International Prostate Symptom Score (IPSS), used by doctors. It isn't a diagnosis; take your score to your appointment.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
    }

    // MARK: Pieces

    private func choices(_ options: [String], selected: Int, onSelect: @escaping (Int) -> Void) -> some View {
        // The ink-drop chips (`GlidePicker`), as on Lab Reports and Prescriptions; the drop in the accent.
        GlidePicker(Array(options.indices), selected: options.indices.contains(selected) ? selected : nil, margin: 0) { index in
            if let index { onSelect(index) }
        } chip: { index in
            .plain(options[index], color: accent)
        }
    }

    private func resultLine(_ title: String, color: Color, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Typography.subtext)
                .foregroundStyle(color)
            Text(text)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.top, 16)
        .transition(.opacity)
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(Typography.subtext)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.leading, 4)
            .padding(.top, 22)
            .padding(.bottom, 10)
    }

    /// Saves the reading; the button then shows "Saved" and closes the sheet.
    private func save() throws {
        let values: [Double] = switch kind {
        case .bloodPressure: [systolic, diastolic]
        case .waist: [waist]
        case .mood: mood.map(Double.init)
        case .prostate: prostate.map(Double.init)
        }
        context.insert(MensLog(kind: kind, values: values, note: note.trimmingCharacters(in: .whitespacesAndNewlines)))
        if kind == .waist {
            // Keeps Edit profile's waist in step with the latest measurement.
            var details = UserProfile.resolvedDetails(detailsJSON, gender: genderRaw)
            details.waistCm = Int(waist.rounded())
            detailsJSON = details.json
        }
        try context.save()
        MensCache.refresh(in: context)
        NotificationPrefs.scheduleMens()
    }
}

/// A big number with minus and plus buttons; hold a button to move faster.
struct NumberStepper: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @Binding var value: Double
    let range: ClosedRange<Double>
    let unit: String
    let tint: Color

    var body: some View {
        HStack {
            button("minus", enabled: value > range.lowerBound) { value = max(range.lowerBound, value - 1) }
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(Int(value))")
                    .font(Typography.numeral(44))
                    .contentTransition(.numericText())
                Text(unit)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            Spacer()
            button("plus", enabled: value < range.upperBound) { value = min(range.upperBound, value + 1) }
        }
        .padding(10)
        .adaptiveGlass(radius: 20, shadow: false)
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(Int(value)) \(unit)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(range.upperBound, value + 1)
            case .decrement: value = max(range.lowerBound, value - 1)
            @unknown default: break
            }
        }
    }

    private func button(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy) { action() }
        } label: {
            Image(systemName: symbol)
                .font(Typography.button)
                .fontWeight(.bold)
                .foregroundStyle(enabled ? Color.white : (photoTheme?.soft ?? Theme.subtle))
                .frame(width: 48, height: 48)
                .background(enabled ? tint : (photoTheme?.cream ?? Theme.ink).opacity(0.08), in: Circle())
        }
        .buttonStyle(CardButtonStyle())
        .disabled(!enabled)
        .buttonRepeatBehavior(.enabled)
    }
}
