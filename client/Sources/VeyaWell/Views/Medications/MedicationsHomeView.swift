import Inject
import SwiftData
import SwiftUI

/// Medicines Reminder Logging: an empty state until there's a medicine, then
/// "Your Medications". Tap a card to log today's doses.
struct MedicationsHomeView: View {
    var onAdd: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Medication.createdAt) private var medications: [Medication]
    @Environment(\.openCare) private var openCare
    @State private var logging: Medication?

    var body: some View {
        Group {
            if medications.isEmpty {
                empty
            } else {
                list
            }
        }
        .onAppear { MedicationReminders.reschedule(in: context) }
        .enableInjection()
    }

    /// Back, and (on the list) +.
    private func header(showsAdd: Bool) -> some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Back")
            Spacer()
            if showsAdd {
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Add a medication")
            }
        }
        .font(Typography.button)
        .foregroundStyle(Theme.ink)
        .buttonStyle(.plain)
        .padding(.horizontal, ScreenLayout.margin)
    }

    private var empty: some View {
        VStack(spacing: 0) {
            header(showsAdd: false)
            EmptyStateView(
                heading: "Your Medications",
                art: "Medicine",
                tint: Sky.medicines.eyebrow,
                eyebrow: "No medicines yet",
                title: "Never miss a dose",
                message: "Add what you take and when. VeyaWell reminds you and keeps the log.",
                benefits: [
                    EmptyStateBenefit(symbol: "bell.badge.fill", title: "Reminders on time", detail: "A nudge at each dose, with food timing"),
                    EmptyStateBenefit(symbol: "checkmark.circle.fill", title: "One-tap logging", detail: "Mark each dose taken or skipped"),
                    EmptyStateBenefit(symbol: "heart.text.square.fill", title: "Part of your health score", detail: "Doses taken count towards it"),
                ],
                actionTitle: "Add a Medicine",
                action: onAdd
            )
        }
        .skyBackground(.medicines)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
    }

    // MARK: List

    private enum Tab: Hashable { case today, all }
    @State private var tab: Tab = .today

    /// Every dose due today, earliest first.
    private var slots: [DoseSlot] {
        medications.enumerated().flatMap { index, medication -> [DoseSlot] in
            guard medication.isDue(on: .now) else { return [] }
            let tint = Theme.Depth.palette[index % Theme.Depth.palette.count]
            return medication.times.map { DoseSlot(medication: medication, minute: $0, tint: tint) }
        }
        .sorted { $0.minute < $1.minute }
    }

    private var asNeeded: [Medication] { medications.filter { $0.schedule == .asNeeded } }

    private var list: some View {
        let doses = slots
        return VStack(spacing: 0) {
            header(showsAdd: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 0) {
                        VStack(alignment: .leading, spacing: 6) {
                            Eyebrow(Date.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)), color: Sky.medicines.eyebrow)
                            // Two lines on purpose: "Your" over "Medications", each kept whole.
                            Text("Your\nMedications")
                                .font(Typography.heading)
                                .lineLimit(2)
                                .minimumScaleFactor(0.4)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                        }
                        Spacer(minLength: 0)
                        LottieArt("Medicine")
                            .frame(width: 120, height: 112)
                            .accessibilityHidden(true)
                    }

                    TodayCard(slots: doses) { slot in
                        DoseLogging.mark(slot.medication, minute: slot.minute, taken: true, in: context)
                    }
                    .padding(.top, 18)

                    SubTabs(selection: $tab, tabs: [
                        SubTab(value: .today, title: "Today", count: doses.count),
                        SubTab(value: .all, title: "All medicines", count: medications.count),
                    ])
                    .padding(.top, 22)

                    Group {
                        switch tab {
                        case .today: today(doses)
                        case .all: grid
                        }
                    }
                    .id(tab)
                    .transition(.opacity)
                    .padding(.top, 16)
                }
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 32)
                .animation(.snappy, value: tab)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(Theme.ink)
        .skyBackground(.medicines)
        .sheet(item: $logging) { medication in
            DoseLogSheet(
                medication: medication,
                tint: tint(for: medication),
                onDelete: {
                    logging = nil
                    delete(medication)
                },
                onAskCare: { topic in
                    // Care+ opens on the main stack, so the sheet closes first.
                    logging = nil
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(350))
                        openCare(topic)
                    }
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
    }

    /// Today's doses by part of the day, then the as-needed medicines.
    @ViewBuilder
    private func today(_ slots: [DoseSlot]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if slots.isEmpty && asNeeded.isEmpty {
                Text("No doses due today.")
                    .font(Typography.subtext)
                    .foregroundStyle(Theme.subtle)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .glassCard(radius: 24, shadow: false)
            }
            ForEach(DayPart.allCases) { part in
                let items = slots.filter { DayPart(minute: $0.minute) == part }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(part.title, systemImage: part.symbol)
                            .font(Typography.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(Theme.subtle)
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, slot in
                                if index > 0 { Divider().overlay(Theme.ink.opacity(0.06)).padding(.leading, 76) }
                                DoseRow(slot: slot, onOpen: { logging = slot.medication }) { taken in
                                    DoseLogging.mark(slot.medication, minute: slot.minute, taken: taken, in: context)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .glassCard(radius: 22, shadow: false)
                    }
                }
            }
            if !asNeeded.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("As needed", systemImage: "hand.raised.fill")
                        .font(Typography.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.subtle)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(Array(asNeeded.enumerated()), id: \.element.persistentModelID) { index, medication in
                            if index > 0 { Divider().overlay(Theme.ink.opacity(0.06)) }
                            AsNeededRow(medication: medication, onOpen: { logging = medication }) {
                                DoseLogging.logNow(medication, in: context)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .glassCard(radius: 22, shadow: false)
                }
            }
        }
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Array(medications.enumerated()), id: \.element.persistentModelID) { index, medication in
                Button { logging = medication } label: {
                    MedicationCard(
                        medication: medication,
                        tint: Theme.Depth.palette[index % Theme.Depth.palette.count]
                    )
                }
                .buttonStyle(CardButtonStyle())
                .contextMenu {
                    Button(role: .destructive) { delete(medication) } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
    }

    /// A medicine's colour: its place in the list, as on its card.
    private func tint(for medication: Medication) -> DepthTint {
        let index = medications.firstIndex { $0.persistentModelID == medication.persistentModelID } ?? 0
        return Theme.Depth.palette[index % Theme.Depth.palette.count]
    }

    private func delete(_ medication: Medication) {
        withAnimation { context.delete(medication) }
        try? context.save()
        MedicationReminders.reschedule(in: context)
    }
}

// MARK: - Today

/// One scheduled dose today.
private struct DoseSlot: Identifiable {
    let medication: Medication
    let minute: Int
    let tint: DepthTint
    var id: String { "\(ObjectIdentifier(medication).hashValue)-\(minute)" }

    var log: DoseLog? { medication.log(at: minute, on: .now) }
    var taken: Bool { log?.takenAt != nil }
    var skipped: Bool { log?.skipped == true }
    var isPast: Bool {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: .now)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0) > minute
    }
}

private enum DayPart: Int, CaseIterable, Identifiable {
    case morning, afternoon, evening, night
    var id: Self { self }

    init(minute: Int) {
        switch minute {
        case ..<(12 * 60): self = .morning
        case ..<(17 * 60): self = .afternoon
        case ..<(21 * 60): self = .evening
        default: self = .night
        }
    }

    var title: String {
        switch self {
        case .morning: "Morning"
        case .afternoon: "Afternoon"
        case .evening: "Evening"
        case .night: "Night"
        }
    }

    var symbol: String {
        switch self {
        case .morning: "sunrise.fill"
        case .afternoon: "sun.max.fill"
        case .evening: "sunset.fill"
        case .night: "moon.stars.fill"
        }
    }
}

/// Taking, skipping and logging doses, shared by the list and the sheet.
private enum DoseLogging {
    /// Taken or skipped; marking the current state again clears it.
    @MainActor
    static func mark(_ medication: Medication, minute: Int, taken: Bool, in context: ModelContext) {
        if let log = medication.log(at: minute, on: .now) {
            let alreadySo = taken ? log.takenAt != nil : log.skipped
            if alreadySo {
                context.delete(log)
            } else {
                log.takenAt = taken ? .now : nil
                log.skipped = !taken
            }
        } else {
            let log = DoseLog(day: .now, minute: minute, takenAt: taken ? .now : nil, skipped: !taken)
            log.medication = medication
            context.insert(log)
        }
        try? context.save()
    }

    @MainActor
    static func logNow(_ medication: Medication, in context: ModelContext) {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: .now)
        let log = DoseLog(day: .now, minute: (parts.hour ?? 0) * 60 + (parts.minute ?? 0), takenAt: .now, skipped: false)
        log.medication = medication
        context.insert(log)
        try? context.save()
    }
}

/// Today at a glance: a ring of doses taken against due, and the next dose with a
/// button to mark it taken (or "All done for today").
private struct TodayCard: View {
    let slots: [DoseSlot]
    let onTake: (DoseSlot) -> Void

    var body: some View {
        let due = slots.count
        let taken = slots.filter(\.taken).count
        let next = slots.first { !$0.taken && !$0.skipped }

        HStack(alignment: .center, spacing: 18) {
            ZStack {
                ProgressRing(progress: due == 0 ? 0 : Double(taken) / Double(due), lineWidth: 10, color: Theme.Card.medicines, track: Theme.Card.medicines.opacity(0.18), delay: 0.15)
                VStack(spacing: 0) {
                    Text("\(taken)/\(due)")
                        .font(Typography.numeral(28))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("taken")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                }
                .padding(.horizontal, 12)
            }
            .frame(width: 100, height: 100)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(taken) of \(due) doses taken today")

            VStack(alignment: .leading, spacing: 6) {
                if let next {
                    Text(next.isPast ? "Due now" : "Next dose")
                        .font(Typography.eyebrow)
                        .eyebrowStyle()
                        .foregroundStyle(next.isPast ? Theme.Metric.orange : Sky.medicines.eyebrow)
                    Text(next.medication.name)
                        .font(Typography.button)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(MedicationText.time(next.minute)) · \(next.medication.doseText)" + (next.medication.food == .any ? "" : " · \(next.medication.food.title.lowercased())"))
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                    AsyncButton(label: "Mark taken", leadingSymbol: "checkmark", tone: Theme.ink, instant: true, showsLine: false, compact: true) {
                        onTake(next)
                    }
                    .padding(.top, 4)
                } else {
                    Text(due == 0 ? "Nothing due" : "All done")
                        .font(Typography.eyebrow)
                        .eyebrowStyle()
                        .foregroundStyle(Theme.good)
                    Text(due == 0 ? "No doses today" : "Every dose logged today")
                        .font(Typography.button)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Nice work. Logs count towards your streaks.")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .glassCard(radius: 28)
        .sensoryFeedback(.success, trigger: taken)
    }
}

/// A dose today: the time, the medicine's colour, its name and dose, and a
/// check to mark it taken (tap again to undo). Skipped doses say so.
private struct DoseRow: View {
    let slot: DoseSlot
    let onOpen: () -> Void
    let onMark: (Bool) -> Void

    var body: some View {
        let late = slot.isPast && !slot.taken && !slot.skipped
        HStack(spacing: 12) {
            Text(MedicationText.time(slot.minute))
                .font(Typography.caption)
                .fontWeight(.semibold)
                .foregroundStyle(late ? Theme.Metric.orange : Theme.subtle)
                .frame(width: 64, alignment: .leading)
            Capsule()
                .fill(slot.tint.base)
                .frame(width: 4, height: 36)
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(slot.medication.name)
                        .font(Typography.subtext)
                        .foregroundStyle(Theme.ink)
                        .strikethrough(slot.skipped)
                    Text(slot.skipped ? "Skipped" : (slot.medication.food == .any ? slot.medication.doseText : "\(slot.medication.doseText) · \(slot.medication.food.title.lowercased())"))
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens this medicine")
            Button { onMark(true) } label: {
                Image(systemName: slot.taken ? "checkmark.circle.fill" : "circle")
                    .font(Typography.cardTitle)
                    .foregroundStyle(slot.taken ? Theme.good : (late ? Theme.Metric.orange : Theme.ink.opacity(0.35)))
                    .frame(width: 44, height: 44)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(slot.taken ? "Taken. Tap to undo" : "Mark taken")
            .contextMenu {
                Button { onMark(false) } label: { Label(slot.skipped ? "Undo skip" : "Skip this dose", systemImage: "forward.end") }
            }
        }
        .padding(.vertical, 10)
        .sensoryFeedback(.success, trigger: slot.taken)
    }
}

/// An as-needed medicine: how many today, and a button to log one now.
private struct AsNeededRow: View {
    let medication: Medication
    let onOpen: () -> Void
    let onLog: () -> Void

    var body: some View {
        let count = medication.logs(on: .now).filter { $0.takenAt != nil }.count
        HStack(spacing: 12) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(medication.name)
                        .font(Typography.subtext)
                        .foregroundStyle(Theme.ink)
                    Text(count == 0 ? "\(medication.doseText) · none today" : "\(medication.doseText) · \(count) today")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: onLog) {
                Label("Log dose", systemImage: "plus")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(Theme.ink.opacity(0.07), in: Capsule())
            }
            .buttonStyle(CardButtonStyle())
        }
        .padding(.vertical, 12)
    }
}

// MARK: - Card

extension MedicineForm {
    var symbol: String {
        switch self {
        case .tablet: "pills.fill"
        case .capsule: "capsule.fill"
        case .liquid: "waterbottle.fill"
        case .drops: "drop.fill"
        case .inhaler: "lungs.fill"
        case .injection: "syringe.fill"
        case .cream: "bandage.fill"
        }
    }
}

/// A medicine's card: its form, name and dose, schedule, and a dot per dose today
/// (filled when taken, crossed when skipped).
private struct MedicationCard: View {
    let medication: Medication
    let tint: DepthTint

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: medication.form.symbol)
                    .font(Typography.caption)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 32, height: 32)
                    .background(.white.opacity(0.55), in: Circle())
                Spacer()
                if medication.remindersOn {
                    Image(systemName: "bell.fill")
                        .font(Typography.caption)
                        .accessibilityLabel("Reminders on")
                }
            }
            Text(medication.name)
                .font(Typography.button)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            Text(medication.doseText)
                .font(Typography.caption)
                .opacity(0.75)
                .fixedSize(horizontal: false, vertical: true)
            Text(medication.scheduleText)
                .font(Typography.caption)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Spacer(minLength: 12)
            if medication.schedule != .asNeeded, medication.isDue(on: .now) {
                HStack(spacing: 5) {
                    ForEach(medication.times, id: \.self) { minute in
                        let log = medication.log(at: minute, on: .now)
                        Image(systemName: log?.takenAt != nil ? "circle.fill" : (log?.skipped == true ? "xmark.circle" : "circle"))
                            .font(Typography.caption)
                    }
                }
                .accessibilityHidden(true)
                .padding(.bottom, 4)
            }
            Text(medication.todayStatus)
                .font(Typography.caption)
                .fontWeight(.semibold)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.ink)
        .multilineTextAlignment(.leading)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
        .depthCard(tint, radius: 24)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Log today's doses")
    }
}

/// One medicine in full: its card (form, name, dose, schedule, today's status),
/// today's doses to take or skip, the last 7 days, the details, reminders,
/// Care+'s take, and delete (with a confirmation).
private struct DoseLogSheet: View {
    let medication: Medication
    let tint: DepthTint
    let onDelete: () -> Void
    let onAskCare: (CareTopic) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(Typography.subtext)
                            .foregroundStyle(Theme.ink)
                            .frame(width: 40, height: 40)
                            .background(.white.opacity(0.7), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    Spacer()
                }

                hero
                    .padding(.top, 18)

                section("Today")
                todayCard

                if medication.schedule != .asNeeded {
                    section("Last 7 days")
                    WeekAdherence(medication: medication)
                }

                section("Details")
                details

                if medication.schedule != .asNeeded {
                    remindersRow
                        .padding(.top, 12)
                }

                CareTakeView(topic: .medicine(medication))
                    .padding(.top, 12)

                AsyncButton(label: "Ask Care+", leadingSymbol: "sparkles", tone: Theme.ink, instant: true, showsLine: false) {
                    onAskCare(.medicine(medication))
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 22)

                Button { confirmingDelete = true } label: {
                    Label("Delete medication", systemImage: "trash")
                        .font(Typography.subtext)
                        .foregroundStyle(Theme.Metric.red)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
                .confirmationDialog("Delete \(medication.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete medication", role: .destructive, action: onDelete)
                } message: {
                    Text("Its reminders and dose history are removed too.")
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 20)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .skyBackground(.medicines)
        .environment(\.openCare, OpenCare { topic in onAskCare(topic) })
        .preferredColorScheme(.light)
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .font(Typography.button)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 26)
            .padding(.bottom, 10)
    }

    /// The medicine on its colour.
    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: medication.form.symbol)
                    .font(Typography.subtext)
                    .frame(width: 40, height: 40)
                    .background(.white.opacity(0.55), in: Circle())
                Text(medication.form.title)
                    .font(Typography.subtext)
                Spacer(minLength: 8)
                if medication.remindersOn {
                    Label("Reminders on", systemImage: "bell.fill")
                        .font(Typography.caption)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(.white.opacity(0.45), in: Capsule())
                        .fixedSize()
                }
            }
            Text(medication.name)
                .font(Typography.heading)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
                .accessibilityAddTraits(.isHeader)
            Text(medication.doseText)
                .font(Typography.subtext)
                .opacity(0.8)
                .fixedSize(horizontal: false, vertical: true)
            Text(medication.scheduleText + (medication.food == .any ? "" : " · \(medication.food.title.lowercased())"))
                .font(Typography.caption)
                .fontWeight(.semibold)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            Text(medication.todayStatus)
                .font(Typography.caption)
                .fontWeight(.semibold)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(.white.opacity(0.45), in: Capsule())
                .padding(.top, 14)
        }
        .foregroundStyle(Theme.ink)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .depthCard(tint, radius: 28)
    }

    // MARK: Today

    @ViewBuilder
    private var todayCard: some View {
        if medication.schedule == .asNeeded {
            let taken = medication.logs(on: .now).compactMap(\.takenAt)
            VStack(alignment: .leading, spacing: 12) {
                if taken.isEmpty {
                    Text("None taken today.")
                        .font(Typography.subtext)
                        .foregroundStyle(Theme.subtle)
                } else {
                    ForEach(taken, id: \.self) { time in
                        Label("Taken at \(time.formatted(date: .omitted, time: .shortened))", systemImage: "checkmark.circle.fill")
                            .font(Typography.subtext)
                            .foregroundStyle(Theme.good)
                    }
                }
                AsyncButton(label: "Log a dose now", leadingSymbol: "plus", tone: Theme.ink, stretches: true, instant: true, showsLine: false, compact: true) {
                    logNow()
                }
            }
            .padding(16)
            .glassCard(radius: 22, shadow: false)
        } else if medication.isDue(on: .now) {
            VStack(spacing: 0) {
                ForEach(Array(medication.times.enumerated()), id: \.element) { index, minute in
                    if index > 0 { Divider().overlay(Theme.ink.opacity(0.06)) }
                    doseRow(minute)
                }
            }
            .padding(.horizontal, 16)
            .glassCard(radius: 22, shadow: false)
        } else {
            Text("No doses due today.")
                .font(Typography.subtext)
                .foregroundStyle(Theme.subtle)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .glassCard(radius: 22, shadow: false)
        }
    }

    /// The time and its state, then Skip and Take; the chosen one fills (green
    /// for taken). Tapping the current state again clears it.
    private func doseRow(_ minute: Int) -> some View {
        let log = medication.log(at: minute, on: .now)
        let taken = log?.takenAt != nil
        let skipped = log?.skipped == true
        let parts = Calendar.current.dateComponents([.hour, .minute], from: .now)
        let late = !taken && !skipped && (parts.hour ?? 0) * 60 + (parts.minute ?? 0) > minute
        let status = taken
            ? "Taken at \(log?.takenAt?.formatted(date: .omitted, time: .shortened) ?? "")"
            : (skipped ? "Skipped" : (late ? "Not logged yet" : "Coming up"))

        return HStack(spacing: 12) {
            Image(systemName: taken ? "checkmark.circle.fill" : (skipped ? "forward.end.circle.fill" : "clock"))
                .font(Typography.cardTitle)
                .foregroundStyle(taken ? Theme.good : (skipped ? Theme.subtle : (late ? Theme.Metric.orange : Theme.ink.opacity(0.35))))
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 2) {
                Text(MedicationText.time(minute))
                    .font(Typography.numeral(22))
                Text(status)
                    .font(Typography.caption)
                    .foregroundStyle(late ? Theme.Metric.orange : Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button { mark(minute, taken: false) } label: {
                Text(skipped ? "Skipped" : "Skip")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(skipped ? .white : Theme.ink)
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(skipped ? Theme.subtle : Theme.ink.opacity(0.07), in: Capsule())
                    .fixedSize()
            }
            .buttonStyle(CardButtonStyle())
            Button { mark(minute, taken: true) } label: {
                Label(taken ? "Taken" : "Take", systemImage: "checkmark")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(taken ? Theme.good : Theme.ink, in: Capsule())
                    .fixedSize()
            }
            .buttonStyle(CardButtonStyle())
        }
        .padding(.vertical, 14)
        .sensoryFeedback(.success, trigger: taken)
    }

    // MARK: Details and reminders

    private var details: some View {
        let calendar = Calendar.current
        let end = medication.durationDays > 0 ? calendar.date(byAdding: .day, value: medication.durationDays, to: medication.startDate) : nil
        return VStack(spacing: 0) {
            fact("Form", medication.form.title)
            Divider().overlay(Theme.ink.opacity(0.06))
            fact("Dose", medication.doseText)
            Divider().overlay(Theme.ink.opacity(0.06))
            fact("When", medication.scheduleText)
            if medication.form.asksAboutFood {
                Divider().overlay(Theme.ink.opacity(0.06))
                fact("Food", medication.food.title)
            }
            Divider().overlay(Theme.ink.opacity(0.06))
            fact("Started", medication.startDate.formatted(date: .abbreviated, time: .omitted))
            Divider().overlay(Theme.ink.opacity(0.06))
            fact("Until", end.map { "\($0.formatted(date: .abbreviated, time: .omitted)) (\(medication.durationDays) days)" } ?? "Ongoing")
        }
        .padding(.horizontal, 16)
        .glassCard(radius: 22, shadow: false)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Theme.subtle)
                .frame(width: 60, alignment: .leading)
            Text(value)
                .font(Typography.subtext)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private var remindersRow: some View {
        Toggle(isOn: Binding(
            get: { medication.remindersOn },
            set: { on in
                medication.remindersOn = on
                try? context.save()
                Task {
                    if on { _ = await MedicationReminders.requestPermission() }
                    MedicationReminders.reschedule(in: context)
                }
            }
        )) {
            HStack(spacing: 12) {
                Image(systemName: medication.remindersOn ? "bell.fill" : "bell.slash")
                    .font(Typography.subtext)
                    .foregroundStyle(medication.remindersOn ? Theme.ink : Theme.subtle)
                    .frame(width: 36, height: 36)
                    .background(Theme.ink.opacity(0.06), in: Circle())
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reminders")
                        .font(Typography.subtext)
                    Text(medication.times.isEmpty ? "At each dose" : "At " + medication.times.map(MedicationText.time).joined(separator: ", "))
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Theme.good)
        .padding(16)
        .glassCard(radius: 22, shadow: false)
    }

    private func mark(_ minute: Int, taken: Bool) {
        DoseLogging.mark(medication, minute: minute, taken: taken, in: context)
    }

    private func logNow() {
        DoseLogging.logNow(medication, in: context)
    }
}

/// The last 7 days as a column each: the weekday, a circle (green with a check
/// when every dose was taken, an orange arc when some were, a red ring when none,
/// faint when nothing was due; today dashed until logged), and "taken/due".
private struct WeekAdherence: View {
    let medication: Medication

    private struct Day: Identifiable {
        let date: Date
        let due: Int
        let taken: Int
        var id: Date { date }
    }

    var body: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }.map { day -> Day in
            guard medication.isDue(on: day) else { return Day(date: day, due: 0, taken: 0) }
            let taken = medication.times.filter { medication.log(at: $0, on: day)?.takenAt != nil }.count
            return Day(date: day, due: medication.times.count, taken: taken)
        }
        let due = days.reduce(0) { $0 + $1.due }
        let taken = days.reduce(0) { $0 + $1.taken }

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(due == 0 ? "–" : "\(Int((Double(taken) / Double(due) * 100).rounded()))%")
                    .font(Typography.numeral(28))
                Text("of doses taken")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
                Spacer()
                Text("\(taken) of \(due)")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.subtle)
            }
            HStack(spacing: 0) {
                ForEach(days) { day in
                    let isToday = calendar.isDate(day.date, inSameDayAs: today)
                    VStack(spacing: 6) {
                        Text(day.date.formatted(.dateTime.weekday(.narrow)))
                            .font(Typography.caption)
                            .fontWeight(isToday ? .bold : .medium)
                            .foregroundStyle(isToday ? Theme.ink : Theme.subtle)
                        circle(day, isToday: isToday)
                        Text(day.due == 0 ? " " : "\(day.taken)/\(day.due)")
                            .font(Typography.caption)
                            .foregroundStyle(Theme.subtle)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.due == 0 ? "\(day.date.formatted(.dateTime.weekday(.wide))): nothing due" : "\(day.date.formatted(.dateTime.weekday(.wide))): \(day.taken) of \(day.due) taken")
                }
            }
        }
        .padding(16)
        .glassCard(radius: 22, shadow: false)
    }

    @ViewBuilder
    private func circle(_ day: Day, isToday: Bool) -> some View {
        if day.due == 0 {
            Circle().fill(Theme.ink.opacity(0.06)).frame(width: 30, height: 30)
        } else if day.taken >= day.due {
            Image(systemName: "checkmark")
                .font(Typography.caption)
                .fontWeight(.bold)
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Theme.good, in: Circle())
        } else if day.taken > 0 {
            Circle()
                .trim(from: 0, to: Double(day.taken) / Double(day.due))
                .stroke(Theme.Metric.orange, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 26, height: 26)
                .background(Circle().stroke(Theme.Metric.orange.opacity(0.2), lineWidth: 4))
                .frame(width: 30, height: 30)
        } else {
            Circle()
                .stroke(isToday ? Theme.ink.opacity(0.25) : Theme.Metric.red.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: isToday ? [3, 3] : []))
                .frame(width: 28, height: 28)
                .frame(width: 30, height: 30)
        }
    }
}
