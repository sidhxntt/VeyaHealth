import Inject
import SwiftData
import SwiftUI

/// Medicines Reminder Logging: an empty state until there's a medicine, then
/// "Your Medications". Tap a card to log today's doses.
struct MedicationsHomeView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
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
        // Tops up the reminders (they also refresh at every launch, return to the app and save).
        .task { await MedicationReminders.refreshAll(in: context) }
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
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .buttonStyle(.plain)
        .padding(.horizontal, ScreenLayout.margin)
    }

    private var empty: some View {
        VStack(spacing: 0) {
            header(showsAdd: false)
            EmptyStateView(
                heading: "Your Medications",
                art: "Medicine",
                tint: (photoTheme?.tone ?? Sky.medicines.eyebrow),
                eyebrow: "No medicines yet",
                title: "Never miss a dose",
                message: "Add what you take and when. Veya Health reminds you and keeps the log.",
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
        .preferredColorScheme(photoTheme?.scheme ?? .light)
    }

    // MARK: List

    private enum Tab: Hashable { case today, all }
    @State private var tab: Tab = .today

    /// Medicines being taken now, and the ones stopped or finished (kept with their dose history).
    private var active: [Medication] { medications.filter(\.isActive) }
    private var past: [Medication] { medications.filter { !$0.isActive } }

    /// Every dose due today, earliest first.
    private var slots: [DoseSlot] {
        active.flatMap { medication -> [DoseSlot] in
            let color = tint(for: medication)
            return medication.dueSlots(on: Day.today).map { DoseSlot(medication: medication, slot: $0, tint: color) }
        }
        .sorted { $0.minute < $1.minute }
    }

    private var asNeeded: [Medication] { active.filter { $0.schedule == .asNeeded } }

    private var list: some View {
        let doses = slots
        return VStack(spacing: 0) {
            header(showsAdd: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 0) {
                        VStack(alignment: .leading, spacing: 6) {
                            Eyebrow(Date.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)), color: (photoTheme?.tone ?? Sky.medicines.eyebrow))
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

                    ReminderWarning(medications: active)

                    TodayCard(slots: doses) { slot in
                        DoseLogging.mark(slot.medication, slot: slot.slot, taken: true, in: context)
                    }
                    .padding(.top, 18)

                    SubTabs(selection: $tab, tabs: [
                        SubTab(value: .today, title: "Today", count: doses.count),
                        SubTab(value: .all, title: "All medicines", count: active.count),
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
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .skyBackground(.medicines)
        .sheet(item: $logging) { medication in
            DoseLogSheet(
                medication: medication,
                tint: tint(for: medication),
                onStop: {
                    logging = nil
                    stop(medication)
                },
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
            .photoSheet(photoTheme)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
    }

    /// Today's doses by part of the day, then the as-needed medicines.
    @ViewBuilder
    private func today(_ slots: [DoseSlot]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if slots.isEmpty && asNeeded.isEmpty {
                Text("No doses due today.")
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .adaptiveGlass(radius: 24, shadow: false)
            }
            ForEach(DayPart.allCases) { part in
                let items = slots.filter { DayPart(minute: $0.minute) == part }
                if !items.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(part.title, systemImage: part.symbol)
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, slot in
                                if index > 0 { Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)).padding(.leading, 76) }
                                DoseRow(slot: slot, onOpen: { logging = slot.medication }) { taken in
                                    DoseLogging.mark(slot.medication, slot: slot.slot, taken: taken, in: context)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .adaptiveGlass(radius: 22, shadow: false)
                    }
                }
            }
            if !asNeeded.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("As needed", systemImage: "hand.raised.fill")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 0) {
                        ForEach(Array(asNeeded.enumerated()), id: \.element.persistentModelID) { index, medication in
                            if index > 0 { Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)) }
                            AsNeededRow(medication: medication, onOpen: { logging = medication }) {
                                DoseLogging.logNow(medication, in: context)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .adaptiveGlass(radius: 22, shadow: false)
                }
            }
        }
    }

    /// The medicines being taken, then Past medicines.
    private var grid: some View {
        VStack(alignment: .leading, spacing: 18) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(active, id: \.persistentModelID) { medication in
                    Button { logging = medication } label: {
                        MedicationCard(medication: medication, tint: tint(for: medication))
                    }
                    .buttonStyle(CardButtonStyle())
                    .contextMenu {
                        Button { stop(medication) } label: {
                            Label("Stop taking", systemImage: "archivebox")
                        }
                    }
                }
            }
            if !past.isEmpty { pastList }
        }
    }

    /// Stopped and finished medicines, kept with their dose history: open one to see it, take it again, or
    /// delete it for good.
    private var pastList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Past medicines", systemImage: "archivebox.fill")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(past.enumerated()), id: \.element.persistentModelID) { index, medication in
                    if index > 0 { Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)) }
                    Button { logging = medication } label: {
                        HStack(spacing: 12) {
                            Image(systemName: medication.form.symbol)
                                .font(Typography.caption)
                                .frame(width: 34, height: 34)
                                .background((photoTheme?.cream ?? Theme.ink).opacity(0.06), in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(medication.name)
                                    .font(Typography.subtext)
                                Text(Self.pastLine(medication))
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        }
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Shows its dose history")
                }
            }
            .padding(.horizontal, 14)
            .adaptiveGlass(radius: 22, shadow: false)
        }
    }

    /// "Stopped 3 Dec · 41 doses taken" or "Finished 5 Dec · 15 doses taken".
    private static func pastLine(_ medication: Medication) -> String {
        let taken = medication.logs.filter { $0.takenAt != nil }.count
        let count = taken == 1 ? "1 dose taken" : "\(taken) doses taken"
        if let stopped = medication.archivedAt {
            return "Stopped \(stopped.formatted(.dateTime.day().month(.abbreviated))) · \(count)"
        }
        let end = Day.local(medication.courseLastDay ?? medication.startDate)
        return "Finished \(end.formatted(.dateTime.day().month(.abbreviated))) · \(count)"
    }

    /// A medicine's colour: its place in the list, as on its card.
    private func tint(for medication: Medication) -> DepthTint {
        let index = medications.firstIndex { $0.persistentModelID == medication.persistentModelID } ?? 0
        return Theme.Depth.palette[index % Theme.Depth.palette.count]
    }

    /// Stops it: its reminders end and nothing more is due, while its dose history stays, under Past
    /// medicines. Deleting is a second, deliberate step from there, so a slip never loses the history.
    private func stop(_ medication: Medication) {
        withAnimation { medication.archive() }
        try? context.save()
        MedicationReminders.reschedule(in: context)
    }

    /// Deletes it and its dose history on every device (offered only for a past medicine, after asking).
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
    let slot: DoseSlotTime
    let tint: DepthTint
    var minute: Int { slot.minute }
    var id: String { "\(ObjectIdentifier(medication).hashValue)-\(slot.id)" }

    var log: DoseLog? { medication.log(for: slot, on: Day.today) }
    var taken: Bool { log?.takenAt != nil }
    var skipped: Bool { log?.skipped == true }
    var isPast: Bool { minutesLate > 0 }
    /// How long ago it was due; negative while it's still to come.
    var minutesLate: Int {
        let parts = VeyaHealth.Day.calendar.dateComponents([.hour, .minute], from: .now)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0) - minute
    }
    /// "Due now" for the first hour, then "Late", as Today at a glance says it (a 9 AM dose read "Due now" at 11 PM).
    var dueLabel: String { minutesLate > 60 ? "Late" : (isPast ? "Due now" : "Next dose") }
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
    /// Taken or skipped; marking the current state again clears it. The dose's reminders go straight away
    /// (and come back if it's cleared).
    @MainActor
    static func mark(_ medication: Medication, slot: DoseSlotTime, taken: Bool, in context: ModelContext) {
        let today = Day.today
        medication.mark(slot, on: today, taken: taken, toggle: true, in: context)
        try? context.save()
        MedicationReminders.doseLogged(medication, slot: slot, on: today)
    }

    @MainActor
    static func logNow(_ medication: Medication, in context: ModelContext) {
        let parts = VeyaHealth.Day.calendar.dateComponents([.hour, .minute], from: .now)
        let log = DoseLog(day: Day.today, minute: (parts.hour ?? 0) * 60 + (parts.minute ?? 0), takenAt: .now, skipped: false)
        log.medication = medication
        context.insert(log)
        try? context.save()
    }
}

/// Today at a glance: a ring of doses taken against due, and the next dose with a
/// button to mark it taken (or "All done for today").
private struct TodayCard: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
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
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text("taken")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                .padding(.horizontal, 12)
            }
            .frame(width: 100, height: 100)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(taken) of \(due) doses taken today")

            VStack(alignment: .leading, spacing: 6) {
                if let next {
                    Text(next.dueLabel)
                        .font(Typography.eyebrow)
                        .eyebrowStyle()
                        .foregroundStyle(next.isPast ? Theme.Metric.orange : (photoTheme?.tone ?? Sky.medicines.eyebrow))
                    Text(next.medication.name)
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(MedicationText.time(next.minute)) · \(next.medication.doseText)" + (next.medication.food == .any ? "" : " · \(next.medication.food.title.lowercased())"))
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                    AsyncButton(label: "Mark taken", leadingSymbol: "checkmark", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false, compact: true) {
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
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Nice work. Logs count towards your streaks.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .adaptiveGlass(radius: 28)
        .sensoryFeedback(.success, trigger: taken)
    }
}

/// A dose today: the time, the medicine's colour, its name and dose, and a
/// check to mark it taken (tap again to undo). Skipped doses say so.
private struct DoseRow: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let slot: DoseSlot
    let onOpen: () -> Void
    let onMark: (Bool) -> Void

    var body: some View {
        let late = slot.isPast && !slot.taken && !slot.skipped
        HStack(spacing: 12) {
            Text(MedicationText.time(slot.minute))
                .font(Typography.caption)
                .foregroundStyle(late ? Theme.Metric.orange : (photoTheme?.soft ?? Theme.subtle))
                .frame(width: 64, alignment: .leading)
            Capsule()
                .fill(slot.tint.base)
                .frame(width: 4, height: 36)
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(slot.medication.name)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .strikethrough(slot.skipped)
                    Text(slot.skipped ? "Skipped" : (slot.medication.food == .any ? slot.medication.doseText : "\(slot.medication.doseText) · \(slot.medication.food.title.lowercased())"))
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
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
                    .foregroundStyle(slot.taken ? Theme.good : (late ? Theme.Metric.orange : (photoTheme?.cream ?? Theme.ink).opacity(0.35)))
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

/// An as-needed medicine: how many today (of its daily limit, when it has one), and a button to log one now.
/// At the limit the count turns orange and logging another asks first.
private struct AsNeededRow: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let medication: Medication
    let onOpen: () -> Void
    let onLog: () -> Void

    @State private var confirming = false

    var body: some View {
        let count = medication.takenCount(on: Day.today)
        let atLimit = medication.reachedMaximum(on: Day.today)
        let line = medication.maxPerDay > 0
            ? "\(medication.doseText) · \(count) of \(medication.maxPerDay) today" + (atLimit ? " · limit reached" : "")
            : (count == 0 ? "\(medication.doseText) · none today" : "\(medication.doseText) · \(count) today")
        HStack(spacing: 12) {
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(medication.name)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    Text(line)
                        .font(Typography.caption)
                        .foregroundStyle(atLimit ? Theme.Metric.orange : (photoTheme?.soft ?? Theme.subtle))
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { if atLimit { confirming = true } else { onLog() } } label: {
                Label("Log dose", systemImage: "plus")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background((photoTheme?.cream ?? Theme.ink).opacity(0.07), in: Capsule())
            }
            .buttonStyle(CardButtonStyle())
            .confirmationDialog("You've had \(medication.maxPerDay) today", isPresented: $confirming, titleVisibility: .visible) {
                Button("Log another anyway", action: onLog)
            } message: {
                Text("That's the most you set for a day. Check with your doctor or pharmacist before taking more.")
            }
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
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let medication: Medication
    let tint: DepthTint

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: medication.form.symbol)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .frame(width: 32, height: 32)
                    .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.55)), in: Circle())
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
            if medication.schedule != .asNeeded, medication.isDue(on: Day.today) {
                HStack(spacing: 5) {
                    ForEach(medication.dueSlots(on: Day.today), id: \.id) { slot in
                        let log = medication.log(for: slot, on: Day.today)
                        Image(systemName: log?.takenAt != nil ? "circle.fill" : (log?.skipped == true ? "xmark.circle" : "circle"))
                            .font(Typography.caption)
                    }
                }
                .accessibilityHidden(true)
                .padding(.bottom, 4)
            }
            Text(medication.todayStatus)
                .font(Typography.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .multilineTextAlignment(.leading)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 190, alignment: .topLeading)
        .adaptiveDepthCard(tint, radius: 24)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Log today's doses")
    }
}

/// One medicine in full: its card (form, name, dose, schedule, today's status),
/// today's doses to take or skip, the last 7 days, the details, reminders,
/// Care+'s take, and Stop taking (with a confirmation; the history stays). A stopped or finished medicine
/// offers Take it again and Delete for good.
private struct DoseLogSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let medication: Medication
    let tint: DepthTint
    let onStop: () -> Void
    let onDelete: () -> Void
    let onAskCare: (CareTopic) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false
    @State private var confirmingStop = false
    @State private var editingTimes = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .frame(width: 40, height: 40)
                            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    Spacer()
                }

                hero
                    .padding(.top, 18)

                // An allergy listed in the profile after it was added, or a medicine added on another phone.
                if let allergy = UserProfile.current.allergy(for: medication.name) {
                    AllergyWarning(allergy: allergy, medicine: medication.name)
                        .padding(.top, 12)
                }

                section("Today")
                todayCard

                if medication.schedule != .asNeeded {
                    section("Last 7 days")
                    WeekAdherence(medication: medication)
                }

                section("Details")
                details

                if medication.schedule != .asNeeded, medication.isActive {
                    remindersRow
                        .padding(.top, 12)
                    Button { editingTimes = true } label: {
                        Label("Change dose times", systemImage: "clock.arrow.circlepath")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .adaptiveGlass(radius: 22, shadow: false)
                    }
                    .buttonStyle(CardButtonStyle())
                    .padding(.top, 12)
                }

                CareTakeView(topic: .medicine(medication))
                    .padding(.top, 12)

                AsyncButton(label: "Ask Care+", leadingSymbol: "sparkles", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                    onAskCare(.medicine(medication))
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 22)

                if medication.isActive {
                    // Stopping keeps the history; deleting it is a second step, from Past medicines.
                    Button { confirmingStop = true } label: {
                        Label("Stop taking", systemImage: "archivebox")
                            .font(Typography.subtext)
                            .foregroundStyle(Theme.Metric.red)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                    .confirmationDialog("Stop taking \(medication.name)?", isPresented: $confirmingStop, titleVisibility: .visible) {
                        Button("Stop taking", role: .destructive, action: onStop)
                    } message: {
                        Text("Its reminders stop. Its dose history is kept under Past medicines, where you can also delete it for good.")
                    }
                } else {
                    AsyncButton(label: "Take it again", leadingSymbol: "arrow.uturn.backward", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                        await resume()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
                    Button { confirmingDelete = true } label: {
                        Label("Delete for good", systemImage: "trash")
                            .font(Typography.subtext)
                            .foregroundStyle(Theme.Metric.red)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                    .confirmationDialog("Delete \(medication.name) for good?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Delete it and its history", role: .destructive, action: onDelete)
                    } message: {
                        Text("Its dose history is deleted too, on every device. This can't be undone.")
                    }
                }
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 20)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .skyBackground(.medicines)
        .sheet(isPresented: $editingTimes) {
            EditDoseTimesView(medication: medication)
                .presentationDetents([.large])
                .photoSheet(photoTheme)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .environment(\.openCare, OpenCare { topic in onAskCare(topic) })
        .preferredColorScheme(photoTheme?.scheme ?? .light)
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
                    .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.55)), in: Circle())
                Text(medication.form.title)
                    .font(Typography.subtext)
                Spacer(minLength: 8)
                if medication.remindersOn {
                    Label("Reminders on", systemImage: "bell.fill")
                        .font(Typography.caption)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.45)), in: Capsule())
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
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            Text(medication.todayStatus)
                .font(Typography.caption)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.45)), in: Capsule())
                .padding(.top, 14)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveDepthCard(tint, radius: 28)
    }

    // MARK: Today

    @ViewBuilder
    private var todayCard: some View {
        if medication.schedule == .asNeeded {
            let taken = medication.logs(on: Day.today).compactMap(\.takenAt)
            VStack(alignment: .leading, spacing: 12) {
                if taken.isEmpty {
                    Text("None taken today.")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                } else {
                    ForEach(taken, id: \.self) { time in
                        Label("Taken at \(time.formatted(date: .omitted, time: .shortened))", systemImage: "checkmark.circle.fill")
                            .font(Typography.subtext)
                            .foregroundStyle(Theme.good)
                    }
                }
                if medication.isActive {
                    // At the daily limit it says so, and the button asks again in its words.
                    let atLimit = medication.reachedMaximum(on: Day.today)
                    if atLimit {
                        Label("That's the most you set for a day (\(medication.maxPerDay)). Check with your doctor or pharmacist before taking more.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(Typography.caption)
                            .foregroundStyle(Theme.Metric.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    AsyncButton(label: atLimit ? "Log another anyway" : "Log a dose now", leadingSymbol: "plus", tone: (photoTheme?.cream ?? Theme.ink), stretches: true,
                                instant: true, showsLine: false, compact: true) {
                        logNow()
                    }
                }
            }
            .padding(16)
            .adaptiveGlass(radius: 22, shadow: false)
        } else if medication.isDue(on: Day.today) {
            VStack(spacing: 0) {
                ForEach(Array(medication.dueSlots(on: Day.today).enumerated()), id: \.element.id) { index, slot in
                    if index > 0 { Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)) }
                    doseRow(slot)
                }
            }
            .padding(.horizontal, 16)
            .adaptiveGlass(radius: 22, shadow: false)
        } else {
            Text("No doses due today.")
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .adaptiveGlass(radius: 22, shadow: false)
        }
    }

    /// The time and its state, then Skip and Take; the chosen one fills (green
    /// for taken). Tapping the current state again clears it.
    private func doseRow(_ slot: DoseSlotTime) -> some View {
        let minute = slot.minute
        let log = medication.log(for: slot, on: Day.today)
        let taken = log?.takenAt != nil
        let skipped = log?.skipped == true
        let parts = VeyaHealth.Day.calendar.dateComponents([.hour, .minute], from: .now)
        let late = !taken && !skipped && (parts.hour ?? 0) * 60 + (parts.minute ?? 0) > minute
        let status = taken
            ? "Taken at \(log?.takenAt?.formatted(date: .omitted, time: .shortened) ?? "")"
            : (skipped ? "Skipped" : (late ? "Not logged yet" : "Coming up"))

        return HStack(spacing: 12) {
            Image(systemName: taken ? "checkmark.circle.fill" : (skipped ? "forward.end.circle.fill" : "clock"))
                .font(Typography.cardTitle)
                .foregroundStyle(taken ? Theme.good : (skipped ? (photoTheme?.soft ?? Theme.subtle) : (late ? Theme.Metric.orange : (photoTheme?.cream ?? Theme.ink).opacity(0.35))))
                .contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 2) {
                // The time stays whole on its line ("11:00 P" / "M" beside the buttons, 18 Dec).
                Text(MedicationText.time(minute))
                    .font(Typography.numeral(22))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(status)
                    .font(Typography.caption)
                    .foregroundStyle(late ? Theme.Metric.orange : (photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button { mark(slot, taken: false) } label: {
                Text(skipped ? "Skipped" : "Skip")
                    .font(Typography.caption)
                    .foregroundStyle(skipped ? (photoTheme?.deep ?? .white) : (photoTheme?.cream ?? Theme.ink))
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(skipped ? (photoTheme?.soft ?? Theme.subtle) : (photoTheme?.cream ?? Theme.ink).opacity(0.07), in: Capsule())
                    .fixedSize()
            }
            .buttonStyle(CardButtonStyle())
            Button { mark(slot, taken: true) } label: {
                Label(taken ? "Taken" : "Take", systemImage: "checkmark")
                    .font(Typography.caption)
                    .foregroundStyle(taken ? .white : (photoTheme?.deep ?? .white))
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(taken ? Theme.good : (photoTheme?.cream ?? Theme.ink), in: Capsule())
                    .fixedSize()
            }
            .buttonStyle(CardButtonStyle())
        }
        .padding(.vertical, 14)
        .sensoryFeedback(.success, trigger: taken)
    }

    // MARK: Details and reminders

    private var details: some View {
        let started = Day.local(medication.startDate)
        // The day of the course's last dose.
        let end = medication.courseLastDay.map { Day.local($0) }
        return VStack(spacing: 0) {
            fact("Form", medication.form.title)
            Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
            fact("Dose", medication.doseText)
            Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
            fact("When", medication.scheduleText)
            if medication.schedule == .asNeeded {
                Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                limitRow
            }
            if medication.form.asksAboutFood {
                Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                fact("Food", medication.food.title)
            }
            Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
            fact("Started", started.formatted(date: .abbreviated, time: .omitted))
            Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
            fact("Until", end.map { $0.formatted(date: .abbreviated, time: .omitted) + courseDaysNote } ?? "Ongoing")
        }
        .padding(.horizontal, 16)
        .adaptiveGlass(radius: 22, shadow: false)
    }

    /// " (5 days)": its course. After a break, the days still to take (" (3 days left)"), not the span with the
    /// break in it; nothing once none are left.
    private var courseDaysNote: String {
        guard !medication.pauses.isEmpty else { return " (\(medication.durationDays) days)" }
        let left = medication.courseDaysLeft() ?? 0
        return left == 0 ? "" : left == 1 ? " (1 day left)" : " (\(left) days left)"
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .frame(width: 60, alignment: .leading)
            Text(value)
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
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
                    .foregroundStyle(medication.remindersOn ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                    .frame(width: 36, height: 36)
                    .background((photoTheme?.cream ?? Theme.ink).opacity(0.06), in: Circle())
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reminders")
                        .font(Typography.subtext)
                    Text(medication.times.isEmpty ? "At each dose" : "At " + medication.times.map(MedicationText.time).joined(separator: ", "))
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Theme.good)
        .padding(16)
        .adaptiveGlass(radius: 22, shadow: false)
    }

    /// "Only when needed": the most a day, changed from a menu.
    private var limitRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("Limit")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .frame(width: 60, alignment: .leading)
            Menu {
                Picker("Most a day", selection: Binding(
                    get: { medication.maxPerDay },
                    set: { count in
                        medication.maxPerDay = count
                        try? context.save()
                    }
                )) {
                    ForEach(DoseLimit.choices, id: \.self) { count in
                        Text(DoseLimit.title(count)).tag(count)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(DoseLimit.title(medication.maxPerDay))
                        .font(Typography.subtext)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(Typography.caption)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            }
            .accessibilityLabel("Daily limit, \(DoseLimit.title(medication.maxPerDay))")
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
    }

    private func mark(_ slot: DoseSlotTime, taken: Bool) {
        DoseLogging.mark(medication, slot: slot, taken: taken, in: context)
    }

    private func logNow() {
        DoseLogging.logNow(medication, in: context)
    }

    /// Taking it again: back with the medicines being taken, with its reminders; a course carries on with the
    /// doses it had left (see `Medication.resume`).
    private func resume() async {
        medication.resume()
        try? context.save()
        if medication.remindersOn { _ = await MedicationReminders.requestPermission() }
        await MedicationReminders.refreshAll(in: context)
    }
}

/// The last 7 days as a column each: the weekday, a circle (green with a check
/// when every dose was taken, an orange arc when some were, a red ring when none,
/// faint when nothing was due; today dashed until logged), and "taken/due".
private struct WeekAdherence: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let medication: Medication

    private struct Day: Identifiable {
        let date: Date
        let due: Int
        let taken: Int
        var id: Date { date }
    }

    var body: some View {
        let calendar = VeyaHealth.Day.calendar
        let today = calendar.startOfDay(for: VeyaHealth.Day.now)
        let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }.map { day -> Day in
            let key = VeyaHealth.Day.key(of: day, calendar: calendar)
            let due = medication.dueTimes(on: key)
            let taken = due.filter { medication.log(at: $0, on: key)?.takenAt != nil }.count
            return Day(date: day, due: due.count, taken: taken)
        }
        let due = days.reduce(0) { $0 + $1.due }
        let taken = days.reduce(0) { $0 + $1.taken }

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(due == 0 ? "–" : "\(Int((Double(taken) / Double(due) * 100).rounded()))%")
                    .font(Typography.numeral(28))
                Text("of doses taken")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                Spacer()
                Text("\(taken) of \(due)")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            HStack(spacing: 0) {
                ForEach(days) { day in
                    let isToday = calendar.isDate(day.date, inSameDayAs: today)
                    VStack(spacing: 6) {
                        Text(day.date.formatted(.dateTime.weekday(.narrow)))
                            .font(Typography.caption)
                            .foregroundStyle(isToday ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                        circle(day, isToday: isToday)
                        Text(day.due == 0 ? " " : "\(day.taken)/\(day.due)")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.due == 0 ? "\(day.date.formatted(.dateTime.weekday(.wide))): nothing due" : "\(day.date.formatted(.dateTime.weekday(.wide))): \(day.taken) of \(day.due) taken")
                }
            }
        }
        .padding(16)
        .adaptiveGlass(radius: 22, shadow: false)
    }

    @ViewBuilder
    private func circle(_ day: Day, isToday: Bool) -> some View {
        if day.due == 0 {
            Circle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.06)).frame(width: 30, height: 30)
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
                .stroke(isToday ? (photoTheme?.cream ?? Theme.ink).opacity(0.25) : Theme.Metric.red.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: isToday ? [3, 3] : []))
                .frame(width: 28, height: 28)
                .frame(width: 30, height: 30)
        }
    }
}
