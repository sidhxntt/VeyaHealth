import Inject
import SwiftData
import SwiftUI

/// "Add Your Medications": a guided form in the orange card, one question at a
/// time. Steps appear only when they apply: creams skip the amount, food timing is
/// only asked for things you swallow, "specific days" adds a day picker, "every few
/// hours" asks how many, and as-needed medicines skip times and reminders and ask
/// for a daily limit instead. A name that matches a listed allergy, or a medicine
/// already being taken, shows a warning.
struct AddMedicationView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    /// Shown with a back arrow when pushed; the list shows it inline when empty.
    var onDone: () -> Void = {}

    private enum Step: Hashable { case name, form, amount, schedule, interval, limit, days, times, food, duration, reminders, review }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var medications: [Medication]
    @State private var draft = MedicationDraft()
    /// "Every few hours": the first dose of the day, from which the rest follow.
    @State private var firstDose = 8 * 60
    @State private var step: Step = .name
    @State private var forward = true
    @FocusState private var nameFocused: Bool

    private var steps: [Step] {
        var steps: [Step] = [.name, .form]
        if !(draft.form?.units.isEmpty ?? false) { steps.append(.amount) }
        steps.append(.schedule)
        if draft.schedule == .everyHours { steps.append(.interval) }
        if draft.schedule == .asNeeded { steps.append(.limit) }
        if draft.schedule == .specificDays { steps.append(.days) }
        if draft.schedule != .asNeeded { steps.append(.times) }
        if draft.form?.asksAboutFood ?? true { steps.append(.food) }
        steps.append(.duration)
        if draft.schedule != .asNeeded { steps.append(.reminders) }
        steps.append(.review)
        return steps
    }

    private var index: Int { steps.firstIndex(of: step) ?? 0 }

    /// Whether the current step has an answer, so the next button can go on.
    /// What's missing on this step, for the toast when Continue is tapped too soon.
    private var missingNote: String {
        switch step {
        case .name: "Type the medicine's name."
        case .form: "Pick what form it comes in."
        case .amount: "Type the strength or amount."
        case .schedule: "Choose how often you take it."
        case .interval: "Choose how many hours apart."
        case .limit: "Choose a daily limit, or no limit."
        case .days: "Pick at least one day."
        case .times: "Add at least one time."
        case .food: "Say whether to take it with food."
        case .duration: "Choose how long you'll take it."
        case .reminders: "Choose whether you want reminders."
        case .review: ""
        }
    }

    private var canContinue: Bool {
        switch step {
        case .name: !draft.name.trimmingCharacters(in: .whitespaces).isEmpty
        case .form: draft.form != nil
        case .amount: !draft.unit.isEmpty && draft.amount > 0
        case .schedule: draft.schedule != nil
        case .interval: draft.intervalHours != nil
        case .limit: draft.maxPerDay != nil
        case .days: !draft.weekdays.isEmpty
        case .times: !draft.times.isEmpty
        case .food: draft.food != nil
        case .duration: draft.durationDays != nil
        case .reminders: draft.reminders != nil
        case .review: true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: back) {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Add Your Medications")
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .accessibilityAddTraits(.isHeader)
                    card
                        .padding(.top, 24)
                }
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .skyBackground(.medicines, entrance: .zoom)
        .safeAreaInset(edge: .bottom) {
            AsyncButton(
                label: step == .review ? "Add medication" : "Continue",
                symbol: step == .review ? "checkmark" : "arrow.right",
                tone: (photoTheme?.cream ?? Theme.ink),
                savingLine: "Adding your medicine…",
                savedLabel: "Added",
                savedLine: "Medicine added",
                instant: step != .review,
                showsLine: step == .review,
                action: { if step == .review { try save() } else { advance() } },
                onSaved: onDone
            )
            .opacity(canContinue ? 1 : 0.25)
            .frame(maxWidth: .infinity)
            .missingInput(canContinue ? nil : missingNote)
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.bottom, 8)
            .animation(.snappy, value: canContinue)
        }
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
                    .foregroundStyle(Theme.Goal.form)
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
                case .form: formStep
                case .amount: amountStep
                case .schedule: scheduleStep
                case .interval: intervalStep
                case .limit: limitStep
                case .days: daysStep
                case .times: timesStep
                case .food: foodStep
                case .duration: durationStep
                case .reminders: remindersStep
                case .review: reviewStep
                }
            }
            .id(step)
            .transition(.asymmetric(
                insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
            ))
            .padding(.top, 16)

            if step != .name, step != .review {
                Label {
                    Text(draft.summary)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "list.bullet.clipboard")
                }
                .font(Typography.caption)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.16)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.top, 22)
            }
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        .adaptiveDepthCard(Theme.Depth.form, radius: 36)
        .sensoryFeedback(.selection, trigger: step)
    }

    private var nameStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            question("What's the medicine called?")
            TextField("", text: $draft.name, prompt: Text("e.g. Metformin").foregroundStyle(.white.opacity(0.55)))
                .font(Typography.cardTitle)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($nameFocused)
                .tint(.white)
                .onSubmit { if canContinue { advance() } }
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.6)).frame(height: 1) }

            if let allergy = UserProfile.current.allergy(for: draft.name) {
                AllergyWarning(allergy: allergy, medicine: draft.name)
            }
            if let same = Medication.duplicate(of: draft.name, among: medications) {
                DuplicateWarning(existing: same)
            }
            PersonalMedicineTips(medicine: draft.name)

            // Names to finish what's being typed, never a list of medicines to consider (7 Dec): nothing shows
            // until a letter is typed.
            let matches = Self.picks.filter { name in
                let typed = draft.name.trimmingCharacters(in: .whitespaces).lowercased()
                return !typed.isEmpty && name.lowercased().hasPrefix(typed) && name.lowercased() != typed
            }
            if !matches.isEmpty {
                Text("Suggestions")
                    .font(Typography.caption)
                    .opacity(0.8)
                    .padding(.top, 8)
                FlowChips(matches, selected: nil) { name in
                    draft.name = name
                    advance()
                } label: { $0 }
            }
        }
        .onAppear { nameFocused = true }
    }

    /// Names that finish what's typed in the name step. The same for everyone: no medicines picked for a person's
    /// sex or stage, which would read as suggestions to take them.
    private static let picks = ["Metformin", "Atorvastatin", "Amlodipine", "Paracetamol", "Vitamin D3", "Cetirizine", "Pantoprazole",
                                "Levothyroxine", "Ibuprofen", "Amoxicillin", "Folic acid", "Iron", "Calcium + D3", "Contraceptive pill",
                                "Tamsulosin", "Finasteride", "Tadalafil", "Rosuvastatin"]

    private func symbol(for step: Step) -> String {
        switch step {
        case .name: "character.cursor.ibeam"
        case .form: "pills.fill"
        case .amount: "scalemass.fill"
        case .schedule: "repeat"
        case .interval: "timer"
        case .limit: "hand.raised.fill"
        case .days: "calendar"
        case .times: "clock.fill"
        case .food: "fork.knife"
        case .duration: "hourglass"
        case .reminders: "bell.fill"
        case .review: "checkmark.seal.fill"
        }
    }

    private var formStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("What form is it?")
            FlowChips(MedicineForm.allCases, selected: draft.form) { form in
                draft.form = form
                draft.unit = form.units.first ?? ""
                if let unit = form.units.first, case let .number(_, _, start) = MedicineForm.amountInput(for: unit) {
                    draft.amount = Self.startAmount(start, unit: unit)
                }
                if !form.asksAboutFood { draft.food = nil }
                advance()
            } label: { $0.title }
        }
    }

    /// A strength is never guessed: mg, mcg and g start empty, so nothing like "Atorvastatin 500 mg" is saved by
    /// tapping through (18 Dec). A measure (ml, drops, puffs) keeps its usual start.
    private static func startAmount(_ start: Double, unit: String) -> Double {
        ["mg", "mcg", "g", "units"].contains(unit) ? 0 : start
    }

    private var amountStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            question(draft.form == .tablet || draft.form == .capsule ? "What strength?" : "How much each time?")
            if let form = draft.form {
                if form.units.count > 1 {
                    FlowChips(form.units, selected: draft.unit) { unit in
                        draft.unit = unit
                        if case let .number(_, _, start) = MedicineForm.amountInput(for: unit) { draft.amount = Self.startAmount(start, unit: unit) }
                    } label: { $0 }
                }
                AmountField(amount: $draft.amount, unit: draft.unit)
                Text("Type any strength, like 2.5 or 12.5.")
                    .font(Typography.caption)
                    .opacity(0.8)
            }
        }
    }

    private var scheduleStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("How often do you take it?")
            ForEach(DoseSchedule.allCases) { schedule in
                GuidedOption(title: schedule.title, selected: draft.schedule == schedule) {
                    draft.schedule = schedule
                    draft.times = schedule.defaultTimes
                    if schedule != .specificDays { draft.weekdays = [] }
                    if schedule == .asNeeded { draft.reminders = nil }
                    if schedule != .everyHours { draft.intervalHours = nil }
                    if schedule != .asNeeded { draft.maxPerDay = nil }
                    advance()
                }
            }
        }
    }

    private var intervalStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("How many hours apart?")
            FlowChips([4, 6, 8, 12], selected: draft.intervalHours) { hours in
                draft.intervalHours = hours
                draft.times = DoseSchedule.times(every: hours, from: firstDose)
                advance()
            } label: { "Every \($0) hours" }
        }
    }

    private var limitStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("At most how many a day?")
            Text("Veya Health warns you when you reach it.")
                .font(Typography.caption)
                .opacity(0.8)
            FlowChips(DoseLimit.choices, selected: draft.maxPerDay) { count in
                draft.maxPerDay = count
                advance()
            } label: { $0 == 0 ? "No limit" : "\($0)" }
        }
    }

    private var daysStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            question("Which days?")
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { weekday in
                    let isOn = draft.weekdays.contains(weekday)
                    Button {
                        if isOn { draft.weekdays.remove(weekday) } else { draft.weekdays.insert(weekday) }
                    } label: {
                        Text(Calendar.current.veryShortWeekdaySymbols[weekday - 1])
                            .font(Typography.subtext)
                            .foregroundStyle(isOn ? (photoTheme?.deep ?? Theme.Goal.form) : .white)
                            .frame(width: 36, height: 36)
                            .background(isOn ? (photoTheme?.cream ?? Color.white) : Color.white.opacity(photoTheme == nil ? 0.18 : 0.1), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Calendar.current.weekdaySymbols[weekday - 1])
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }

    @ViewBuilder
    private var timesStep: some View {
        if draft.schedule == .everyHours {
            // One time, the first dose; the rest follow every so many hours.
            VStack(alignment: .leading, spacing: 12) {
                question("When's the first dose?")
                ValueStepper(
                    label: "First dose",
                    value: Binding(
                        get: { Double(firstDose) },
                        set: {
                            firstDose = Int($0)
                            draft.times = DoseSchedule.times(every: draft.intervalHours ?? 6, from: firstDose)
                        }
                    ),
                    metric: GoalMetric(id: "time", name: "First dose time", phrase: "", unit: "", input: .time(start: firstDose))
                )
                Text("Doses at " + draft.times.map(MedicationText.time).joined(separator: ", "))
                    .font(Typography.caption)
                    .opacity(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                question(draft.times.count == 1 ? "What time?" : "What times?")
                ForEach(draft.times.indices, id: \.self) { index in
                    HStack(spacing: 8) {
                        ValueStepper(
                            label: draft.times.count > 1 ? "Dose \(index + 1)" : nil,
                            value: Binding(
                                get: { index < draft.times.count ? Double(draft.times[index]) : 0 },
                                set: { if index < draft.times.count { draft.times[index] = Int($0) } }
                            ),
                            metric: GoalMetric(id: "time", name: "Dose \(index + 1) time", phrase: "", unit: "", input: .time(start: index < draft.times.count ? draft.times[index] : 0))
                        )
                        // "4 or more times a day": add and remove times (at least four).
                        if draft.schedule == .severalTimes, draft.times.count > 4 {
                            Button { _ = withAnimation(.snappy) { draft.times.remove(at: index) } } label: {
                                Image(systemName: "minus.circle.fill")
                                    .font(Typography.cardTitle)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove dose \(index + 1)")
                        }
                    }
                }
                if draft.schedule == .severalTimes, draft.times.count < 12 {
                    Button {
                        withAnimation(.snappy) { draft.times.append(min((draft.times.max() ?? 8 * 60) + 120, 23 * 60 + 45)) }
                    } label: {
                        Label("Add a time", systemImage: "plus")
                            .font(Typography.subtext)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.18)), in: Capsule())
                    }
                    .buttonStyle(CardButtonStyle())
                }
            }
        }
    }

    private var foodStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("Before or after food?")
            ForEach(FoodTiming.allCases) { food in
                GuidedOption(title: food.title, selected: draft.food == food) {
                    draft.food = food
                    advance()
                }
            }
        }
    }

    private var durationStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("For how long?")
            FlowChips([0, 5, 7, 14, 30], selected: draft.durationDays) { days in
                draft.durationDays = days
                advance()
            } label: { $0 == 0 ? "Ongoing" : "\($0) days" }
        }
    }

    private var remindersStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            question("Remind you at each dose?")
            GuidedOption(title: "Yes, remind me", selected: draft.reminders == true) {
                draft.reminders = true
                advance()
            }
            GuidedOption(title: "No reminders", selected: draft.reminders == false) {
                draft.reminders = false
                advance()
            }
        }
    }

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your medicine")
                .font(Typography.caption)
                .opacity(0.8)
            Text(draft.summary)
                .font(Typography.cardTitle)
                .fixedSize(horizontal: false, vertical: true)
            if let allergy = UserProfile.current.allergy(for: draft.name) {
                AllergyWarning(allergy: allergy, medicine: draft.name)
            }
            if let same = Medication.duplicate(of: draft.name, among: medications) {
                DuplicateWarning(existing: same)
            }
            PersonalMedicineTips(medicine: draft.name)
            if draft.reminders == true {
                Label("Reminders at each dose", systemImage: "bell")
                    .font(Typography.subtext)
            }
            Text("Take medicines as your doctor or pharmacist told you.")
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

    /// Saves the medicine; the button then shows "Added" and calls `onDone`.
    private func save() throws {
        let medication = Medication(draft: draft)
        context.insert(medication)
        try context.save()
        if medication.remindersOn {
            Task {
                _ = await MedicationReminders.requestPermission()
                await MedicationReminders.refreshAll(in: context)
            }
        }
    }
}

// MARK: - Guided form pieces

/// The colour of the guided form around these pieces: a chosen answer turns white
/// with text in this colour. Orange (`Theme.Depth.form`) unless the form sets its
/// own: a challenge's gradient, a goal area's colour. See DESIGN.md › Guided forms.
private struct FormTintKey: EnvironmentKey {
    static var defaultValue: DepthTint { Theme.Depth.form }
}

extension EnvironmentValues {
    var formTint: DepthTint {
        get { self[FormTintKey.self] }
        set { self[FormTintKey.self] = newValue }
    }
}

/// Shown when a medicine's name matches an allergy listed in Edit profile, by
/// name or by family (penicillins, NSAIDs, sulfa drugs, cephalosporins).
struct AllergyWarning: View {
    let allergy: String
    let medicine: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text("You've listed an allergy to \(allergy). Check with your doctor or pharmacist before taking \(medicine.trimmingCharacters(in: .whitespaces)).")
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Typography.caption)
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Metric.red.opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Women-friendly and Men-friendly notes for the medicine being added. Men:
/// ED medicines and nitrates never together, alpha-blockers and dizziness,
/// finasteride and PSA, testosterone and statins. Women: iron with vitamin C,
/// calcium apart from iron, the pill at the same time each day, and a caution on
/// any new medicine in pregnancy or while breastfeeding. See DESIGN.md › Women-friendly.
struct PersonalMedicineTips: View {
    let medicine: String

    private var tips: [(symbol: String, text: String, caution: Bool)] {
        let person = UserProfile.current
        let name = medicine.trimmingCharacters(in: .whitespaces).lowercased()
        guard person.womensHealthEnabled || person.mensHealthEnabled, !name.isEmpty else { return [] }
        func has(_ words: String...) -> Bool { words.contains { name.contains($0) } }
        var out: [(symbol: String, text: String, caution: Bool)] = []
        if person.mensHealthEnabled {
            if has("sildenafil", "tadalafil", "vardenafil", "avanafil", "viagra", "cialis") {
                out.append(("exclamationmark.triangle.fill", "Never take with nitrate medicines (GTN spray, isosorbide) or \"poppers\": blood pressure can drop dangerously. With heart problems, check with your doctor first.", true))
            }
            if has("nitroglycerin", "nitrate", "glyceryl trinitrate", "gtn", "isosorbide") {
                out.append(("exclamationmark.triangle.fill", "Never take with sildenafil, tadalafil or similar medicines: blood pressure can drop dangerously.", true))
            }
            if has("tamsulosin", "alfuzosin", "doxazosin", "silodosin", "terazosin") {
                out.append(("figure.stand", "Can make you dizzy when you stand up, especially the first few doses. Take it after the same meal each day and get up slowly. Tell your eye surgeon before cataract surgery.", false))
            }
            if has("finasteride", "dutasteride") {
                out.append(("testtube.2", "Lowers PSA by about half: tell your doctor you take it before a PSA test. Anyone who is or may be pregnant shouldn't handle broken tablets.", false))
            }
            if has("testosterone") {
                out.append(("exclamationmark.triangle.fill", "Only with a confirmed low level and your doctor's supervision: it needs regular blood count and PSA checks, and it stops sperm production.", true))
            }
            if has("statin"), !name.contains("nystatin") {
                out.append(("clock.fill", name.contains("simvastatin") ? "Simvastatin works best in the evening. Mention any unexplained muscle aches." : "Take it at the same time each day. Mention any unexplained muscle aches.", false))
            }
        }
        guard person.womensHealthEnabled else { return out }
        if has("iron", "ferrous", "ferr") {
            out.append(("leaf.fill", "Iron absorbs best with vitamin C, like a glass of orange juice, and at least 2 hours away from tea, coffee, milk and calcium.", false))
        }
        if has("calcium") {
            out.append(("clock.fill", "Take calcium at least 2 hours apart from iron and thyroid tablets, so each one works.", false))
        }
        if has("pill", "contracept", "desogestrel", "levonorgestrel", "drospirenone", "norethisterone", "ethinyl") {
            out.append(("bell.fill", "Take the pill at the same time every day: turn on reminders below. Being sick, diarrhoea and some antibiotics or epilepsy medicines can lower protection, so ask your pharmacist.", false))
        }
        if has("folic", "prenatal") {
            out.append(("heart.fill", "Folic acid works best started before pregnancy and taken every day through the first 12 weeks.", false))
        }
        let safe = has("folic", "prenatal", "iron", "calcium", "vitamin d", "d3")
        if !safe {
            if person.isPregnant {
                out.append(("exclamationmark.triangle.fill", "You're pregnant: check with your doctor or pharmacist before starting \(medicine.trimmingCharacters(in: .whitespaces)), even if it's sold over the counter.", true))
            } else if person.isPostpartum {
                out.append(("exclamationmark.triangle.fill", "If you're breastfeeding, check with your doctor or pharmacist that \(medicine.trimmingCharacters(in: .whitespaces)) is safe for your baby.", true))
            } else if person.stage == .trying {
                out.append(("exclamationmark.triangle.fill", "You're trying to conceive: ask your doctor or pharmacist whether \(medicine.trimmingCharacters(in: .whitespaces)) is safe in early pregnancy.", true))
            }
        }
        return out
    }

    var body: some View {
        let list = tips
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(list.enumerated()), id: \.offset) { _, tip in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: tip.symbol)
                        Text(tip.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(Typography.caption)
                    .foregroundStyle(.white)
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(tip.caution ? Theme.Metric.red.opacity(0.92) : Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// A full-width answer in a guided-form card.
struct GuidedOption: View {
    @Environment(\.photoTheme) private var photoTheme
    let title: String
    let selected: Bool
    let action: () -> Void

    @Environment(\.formTint) private var tint

    var body: some View {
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
}

/// Short answers on a setup form's colour: the ink-drop chips (`GlidePicker`, as on Lab Reports and
/// Prescriptions) in a row that scrolls. On the form's colour the words are white and the drop is white,
/// with the chosen answer's words in the form's tint.
struct FlowChips<Item: Hashable>: View {
    let items: [Item]
    let selected: Item?
    let onSelect: (Item) -> Void
    let label: (Item) -> String

    @Environment(\.formTint) private var tint

    init(_ items: [Item], selected: Item?, onSelect: @escaping (Item) -> Void, label: @escaping (Item) -> String) {
        self.items = items
        self.selected = selected
        self.onSelect = onSelect
        self.label = label
    }

    var body: some View {
        GlidePicker(items, selected: selected, margin: 0, words: .white, wordsOnDrop: tint.base) { item in
            if let item { onSelect(item) }
        } chip: { item in
            .plain(label(item), color: .white)
        }
    }
}

/// Lays children out left to right, wrapping to a new row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = Self.measure(subview, width: width)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + rowHeight)
    }

    /// A subview's ideal size, never wider than the row: a long chip truncates
    /// instead of pushing the layout (and the screen) wider.
    private static func measure(_ subview: LayoutSubview, width: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard width.isFinite, ideal.width > width else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = Self.measure(subview, width: bounds.width)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
