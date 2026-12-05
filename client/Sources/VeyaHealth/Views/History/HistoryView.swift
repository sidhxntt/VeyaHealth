import Charts
import Inject
import SwiftData
import SwiftUI

/// History and reports, from My Health: the daily Health Profile score over
/// 7, 30 or 90 days, and weekly or monthly reports across the whole app, each
/// exportable as a PDF for a doctor visit. See DESIGN.md › History and reports.
struct HistoryView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    enum Tab: Hashable { case score, reports }
    enum Span: Int, CaseIterable, Hashable { case week = 7, month = 30, quarter = 90 }

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \ScoreSnapshot.day) private var snapshots: [ScoreSnapshot]
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query(sort: \MedicalDocument.createdAt) private var documents: [MedicalDocument]
    @Query(sort: \Medication.createdAt) private var medications: [Medication]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @Query private var challenges: [PersonalChallenge]
    @Query(sort: \PersonalGoal.createdAt) private var goals: [PersonalGoal]
    @Query private var doseLogs: [DoseLog]
    @Query private var goalLogs: [GoalLog]
    @Query private var workoutLogs: [WorkoutLog]
    @Query private var challengeLogs: [ChallengeLog]

    @State private var tab: Tab = .score
    @State private var range: Span = .month
    @State private var length: ReportPeriod.Length = .week
    @State private var period = ReportPeriod.current(.week)
    @State private var pdf: URL?
    /// The PDF just made, shown once the button has said "PDF ready".
    @State private var made: URL?
    @State private var selected: Date?

    private let accent = Theme.Card.myHealth

    var body: some View {
        let _ = (doseLogs.count, goalLogs.count, workoutLogs.count, challengeLogs.count)
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
                ScoreAvatar()
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("History", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow))
                    Text("History and reports")
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)

                    SubTabs(selection: $tab, tabs: [
                        SubTab(value: .score, title: "Score trend"),
                        SubTab(value: .reports, title: "Reports"),
                    ])
                    .padding(.top, 20)

                    Group {
                        switch tab {
                        case .score: scoreTab
                        case .reports: reportsTab
                        }
                    }
                    .padding(.top, 16)
                    .transition(.opacity)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 36)
                .animation(.snappy, value: tab)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.myHealth)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme == nil ? .light : .dark)
        .task { ScoreHistory.update(in: context) }
        .onChange(of: length) { _, new in period = ReportPeriod.current(new) }
        .onChange(of: period) { _, _ in pdf = nil }
        .enableInjection()
    }

    // MARK: Score

    private var shown: [ScoreSnapshot] {
        guard let first = Calendar.current.date(byAdding: .day, value: -(range.rawValue - 1), to: Calendar.current.startOfDay(for: .now)) else { return snapshots }
        return snapshots.filter { $0.day >= first }
    }

    private var scoreTab: some View {
        let list = shown
        let latest = list.last
        let first = list.first
        let change = (latest?.score ?? 0) - (first?.score ?? 0)
        let best = list.max { $0.score < $1.score }
        let low = list.min { $0.score < $1.score }
        let average = list.isEmpty ? 0 : Double(list.map(\.score).reduce(0, +)) / Double(list.count)
        let pick = selected.flatMap { day in list.first { $0.day == Day.key(for: day) } }
        // The chart's floor and ceiling: the area fills down to the floor, not to 0.
        let floor = max(0, (low?.score ?? 50) - 10)
        let ceiling = min(100, (best?.score ?? 90) + 8)

        return VStack(alignment: .leading, spacing: 14) {
            // The ink-drop chips (`GlidePicker`), as on Lab Reports and Prescriptions.
            GlidePicker(Span.allCases, selected: range) { option in
                if let option { range = option }
            } chip: { option in
                .plain(option == .week ? "7 days" : option == .month ? "30 days" : "90 days", color: (photoTheme?.cream ?? Theme.ink))
            }

            // The chart.
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(pick?.score ?? latest?.score ?? 0)")
                        .font(Typography.numeral(44))
                        .contentTransition(.numericText())
                    VStack(alignment: .leading, spacing: 0) {
                        Text(pick?.band ?? latest?.band ?? "")
                            .font(Typography.subtext)
                            .foregroundStyle(color(for: pick?.score ?? latest?.score ?? 70))
                        Text(pick.map { $0.day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)) } ?? "Today")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    }
                    Spacer()
                    if list.count > 1, pick == nil {
                        Label("\(change >= 0 ? "+" : "−")\(abs(change))", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(Typography.caption)
                            .foregroundStyle(change >= 0 ? Theme.good : Theme.Metric.orange)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background((change >= 0 ? Theme.good : Theme.Metric.orange).opacity(0.12), in: Capsule())
                    }
                }

                Chart {
                    ForEach(list) { snapshot in
                        AreaMark(x: .value("Day", snapshot.day, unit: .day), yStart: .value("Floor", floor), yEnd: .value("Score", snapshot.score))
                            .foregroundStyle(LinearGradient(colors: [accent.opacity(0.35), accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.catmullRom)
                        LineMark(x: .value("Day", snapshot.day, unit: .day), y: .value("Score", snapshot.score))
                            .foregroundStyle((photoTheme?.tone ?? Sky.myHealth.eyebrow))
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                            .interpolationMethod(.catmullRom)
                    }
                    RuleMark(y: .value("Average", average))
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.5))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    if let pick {
                        RuleMark(x: .value("Day", pick.day, unit: .day))
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink).opacity(0.25))
                        PointMark(x: .value("Day", pick.day, unit: .day), y: .value("Score", pick.score))
                            .foregroundStyle((photoTheme?.tone ?? Sky.myHealth.eyebrow))
                            .symbolSize(90)
                    } else if let latest {
                        PointMark(x: .value("Day", latest.day, unit: .day), y: .value("Score", latest.score))
                            .foregroundStyle((photoTheme?.tone ?? Sky.myHealth.eyebrow))
                            .symbolSize(70)
                    }
                }
                .chartYScale(domain: floor...ceiling)
                .chartPlotStyle { plot in plot.clipped() }
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)).font(Typography.caption) } }
                .chartXSelection(value: $selected)
                .frame(height: 220)
                .animation(.snappy, value: range)

                // The average's key, outside the plot so it never sits on the line.
                HStack(spacing: 8) {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 1))
                        path.addLine(to: CGPoint(x: 18, y: 1))
                    }
                    .stroke((photoTheme?.soft ?? Theme.subtle).opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .frame(width: 18, height: 2)
                    Text("Average \(Int(average.rounded())) · drag across the chart to see a day")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            .padding(18)
            .adaptiveGlass(radius: 28)

            // Stats.
            HStack(spacing: 0) {
                stat("\(Int(average.rounded()))", label: "Average")
                divider
                stat(best.map { "\($0.score)" } ?? "–", label: best.map { "Best · \($0.day.formatted(.dateTime.day().month(.abbreviated)))" } ?? "Best")
                divider
                stat(low.map { "\($0.score)" } ?? "–", label: low.map { "Lowest · \($0.day.formatted(.dateTime.day().month(.abbreviated)))" } ?? "Lowest")
            }
            .padding(.vertical, 14)
            .adaptiveGlass(radius: 22, shadow: false)

            // Sources over time.
            VStack(alignment: .leading, spacing: 10) {
                Text("How each source moved")
                    .font(Typography.button)
                Chart {
                    ForEach(list) { snapshot in
                        ForEach(HealthSource.allCases) { source in
                            LineMark(x: .value("Day", snapshot.day, unit: .day), y: .value("Standing", value(of: source, in: snapshot) * 100))
                                .foregroundStyle(by: .value("Source", source.short))
                                .interpolationMethod(.catmullRom)
                        }
                    }
                }
                .chartForegroundStyleScale(domain: HealthSource.allCases.map(\.short), range: HealthSource.allCases.map(\.color))
                .chartYAxis { AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)).font(Typography.caption) } }
                .frame(height: 160)
            }
            .padding(18)
            .adaptiveGlass(radius: 24, shadow: false)

            // Days in each band.
            let bands = Dictionary(grouping: list, by: \.band).mapValues(\.count)
            HStack(spacing: 8) {
                ForEach(["Excellent", "Good", "Fair", "Needs attention"], id: \.self) { band in
                    VStack(spacing: 2) {
                        Text("\(bands[band] ?? 0)")
                            .font(Typography.numeral(22))
                        Text(band)
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.6)), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }

            Text("Each past day is scored from the records you had by then. \(MetricsData.shared.isReal ? "Sleep, steps and heart rate come from Apple Health." : "Sleep, steps and heart rate count only once Apple Health is connected in Daily Metrics.")")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func value(of source: HealthSource, in snapshot: ScoreSnapshot) -> Double {
        switch source {
        case .metrics: snapshot.metrics
        case .labs: snapshot.labs
        case .prescriptions: snapshot.prescriptions
        case .symptoms: snapshot.symptoms
        }
    }

    private func color(for score: Int) -> Color { Theme.scoreColor(score) }

    private var divider: some View {
        Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 36)
    }

    private func stat(_ value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(Typography.numeral(24))
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Reports

    private var report: PeriodReport {
        let women = UserProfile.current.womensHealthEnabled
        return PeriodReport(
            period: period, snapshots: snapshots, notes: notes, documents: documents, medications: medications, plan: plans.first, challenges: challenges, goals: goals,
            cycleDays: women ? CycleCache.days : [],
            cycleStarts: women ? CycleCache.summary.starts : [],
            mensEntries: UserProfile.current.mensHealthEnabled ? MensCache.entries : [],
            mindEntries: MindCache.entries
        )
    }

    private var reportsTab: some View {
        let report = report
        return VStack(alignment: .leading, spacing: 14) {
            SubTabs(selection: $length, tabs: [
                SubTab(value: .week, title: "Weekly"),
                SubTab(value: .month, title: "Monthly"),
            ])

            HStack {
                arrow("chevron.left", label: "Previous") { period = period.shifted(-1) }
                Spacer()
                VStack(spacing: 2) {
                    Text(period.title)
                        .font(Typography.button)
                        .contentTransition(.opacity)
                    Text(period.isCurrent ? "So far · \(report.dayCount) day\(report.dayCount == 1 ? "" : "s")" : "\(report.dayCount) days")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                Spacer()
                arrow("chevron.right", label: "Next") { period = period.shifted(1) }
                    .disabled(period.isCurrent)
                    .opacity(period.isCurrent ? 0.3 : 1)
            }

            ReportSummary(report: report)

            pdfButton(report)
        }
        .animation(.snappy, value: period)
    }

    private func arrow(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.subtext)
                .fontWeight(.semibold)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .frame(width: 44, height: 44)
                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: Circle())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func pdfButton(_ report: PeriodReport) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let pdf {
                // A ShareLink can't be the async button, so it wears its idle face.
                ShareLink(item: pdf) {
                    Label("Share the PDF", systemImage: "square.and.arrow.up")
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.deep ?? .white))
                        .padding(.horizontal, 30)
                        .frame(height: 56)
                        .background((photoTheme?.cream ?? Theme.ink), in: Capsule())
                        .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.45), radius: 13, y: 12)
                }
                .buttonStyle(CardButtonStyle())
                .frame(maxWidth: .infinity)
                Text("Ready: \(pdf.lastPathComponent). Send it to your doctor, print it or save it to Files.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // Makes the PDF behind the ring, shows "PDF ready", then swaps in Share.
                AsyncButton(
                    label: "Export PDF for your doctor",
                    leadingSymbol: "doc.richtext.fill",
                    tone: (photoTheme?.cream ?? Theme.ink),
                    savingLine: "Making the PDF…",
                    savedLabel: "PDF ready",
                    savedLine: "Two pages, ready to share",
                    action: {
                        guard let file = DoctorReport.make(report: report, snapshots: snapshots, notes: notes, documents: documents, medications: medications) else {
                            throw ReportFailure()
                        }
                        made = file
                    },
                    onSaved: { pdf = made }
                )
                .frame(maxWidth: .infinity)
                Text("Two pages: who you are, current medicines, allergies and conditions, this \(period.length == .week ? "week" : "month") at a glance, your score trend, latest lab results and symptoms.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 6)
    }
}

/// A period's report as glass sections.
/// The export button's reason when the PDF couldn't be made.
private struct ReportFailure: LocalizedError {
    var errorDescription: String? { "Couldn't make the PDF. Try again." }
}

private struct ReportSummary: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let report: PeriodReport

    var body: some View {
        VStack(spacing: 12) {
            section("Health score", symbol: "gauge.with.dots.needle.67percent", tint: Theme.Card.myHealth) {
                if let average = report.averageScore {
                    line("Average", "\(average)")
                    if let change = report.scoreChange { line("Change", "\(change >= 0 ? "+" : "−")\(abs(change)) over the \(report.period.length.rawValue)") }
                    if let best = report.scores.max(by: { $0.score < $1.score }) { line("Best day", "\(best.score) on \(best.day.formatted(.dateTime.weekday(.abbreviated).day()))") }
                } else {
                    empty("No scores saved for this period.")
                }
            }
            section("Medicines", symbol: "pills.fill", tint: Theme.Card.medicines) {
                if report.adherence.isEmpty {
                    empty("No doses were due.")
                } else {
                    line("Taken", "\(report.dosesTaken) of \(report.dosesDue) · \(percent(report.dosesTaken, report.dosesDue))")
                    ForEach(report.adherence) { item in
                        line(item.name, "\(item.taken)/\(item.due)", sub: true)
                    }
                }
            }
            section("Workouts", symbol: "dumbbell.fill", tint: Theme.Card.symptoms) {
                if report.workoutsPlanned == 0 && report.workoutsDone == 0 {
                    empty("No workout plan for these days.")
                } else {
                    line("Done", "\(report.workoutsDone) of \(report.workoutsPlanned) planned")
                }
            }
            section("Challenges", symbol: "flame.fill", tint: ChallengeStyle.accent(0)) {
                if report.challenges.isEmpty {
                    empty("Nothing logged.")
                } else {
                    ForEach(report.challenges) { item in
                        line(item.title, "\(item.kept) of \(item.logged) days kept")
                    }
                }
            }
            section("Goals and checks", symbol: "target", tint: Theme.Card.prescriptions) {
                if report.checkIns.isEmpty && report.checks.isEmpty {
                    empty("No check-ins, and no check went off.")
                }
                ForEach(report.checkIns) { item in
                    line(item.text, "\(item.count) check-in\(item.count == 1 ? "" : "s") · \(item.summary)")
                }
                ForEach(report.checks) { item in
                    line(item.text, "went off on \(item.days) day\(item.days == 1 ? "" : "s")", alert: true)
                }
            }
            section("Symptoms", symbol: "note.text", tint: Theme.Card.symptoms) {
                line("Notes", "\(report.notes.count) · \(report.symptomFreeDays) symptom-free day\(report.symptomFreeDays == 1 ? "" : "s")")
                ForEach(Array(report.byCategory.prefix(4).enumerated()), id: \.offset) { _, pair in
                    line(pair.0.title, "\(pair.1)", sub: true)
                }
            }
            if let cycle = report.cycle {
                section("Cycle", symbol: "circle.dashed", tint: CyclePhase.menstrual.color) {
                    if !cycle.starts.isEmpty {
                        line("Period started", cycle.starts.map { $0.formatted(.dateTime.day().month(.abbreviated)) }.joined(separator: ", "))
                    }
                    line("Period days", "\(cycle.periodDays)\(cycle.heavyDays > 0 ? " · \(cycle.heavyDays) heavy" : "")", alert: cycle.heavyDays > 3)
                    line("Days logged", "\(cycle.loggedDays) of \(report.dayCount)")
                    ForEach(Array(cycle.symptoms.enumerated()), id: \.offset) { _, pair in
                        line(pair.0.title, "\(pair.1) day\(pair.1 == 1 ? "" : "s")", sub: true)
                    }
                }
            }
            if let mind = report.mind {
                section("Mind", symbol: "leaf.fill", tint: MindStyle.accent) {
                    if let average = mind.average {
                        line("Mood", "\(MindStyle.words[min(max(Int(average.rounded()) - 1, 0), 4)].lowercased()) on average · \(mind.moodDays) day\(mind.moodDays == 1 ? "" : "s") logged")
                    }
                    if mind.lowDays > 0 { line("Low days", "\(mind.lowDays)", sub: true, alert: mind.lowDays >= 3) }
                    if !mind.tags.isEmpty { line("Often", mind.tags.joined(separator: ", ").lowercased(), sub: true) }
                    ForEach(Array(mind.checks.enumerated()), id: \.offset) { _, check in
                        line("\(check.name) check", "\(check.score) of \(check.max) · \(check.band.lowercased())", alert: check.band != "Minimal" && check.band != "Unlikely" && check.band != "Few signs")
                    }
                    if mind.journal > 0 { line("Thought checks", "\(mind.journal)") }
                    if mind.gratitude > 0 { line("Three good things", "\(mind.gratitude) day\(mind.gratitude == 1 ? "" : "s")") }
                    if mind.boosters > 0 { line("Mood boosters done", "\(mind.boosters)") }
                }
            }
            if let men = report.men {
                section("Men's health", symbol: "figure.stand", tint: MenStyle.accent) {
                    if let average = men.average {
                        line("Blood pressure", "\(average.systolic)/\(average.diastolic) average · \(men.readings) reading\(men.readings == 1 ? "" : "s")", alert: men.high > 0)
                        if men.high > 0 { line("High readings", "\(men.high)", sub: true, alert: true) }
                    }
                    if let waist = men.waist { line("Waist", "\(Int(waist)) cm", alert: waist >= 102) }
                    if let mood = men.mood { line("Mood check-in", mood >= 3 ? "worth a talk" : "coping", alert: mood >= 3) }
                    if let prostate = men.prostate { line("Prostate score", "\(prostate) of 35 · \(MensQuestions.prostateBand(prostate).title.lowercased())", alert: prostate >= 8) }
                }
            }
            section("Records", symbol: "doc.text.fill", tint: Theme.Card.labs) {
                if report.reports.isEmpty && report.started.isEmpty && report.doseChanges.isEmpty {
                    empty("No new reports or prescriptions.")
                }
                ForEach(report.reports) { item in
                    line(item.title, item.flagged.isEmpty ? "all in range" : item.flagged.joined(separator: ", "), alert: !item.flagged.isEmpty)
                }
                ForEach(Array(report.started.enumerated()), id: \.offset) { _, item in
                    line("Started \(item.name)", item.date.formatted(.dateTime.day().month(.abbreviated)))
                }
                ForEach(report.doseChanges) { change in
                    line("\(change.medicine) dose", "\(change.from.strength) → \(change.to.strength)")
                }
            }
            section(MetricsData.shared.isReal ? "Body (Apple Health)" : "Body (sample data, not yours)", symbol: "waveform.path.ecg", tint: Theme.Card.metrics) {
                line("Sleep", "\(HealthProfileEngine.hours(report.sleep)) a night")
                line("Steps", "\(Int(report.steps).formatted()) a day")
                line("Resting heart rate", "\(Int(report.heart.rounded())) bpm")
            }
        }
    }

    private func percent(_ part: Int, _ whole: Int) -> String { whole == 0 ? "–" : "\(Int((Double(part) / Double(whole) * 100).rounded()))%" }

    private func section<Content: View>(_ title: String, symbol: String, tint: Color, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(Typography.caption)
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(tint, in: Circle())
                Text(title)
                    .font(Typography.button)
                    .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 22, shadow: false)
    }

    private func line(_ title: String, _ value: String, sub: Bool = false, alert: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .font(sub ? Typography.caption : Typography.subtext)
                .foregroundStyle(sub ? (photoTheme?.soft ?? Theme.subtle) : (photoTheme?.cream ?? Theme.ink))
                .padding(.leading, sub ? 12 : 0)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value)
                .font(Typography.caption)
                .foregroundStyle(alert ? Theme.Metric.red : (photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func empty(_ text: String) -> some View {
        Text(text)
            .font(Typography.caption)
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            .fixedSize(horizontal: false, vertical: true)
    }
}
