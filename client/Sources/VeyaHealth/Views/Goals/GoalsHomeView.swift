import Charts
import Inject
import SwiftData
import SwiftUI

/// Personal Goals and Checks, or Fitness Goals and Checks: the intro until anything
/// is set, then what's been set, grouped by area.
struct GoalsHomeView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var program: GoalProgram = .health
    var onStart: (GoalSetupMode) -> Void = { _ in }
    var onAdd: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \PersonalGoal.createdAt) private var allGoals: [PersonalGoal]

    private var goals: [PersonalGoal] { allGoals.filter { $0.area.program == program } }

    var body: some View {
        Group {
            if goals.isEmpty {
                GoalsIntroView(program: program, onStart: onStart)
            } else {
                list
            }
        }
        .enableInjection()
    }

    @State private var kind: GoalKind?
    @State private var area: TrackArea?
    @State private var opened: PersonalGoal?
    @Environment(\.openCare) private var openCare

    private var sky: Sky { program == .health ? .goals : .workouts }

    private var list: some View {
        let goalCount = goals.filter { $0.kind == .goal }.count
        let checkCount = goals.count - goalCount
        let currentKind = kind ?? (goalCount > 0 ? .goal : .check)
        let ofKind = goals.filter { $0.kind == currentKind }
        let usedAreas = program.areas.filter { a in ofKind.contains { $0.area == a } }
        let currentArea = area.flatMap { usedAreas.contains($0) ? $0 : nil }
        let shown = ofKind
            .filter { currentArea == nil || $0.area == currentArea }
            .sorted { (program.areas.firstIndex(of: $0.area) ?? 0, $0.createdAt) < (program.areas.firstIndex(of: $1.area) ?? 0, $1.createdAt) }

        return VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Back")
                Spacer()
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .frame(width: 44, height: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Add \(program.name)")
            }
            .foregroundStyle(photoTheme?.cream ?? Color.primary)
            .font(Typography.button)
            .buttonStyle(.plain)
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center, spacing: 0) {
                        VStack(alignment: .leading, spacing: 6) {
                            Eyebrow("\(Set(goals.map(\.area)).count) areas · \(goals.count) set", color: photoTheme?.tone ?? sky.eyebrow)
                            // Two lines on purpose, each kept whole (as Your Medications).
                            Text(program == .health ? "Personal Goals\nand Checks" : "Fitness Goals\nand Checks")
                                .font(Typography.heading)
                                .lineLimit(2)
                                .minimumScaleFactor(0.4)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                        }
                        Spacer(minLength: 0)
                        LottieArt("HighFive")
                            .frame(width: 112, height: 120)
                            .accessibilityHidden(true)
                    }

                    summary(goals: goalCount, checks: checkCount)
                        .padding(.top, 18)

                    SubTabs(
                        selection: Binding(get: { currentKind }, set: { kind = $0; area = nil }),
                        tabs: [
                            SubTab(value: GoalKind.goal, title: "Goals", count: goalCount),
                            SubTab(value: GoalKind.check, title: "Checks", count: checkCount),
                        ]
                    )
                    .padding(.top, 22)

                    if usedAreas.count > 1 {
                        areaChips(usedAreas, current: currentArea, in: ofKind)
                            .padding(.top, 12)
                    }

                    if shown.isEmpty {
                        Text(currentKind == .goal ? "No goals yet. Tap + to add some." : "No checks yet. Checks warn you when a number drifts. Tap + to add one.")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                            .adaptiveGlass(radius: 24, shadow: false)
                            .padding(.top, 14)
                    } else {
                        VStack(spacing: 10) {
                            ForEach(shown, id: \.persistentModelID) { goal in
                                Button { opened = goal } label: {
                                    GoalRow(goal: goal, tint: tint(for: goal.area))
                                }
                                .buttonStyle(CardButtonStyle())
                                .accessibilityHint("Opens this \(goal.kind.singular.lowercased())")
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            withAnimation { context.delete(goal) }
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                            }
                        }
                        .padding(.top, 14)
                    }
                }
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 32)
                .animation(.snappy, value: currentKind)
                .animation(.snappy, value: currentArea)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .skyBackground(sky)
        .sheet(item: $opened) { goal in
            GoalDetailSheet(
                goal: goal,
                tint: tint(for: goal.area),
                onDelete: {
                    opened = nil
                    withAnimation { context.delete(goal) }
                },
                onAskCare: { topic in
                    // Care+ opens on the main stack, so the sheet closes first.
                    opened = nil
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

    /// Each area keeps one colour everywhere on the list.
    private func tint(for area: TrackArea) -> DepthTint {
        Theme.Depth.palette[(program.areas.firstIndex(of: area) ?? 0) % Theme.Depth.palette.count]
    }

    private func summary(goals: Int, checks: Int) -> some View {
        let fromCare = self.goals.filter(\.isFromCare).count
        return HStack(spacing: 0) {
            stat("\(goals)", label: "Goals", symbol: "target")
            Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 40)
            stat("\(checks)", label: "Checks", symbol: "bell.fill")
            Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 40)
            stat("\(fromCare)", label: "From Care+", symbol: "sparkles")
        }
        .padding(.vertical, 16)
        .adaptiveGlass(radius: 24)
    }

    private func stat(_ value: String, label: String, symbol: String) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(Typography.caption)
                    .foregroundStyle(photoTheme?.cream ?? sky.eyebrow)
                Text(value)
                    .font(Typography.numeral(28))
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            }
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// All, then each area in use, with its icon and count: the ink-drop chips (`GlideChips`, Construct
    /// Design · tabs-glide), as on Lab Reports, Prescriptions and the Symptom Registry. The drop takes the
    /// area's colour; tapping the chosen area again goes back to All.
    private func areaChips(_ areas: [TrackArea], current: TrackArea?, in goals: [PersonalGoal]) -> some View {
        GlideChips(
            chips: [GlideChips.Chip(id: "all", title: "All", symbol: "square.stack.fill", count: goals.count, color: (photoTheme?.cream ?? Theme.ink))]
                + areas.map { item in
                    GlideChips.Chip(id: item.rawValue, title: item.title, symbol: item.symbol, count: goals.filter { $0.area == item }.count, color: tint(for: item).base)
                },
            selection: Binding(
                get: { current?.rawValue ?? "all" },
                set: { id in area = TrackArea(rawValue: id) }
            )
        )
    }
}

/// A goal or check in full: its area, the goal itself, the facts (kind, area,
/// when it was set, where it came from), the related Daily Metrics measure for
/// the last 7 days, Care+'s take, and delete.
private struct GoalDetailSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let goal: PersonalGoal
    let tint: DepthTint
    let onDelete: () -> Void
    let onAskCare: (CareTopic) -> Void

    @Environment(\.dismiss) private var dismiss

    /// The daily measure this area is about, if Daily Metrics has one.
    private var metric: ProfileMetric? {
        switch goal.area {
        case .sleep, .fatigue: .sleep
        case .restingHeartRate, .endurance: .heart
        case .fatLoss, .weightGain, .bodyRecomposition, .leanBulking, .cardio: .steps
        case .medicationTiming, .symptoms, .labs, .mind, .womensHealth, .mensHealth: nil
        }
    }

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

                // The goal on its area's colour.
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        Image(systemName: goal.area.symbol)
                            .font(Typography.subtext)
                            .foregroundStyle(photoTheme == nil ? (photoTheme?.cream ?? Theme.ink) : tint.light)
                            .frame(width: 40, height: 40)
                            .background((photoTheme == nil ? Color.white.opacity(0.55) : tint.light.opacity(0.16)), in: Circle())
                        Text(goal.area.heading)
                            .font(Typography.subtext)
                            .foregroundStyle(photoTheme == nil ? (photoTheme?.cream ?? Theme.ink) : tint.light)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Label(goal.kind.singular, systemImage: goal.kind == .check ? "bell.fill" : "target")
                            .font(Typography.caption)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.45)), in: Capsule())
                            .fixedSize()
                    }
                    Text(goal.text)
                        .font(Typography.cardTitle)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .adaptiveDepthCard(tint, radius: 28)
                .padding(.top, 18)

                if goal.kind == .check {
                    CheckStatusView(goal: goal, full: true)
                        .padding(.top, 12)
                }

                facts
                    .padding(.top, 12)

                if let checkIn = goal.checkIn {
                    ChartCard(title: "Your check-ins, last 7 days", trailing: "From Today on Home") {
                        CheckInWeek(goal: goal, checkIn: checkIn, color: tint.base)
                    }
                    .padding(.top, 12)
                } else if let metric {
                    ChartCard(title: "\(metric.title), last 7 days", trailing: "Sample data") {
                        WeekChart(metric: metric, color: tint.base)
                    }
                    .padding(.top, 12)
                }

                CareTakeView(topic: .goal(goal))
                    .padding(.top, 12)

                AsyncButton(label: "Ask Care+", leadingSymbol: "sparkles", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
                    onAskCare(.goal(goal))
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 22)

                Button(role: .destructive, action: onDelete) {
                    Label("Delete \(goal.kind.singular.lowercased())", systemImage: "trash")
                        .font(Typography.subtext)
                        .foregroundStyle(Theme.Metric.red)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 20)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .skyBackground(goal.area.program == .health ? .goals : .workouts)
        .environment(\.openCare, OpenCare { topic in onAskCare(topic) })
        .preferredColorScheme(photoTheme?.scheme ?? .light)
    }

    private var facts: some View {
        VStack(spacing: 0) {
            fact("Type", goal.kind == .check ? "Check: warns you when something drifts" : "Goal: what you aim for")
            Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
            fact("Area", goal.area.title)
            Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
            fact("Set", goal.createdAt.formatted(date: .abbreviated, time: .omitted))
            Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
            fact("From", goal.isFromCare ? "Care+ suggestion" : "You")
            if !goal.reason.isEmpty {
                Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                fact("Why", goal.reason)
            }
        }
        .padding(.horizontal, 16)
        .adaptiveGlass(radius: 22, shadow: false)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .frame(width: 52, alignment: .leading)
            Text(value)
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

/// The last 7 days of a Daily Metrics measure, today in full colour.
/// The last 7 days of check-ins on a goal: a rating's number in a circle
/// filled by how high it was, or a tick for done and a dash for not today;
/// an empty ring for a day without one.
private struct CheckInWeek: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let goal: PersonalGoal
    let checkIn: GoalCheckIn
    let color: Color

    var body: some View {
        let calendar = VeyaHealth.Day.calendar
        let today = calendar.startOfDay(for: Day.now)
        let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
        let logs = days.map { goal.log(on: Day.key(of: $0, calendar: calendar)) }
        let logged = logs.compactMap { $0 }

        VStack(alignment: .leading, spacing: 12) {
            Text(headline(logged))
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            HStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    VStack(spacing: 6) {
                        mark(logs[index])
                            .frame(width: 34, height: 34)
                        Text(day.formatted(.dateTime.weekday(.narrow)))
                            .font(Typography.caption)
                            .foregroundStyle(calendar.isDateInToday(day) ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(headline(logged))
    }

    private func headline(_ logged: [GoalLog]) -> String {
        guard !logged.isEmpty else { return "No check-ins yet. They show up on Home under Today." }
        switch checkIn {
        case .rating:
            let mean = logged.map(\.value).reduce(0, +) / Double(logged.count)
            return "Average \(mean.formatted(.number.precision(.fractionLength(0...1)))) of 5 over \(logged.count) day\(logged.count == 1 ? "" : "s")"
        case .done:
            let done = logged.filter { $0.value >= 1 }.count
            return "Done on \(done) of the last 7 days"
        }
    }

    @ViewBuilder
    private func mark(_ log: GoalLog?) -> some View {
        if let log {
            switch checkIn {
            case .rating:
                Text("\(Int(log.value))")
                    .font(Typography.subtext)
                    .foregroundStyle(log.value >= 3 ? Color.white : color)
                    .frame(width: 34, height: 34)
                    .background(color.opacity(0.25 + log.value * 0.15), in: Circle())
            case .done:
                Image(systemName: log.value >= 1 ? "checkmark" : "minus")
                    .font(Typography.caption)
                    .fontWeight(.bold)
                    .foregroundStyle(log.value >= 1 ? Color.white : (photoTheme?.soft ?? Theme.subtle))
                    .frame(width: 34, height: 34)
                    .background(log.value >= 1 ? color : (photoTheme?.cream ?? Theme.ink).opacity(0.06), in: Circle())
            }
        } else {
            Circle()
                .strokeBorder((photoTheme?.cream ?? Theme.ink).opacity(0.12), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
        }
    }
}

private struct WeekChart: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let metric: ProfileMetric
    let color: Color

    private struct Day: Identifiable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    private func format(_ value: Double) -> String {
        switch metric {
        case .sleep: HealthProfileEngine.hours(value)
        case .steps: Int(value).formatted()
        case .heart: "\(Int(value.rounded())) bpm"
        }
    }

    var body: some View {
        let calendar = VeyaHealth.Day.calendar
        let today = calendar.startOfDay(for: .now)
        let days = (0..<7).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }
            .map { Day(date: $0, value: metric.value(on: $0)) }
        let average = days.map(\.value).reduce(0, +) / Double(max(days.count, 1))

        VStack(alignment: .leading, spacing: 10) {
            Text("Average \(format(average))")
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            Chart(days) { day in
                BarMark(x: .value("Day", day.date, unit: .day), y: .value(metric.title, day.value), width: .ratio(0.55))
                    .foregroundStyle(calendar.isDateInToday(day.date) ? color : color.opacity(0.4))
                    .cornerRadius(5)
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) { _ in
                    AxisValueLabel(format: .dateTime.weekday(.narrow))
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            .frame(height: 110)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(metric.title) over the last 7 days, average \(format(average))")
        }
    }
}

/// One goal or check on the list: a depth card in its area's colour with the
/// area's icon and name, the goal in `button`, and where it came from.
private struct GoalRow: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let goal: PersonalGoal
    let tint: DepthTint

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: goal.area.symbol)
                    .font(Typography.caption)
                    .foregroundStyle(photoTheme == nil ? (photoTheme?.cream ?? Theme.ink) : tint.light)
                    .frame(width: 30, height: 30)
                    .background((photoTheme == nil ? Color.white.opacity(0.55) : tint.light.opacity(0.16)), in: Circle())
                Text(goal.area.heading)
                    .font(Typography.caption)
                    .foregroundStyle(photoTheme == nil ? (photoTheme?.cream ?? Theme.ink) : tint.light)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if goal.kind == .check {
                    Label("Check", systemImage: "bell.fill")
                        .font(Typography.caption)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.45)), in: Capsule())
                        .fixedSize()
                }
            }
            Text(goal.text)
                .font(Typography.button)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if goal.isFromCare {
                Label("Suggested by Care+", systemImage: "sparkles")
                    .font(Typography.caption)
                    .opacity(0.8)
            }
            if goal.kind == .check {
                CheckStatusView(goal: goal)
            }
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveDepthCard(tint, radius: 24)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Areas

extension TrackArea {
    var symbol: String {
        switch self {
        case .sleep: "bed.double.fill"
        case .fatigue: "battery.25percent"
        case .restingHeartRate: "heart.fill"
        case .medicationTiming: "pills.fill"
        case .symptoms: "note.text"
        case .labs: "testtube.2"
        case .mind: "leaf.fill"
        case .womensHealth: "heart.circle.fill"
        case .mensHealth: "figure.stand"
        case .fatLoss: "flame.fill"
        case .weightGain: "scalemass.fill"
        case .bodyRecomposition: "arrow.triangle.2.circlepath"
        case .leanBulking: "dumbbell.fill"
        case .endurance: "figure.run"
        case .cardio: "figure.mixed.cardio"
        }
    }

    /// One line under the title in the area picker.
    var blurb: String {
        switch self {
        case .sleep: "Hours, bedtime and time in bed"
        case .fatigue: "Energy, tired days and naps"
        case .restingHeartRate: "Your heart at rest"
        case .medicationTiming: "Doses on time"
        case .symptoms: "Symptom-free days and notes"
        case .labs: "HbA1c, LDL and Vitamin D"
        case .mind: "Mood, anxiety, calm and connection"
        case .womensHealth: "Cycle, pelvic floor, iron and screenings"
        case .mensHealth: "Blood pressure, waist, prostate, mood and screenings"
        case .fatLoss: "Workouts, steps and active energy"
        case .weightGain: "Strength, protein and weight"
        case .bodyRecomposition: "Lose fat, keep muscle"
        case .leanBulking: "Build muscle steadily"
        case .endurance: "Longer sessions, calmer heart"
        case .cardio: "Weekly cardio and zone 2"
        }
    }
}

/// "Set Personal Goals and Checks" / "Set Fitness Goals and Checks": the high-five,
/// Care+ Setting and Manual Setting.
struct GoalsIntroView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var program: GoalProgram = .health
    var onStart: (GoalSetupMode) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")

            let sky: Sky = program == .health ? .goals : .workouts
            EmptyStateView(
                heading: program.introTitle,
                art: "HighFive",
                artHeight: 170,
                tint: photoTheme?.cream ?? sky.eyebrow,
                // Also opened from + on the list, so it doesn't say "none yet".
                eyebrow: program == .health ? "Goals and checks" : "Fitness goals and checks",
                title: program == .health ? "Let Care+ suggest goals, or pick your own" : "Let Care+ suggest fitness goals, or pick your own",
                message: program == .health
                    ? "Goals are what you aim for. Checks warn you when something drifts."
                    : "Goals are what you aim for, like weekly cardio minutes. Checks warn you when something drifts.",
                benefits: [
                    EmptyStateBenefit(symbol: "sparkles", title: "Care+ Setting", detail: "Suggestions from your notes and reports"),
                    EmptyStateBenefit(symbol: "slider.horizontal.3", title: "Manual Setting", detail: "Build your own, step by step"),
                    EmptyStateBenefit(symbol: "bell.fill", title: "Checks", detail: "A nudge when a number drifts"),
                ],
                actionTitle: "Care+ Setting",
                actionSymbol: "sparkles",
                action: { onStart(.care) },
                secondaryTitle: "Manual Setting",
                secondaryAction: { onStart(.manual) },
                margin: 0
            )
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .padding(.horizontal, ScreenLayout.margin)
        .skyBackground(program == .health ? .goals : .workouts)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
    }
}
