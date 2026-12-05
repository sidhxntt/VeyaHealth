import SwiftData
import SwiftUI
import UIKit

// MARK: - Reminders warning

/// Why dose reminders might not arrive, at the top of Your Medications while any medicine has reminders on:
/// notifications never allowed, refused or off in iOS, medicine reminders turned off in Profile ›
/// Notifications, or a Focus that can hold them back. Each says what to do, with a button that does it. Nothing
/// shows while they're fine. It checks again whenever the app comes back (from Settings, say).
struct ReminderWarning: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let medications: [Medication]

    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var status: MedicationReminders.Status = .ok

    private struct Message {
        let symbol: String
        let color: Color
        let title: String
        let detail: String
        let action: String
    }

    private var wantsReminders: Bool {
        medications.contains { $0.isActive && $0.remindersOn && $0.schedule != .asNeeded }
    }

    private var message: Message? {
        switch status {
        case .ok:
            nil
        case .notAsked:
            Message(symbol: "bell.badge.fill", color: Theme.Metric.orange, title: "Allow notifications",
                    detail: "Veya Health can't remind you about doses until notifications are allowed.", action: "Allow notifications")
        case .denied:
            Message(symbol: "bell.slash.fill", color: Theme.Metric.red, title: "Notifications are off",
                    detail: "Dose reminders can't reach you. Turn on notifications for Veya Health in Settings.", action: "Open Settings")
        case .turnedOff:
            Message(symbol: "bell.slash.fill", color: Theme.Metric.orange, title: "Medicine reminders are off",
                    detail: "They're turned off in Profile › Notifications, so no dose reminders are sent.", action: "Turn them on")
        case .focusBlocks:
            Message(symbol: "moon.fill", color: Theme.Metric.purple, title: "A Focus can hold reminders back",
                    detail: "Allow time-sensitive notifications for Veya Health in Settings so dose reminders get through.", action: "Open Settings")
        }
    }

    var body: some View {
        Group {
            if wantsReminders, let message {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: message.symbol)
                            .font(Typography.button)
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(message.color, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(message.title)
                                .font(Typography.button)
                            Text(message.detail)
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    AsyncButton(label: message.action, tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false, compact: true) {
                        await fix()
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .adaptiveGlass(radius: 24)
                .padding(.top, 18)
                .accessibilityElement(children: .contain)
                .transition(.opacity)
            }
        }
        .task { await check() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await check() } }
        }
    }

    private func check() async {
        let now = await MedicationReminders.status()
        withAnimation(.snappy) { status = now }
    }

    private func fix() async {
        switch status {
        case .ok:
            break
        case .notAsked:
            _ = await MedicationReminders.requestPermission()
            await MedicationReminders.refreshAll(in: context)
        case .denied, .focusBlocks:
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { _ = await UIApplication.shared.open(url) }
        case .turnedOff:
            UserDefaults.standard.set(true, forKey: NotificationPrefs.Kind.medicines.key)
            await MedicationReminders.refreshAll(in: context)
        }
        await check()
    }
}

// MARK: - Warnings in the add form

/// Shown when a medicine being added has the same name as one already being taken: a second entry could mean a
/// double dose. On the form's colour, like `AllergyWarning`.
struct DuplicateWarning: View {
    let existing: Medication

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text("You already take \(existing.name) (\(existing.doseText)). Adding it again could mean a double dose. If the dose changed, stop the old one in Your Medications.")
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

// MARK: - Daily limit

/// "Only when needed": the most doses in a day before Veya Health warns.
enum DoseLimit {
    static let choices = [0, 1, 2, 3, 4, 6, 8]

    static func title(_ count: Int) -> String {
        count == 0 ? "No daily limit" : "At most \(count) a day"
    }
}

// MARK: - Amount

/// A dose's amount: − and + move in the unit's steps, and any strength can be typed (2.5 mg, 12.5 mcg, 81 mg).
/// On the add form's colour.
struct AmountField: View {
    @Binding var amount: Double
    let unit: String

    @State private var text = ""
    @FocusState private var focused: Bool

    private var input: (range: ClosedRange<Double>, step: Double) {
        if case let .number(range, step, _) = MedicineForm.amountInput(for: unit) { return (range, step) }
        return (0.01...100_000, 1)
    }

    var body: some View {
        HStack(spacing: 8) {
            stepButton("minus", enabled: amount - input.step >= input.range.lowerBound) { move(-1) }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("", text: $text, prompt: Text("0").foregroundStyle(.white.opacity(0.5)))
                    .font(Typography.heading)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused($focused)
                    .tint(.white)
                    .frame(minWidth: 40, maxWidth: 150)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Amount in \(unit)")
                Text(unit)
                    .font(Typography.subtext)
                    .opacity(0.85)
            }
            .frame(maxWidth: .infinity)
            stepButton("plus", enabled: amount + input.step <= input.range.upperBound) { move(1) }
        }
        .padding(10)
        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .onAppear { text = Self.format(amount) }
        .onChange(of: amount) { _, new in
            if !focused { text = Self.format(new) }
        }
        .onChange(of: text) { _, new in
            amount = Self.parse(new).map { min($0, input.range.upperBound) } ?? 0
        }
        .onChange(of: focused) { _, isFocused in
            if !isFocused { text = Self.format(amount) }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = false }
                    .font(Typography.button)
            }
        }
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.button)
                .frame(width: 48, height: 48)
                .background(.white.opacity(0.22), in: Circle())
        }
        .buttonStyle(CardButtonStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(symbol == "minus" ? "Less" : "More")
    }

    private func move(_ direction: Double) {
        focused = false
        let step = input.step
        let next = ((amount + direction * step) / step).rounded() * step
        guard input.range.contains(next) else { return }
        withAnimation(.snappy) { amount = next }
    }

    /// The typed number, with a comma or a point.
    static func parse(_ text: String) -> Double? {
        let value = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        return value.flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
    }

    static func format(_ value: Double) -> String {
        guard value > 0 else { return "" }
        return value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }
}

// MARK: - Changing dose times

/// Change a medicine's dose times, from its sheet. Each dose keeps its id (`Medication.setSlots`), so doses
/// already logged today stay logged at their new time. "4 or more times a day" can add and remove times; "every
/// few hours" picks the gap and the first dose. Reminders are rebuilt on save.
struct EditDoseTimesView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let medication: Medication

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context

    private struct Row: Identifiable {
        let id = UUID()
        var slotID: String?
        var minute: Int
    }

    @State private var rows: [Row] = []
    @State private var interval = 6
    @State private var first = 8 * 60

    private var everyHours: Bool { medication.schedule == .everyHours }
    private var canAdd: Bool { medication.schedule == .severalTimes && rows.count < 12 }
    private var canRemove: Bool { medication.schedule == .severalTimes && rows.count > 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .frame(width: 40, height: 40)
                        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Theme.surface), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                Spacer()
            }
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 20)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Dose times")
                        .font(Typography.heading)
                        .accessibilityAddTraits(.isHeader)
                    Text(medication.name)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    card
                        .padding(.top, 20)
                }
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .skyBackground(.medicines)
        .safeAreaInset(edge: .bottom) {
            AsyncButton(label: "Save times", symbol: "checkmark", tone: (photoTheme?.cream ?? Theme.ink), savedLabel: "Saved", savedLine: "Dose times saved",
                        action: { try save() }, onSaved: { dismiss() })
                .frame(maxWidth: .infinity)
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 8)
        }
        .onAppear(perform: load)
        .preferredColorScheme(photoTheme == nil ? .light : .dark)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            if everyHours {
                Text("How many hours apart?")
                    .font(Typography.cardTitle)
                FlowChips([4, 6, 8, 12], selected: interval) { interval = $0 } label: { "Every \($0) hours" }
                ValueStepper(label: "First dose", value: Binding(get: { Double(first) }, set: { first = Int($0) }),
                             metric: GoalMetric(id: "time", name: "First dose", phrase: "", unit: "", input: .time(start: first)))
                Text("Doses at " + DoseSchedule.times(every: interval, from: first).map(MedicationText.time).joined(separator: ", "))
                    .font(Typography.caption)
                    .opacity(0.85)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach($rows) { $row in
                    HStack(spacing: 8) {
                        ValueStepper(label: rows.count > 1 ? "Dose \((rows.firstIndex { $0.id == row.id } ?? 0) + 1)" : nil,
                                     value: Binding(get: { Double(row.minute) }, set: { row.minute = Int($0) }),
                                     metric: GoalMetric(id: "time", name: "Dose time", phrase: "", unit: "", input: .time(start: row.minute)))
                        if canRemove {
                            Button { rows.removeAll { $0.id == row.id } } label: {
                                Image(systemName: "minus.circle.fill")
                                    .font(Typography.cardTitle)
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Remove this time")
                        }
                    }
                }
                if canAdd {
                    Button {
                        rows.append(Row(slotID: nil, minute: min((rows.map(\.minute).max() ?? 8 * 60) + 120, 23 * 60)))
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
            Label("Doses you've already logged stay logged.", systemImage: "checkmark.circle")
                .font(Typography.caption)
                .opacity(0.85)
                .padding(.top, 6)
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveDepthCard(Theme.Depth.form, radius: 32)
    }

    private func load() {
        rows = medication.slots.map { Row(slotID: $0.id, minute: $0.minute) }
        if everyHours {
            interval = medication.intervalHours > 0 ? medication.intervalHours : max(24 / max(medication.times.count, 1), 1)
            first = medication.times.first ?? 8 * 60
        }
    }

    private func save() throws {
        if everyHours {
            // The new times, earliest first, keep the old doses' ids in order.
            let old = medication.slots
            let times = DoseSchedule.times(every: interval, from: first)
            medication.setSlots(times.enumerated().map { index, minute in (index < old.count ? old[index].id : nil, minute) })
            medication.intervalHours = interval
        } else {
            medication.setSlots(rows.map { ($0.slotID, $0.minute) })
        }
        try context.save()
        MedicationReminders.reschedule(in: context)
    }
}
