import Charts
import SwiftUI

/// The PDF for a doctor visit: two A4 pages drawn with SwiftUI and written to a
/// temporary file for the share sheet. Page 1: who you are, allergies,
/// conditions, current medicines, the period at a glance and the score trend.
/// Page 2: latest lab results (out of range first), symptom notes, what the
/// Health Profile is watching. See DESIGN.md › History and reports.
@MainActor
enum DoctorReport {
    static let page = CGSize(width: 595, height: 842)

    static func make(report: PeriodReport, snapshots: [ScoreSnapshot], notes: [SymptomNote], documents: [MedicalDocument], medications: [Medication]) -> URL? {
        let person = UserProfile.current
        let profile = CrossProfile.build(notes: notes, documents: documents)
        let name = person.name.trimmingCharacters(in: .whitespaces).isEmpty ? "Patient" : person.name
        let file = "Veya Health \(name) \(report.period.title).pdf".replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(file)

        var box = CGRect(origin: .zero, size: page)
        guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return nil }
        let pages: [AnyView] = [
            AnyView(PageOne(person: person, report: report, snapshots: snapshots, medications: medications, documents: documents, profile: profile)),
            AnyView(PageTwo(person: person, report: report, documents: documents, profile: profile)),
        ]
        for (index, content) in pages.enumerated() {
            let renderer = ImageRenderer(content: content
                .overlay(alignment: .bottom) { footer(index + 1, of: pages.count, name: name) }
                .frame(width: page.width, height: page.height)
                .background(Color.white)
                .environment(\.colorScheme, .light))
            renderer.render { _, draw in
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
            }
        }
        pdf.closePDF()
        return url
    }

    private static func footer(_ number: Int, of total: Int, name: String) -> some View {
        HStack {
            Text("\(name) · made with Veya Health on \(Date.now.formatted(date: .abbreviated, time: .shortened)). General information, not a diagnosis.")
            Spacer()
            Text("Page \(number) of \(total)")
        }
        .font(Typography.drawn(8))
        .foregroundStyle(Color(white: 0.45))
        .padding(.horizontal, 36)
        .padding(.bottom, 20)
    }
}

// MARK: - Pieces

private let inkColor = Color(white: 0.1)
private let subtleColor = Color(white: 0.42)
private let ruleColor = Color(white: 0.86)
private let alertColor = Color(red: 0.8, green: 0.2, blue: 0.2)

private struct Heading: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text.uppercased())
                .font(Typography.drawn(9, .bold))
                .tracking(1.2)
                .foregroundStyle(Theme.Card.myHealth)
            Rectangle().fill(ruleColor).frame(height: 0.8)
        }
        .padding(.top, 12)
    }
}

private struct Pair: View {
    let label: String
    let value: String
    var alert = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(Typography.drawn(9.5, .medium))
                .foregroundStyle(subtleColor)
                .frame(width: 130, alignment: .leading)
            Text(value)
                .font(Typography.drawn(9.5, alert ? .bold : .regular))
                .foregroundStyle(alert ? alertColor : inkColor)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Page one

private struct PageOne: View {
    let person: UserProfile
    let report: PeriodReport
    let snapshots: [ScoreSnapshot]
    let medications: [Medication]
    let documents: [MedicalDocument]
    let profile: CrossProfile

    var body: some View {
        let d = person.details
        let conditions = (d.conditions ?? []).map(\.title).sorted() + (d.otherConditions ?? [])
        let allergies = (d.medicineAllergies ?? []).map { "\($0) (medicine)" } + (d.otherAllergies ?? [])
        let prescribed = RecordTrends.prescriptions(in: documents).active
        let trend = snapshots.filter { report.period.contains(Day.local($0.day)) || $0.day >= Day.adding(-29, to: Day.today) }

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Health report")
                        .font(Typography.drawn(22, .bold))
                    Text("\(report.period.length == .week ? "Week" : "Month") of \(report.period.title)")
                        .font(Typography.drawn(11))
                        .foregroundStyle(subtleColor)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Veya Health")
                        .font(Typography.drawn(14, .bold))
                        .foregroundStyle(Theme.Card.myHealth)
                    Text("Health score \(profile.score) · \(profile.band)")
                        .font(Typography.drawn(9.5))
                        .foregroundStyle(subtleColor)
                }
            }

            Heading(text: "Patient")
            Pair(label: "Name", value: person.name)
            Pair(label: "Age and sex", value: [person.age.map { "\($0) years" }, d.sex.flatMap { $0 == .unsaid ? nil : $0.title }].compactMap { $0 }.joined(separator: ", ").nonEmptyOr("Not given"))
            Pair(label: "Height, weight, BMI", value: [person.heightCm.map { "\($0) cm" }, person.weightKg.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) kg" }, person.bmi.map { "BMI \($0.formatted(.number.precision(.fractionLength(1))))" }].compactMap { $0 }.joined(separator: ", ").nonEmptyOr("Not given"))
            Pair(label: "Blood group", value: person.bloodGroup ?? "Not given")
            Pair(label: "Allergies", value: allergies.isEmpty ? (d.medicineAllergies == nil ? "Not given" : "None known") : allergies.joined(separator: ", "), alert: !allergies.isEmpty)
            Pair(label: "Conditions", value: conditions.isEmpty ? (d.conditions == nil ? "Not given" : "None known") : conditions.joined(separator: ", "))
            let family = (d.family ?? []).map(\.title).sorted() + (d.otherFamily ?? [])
            if !family.isEmpty {
                Pair(label: "Family history", value: family.joined(separator: ", "))
            }
            let injuries = (d.injuries ?? []).map(\.title).sorted() + (d.otherInjuries ?? [])
            if !injuries.isEmpty {
                Pair(label: "Injuries and limits", value: injuries.joined(separator: ", "))
            }
            if person.womensHealthEnabled, let stage = person.stage {
                Pair(label: "Life stage", value: stage.title + ((stage == .pregnant) ? (d.dueDate.flatMap { PregnancyGuide.progress(due: $0) }.map { ", \($0.week) weeks" } ?? "") : ""), alert: stage == .pregnant)
                if d.cycleInReports == true, stage.tracksCycle {
                    let cycle = CycleCache.summary
                    if cycle.hasData {
                        Pair(label: "Cycle", value: "Average \(cycle.averageCycle) days, periods \(cycle.averagePeriod) days; last started \(cycle.starts.last?.formatted(.dateTime.day().month(.abbreviated)) ?? "–")" + (cycle.irregular.map { ". \($0)" } ?? "") + (cycle.heavyDaysRecent > 0 ? ". \(cycle.heavyDaysRecent) heavy days in 90" : ""), alert: cycle.irregular != nil)
                    }
                }
            }
            if d.mindInReports == true {
                let mind = MindCache.summary
                ForEach([MindLogKind.phq9, .gad7, .epds], id: \.self) { kind in
                    if let entry = mind.latest(kind), let check = MindCheck.check(kind) {
                        let band = check.band(entry.score)
                        Pair(label: check.title, value: "\(entry.score) of \(check.maxScore), \(band.title.lowercased()), on \(entry.day.formatted(.dateTime.day().month(.abbreviated)))", alert: entry.score >= (kind == .epds ? 13 : 10))
                    }
                }
                if let average = mind.average {
                    Pair(label: "Mood, 30 days", value: "\(MindStyle.words[min(max(Int(average.rounded()) - 1, 0), 4)]) on average, \(mind.days(30).compactMap { $0.mood }.count) days logged")
                }
            }
            if person.mensHealthEnabled, d.mensInReports == true {
                let men = MensCache.summary
                if let latest = men.latest {
                    Pair(label: "Blood pressure", value: "\(latest.systolic)/\(latest.diastolic) on \(latest.day.formatted(.dateTime.day().month(.abbreviated)))" + (men.average.map { "; 14-day average \($0.systolic)/\($0.diastolic)" } ?? "") + (men.highReadings > 0 ? "; \(men.highReadings) high in 30 days" : ""), alert: men.highReadings > 0)
                }
                if let waist = men.waistCm { Pair(label: "Waist", value: "\(Int(waist)) cm", alert: waist >= 102) }
                if let prostate = men.prostate {
                    Pair(label: "Prostate symptoms (IPSS)", value: "\(prostate.score) of 35, \(MensQuestions.prostateBand(prostate.score).title.lowercased()); up \(prostate.night) times a night", alert: prostate.score >= 8)
                }
                if let mood = men.mood, mood.score >= 3 {
                    Pair(label: "Mood (PHQ-2)", value: "\(mood.score) of 6 on \(mood.day.formatted(.dateTime.day().month(.abbreviated)))", alert: true)
                }
                if d.prostateFamily == true { Pair(label: "Prostate family history", value: "Father or brother") }
            }

            Heading(text: "Current medicines")
            if medications.isEmpty && prescribed.isEmpty {
                Pair(label: "Medicines", value: "None recorded")
            }
            ForEach(medications.prefix(8), id: \.reminderID) { medication in
                Pair(label: medication.name, value: "\(medication.doseText), \(medication.scheduleText.lowercased())")
            }
            ForEach(prescribed.filter { course in !medications.contains { $0.name.lowercased() == course.medicine.lowercased() } }.prefix(6)) { course in
                Pair(label: course.name, value: "\(course.instructions.isEmpty ? "As prescribed" : course.instructions), since \(course.start.formatted(.dateTime.day().month(.abbreviated).year()))")
            }

            Heading(text: "This \(report.period.length.rawValue) at a glance")
            Pair(label: "Doses taken", value: report.dosesDue == 0 ? "None due" : "\(report.dosesTaken) of \(report.dosesDue) (\(Int((Double(report.dosesTaken) / Double(max(report.dosesDue, 1)) * 100).rounded()))%)", alert: report.dosesDue > 0 && report.dosesTaken * 10 < report.dosesDue * 8)
            ForEach(report.adherence.filter { $0.taken < $0.due }) { item in
                Pair(label: "   \(item.name)", value: "\(item.due - item.taken) missed of \(item.due)")
            }
            Pair(label: "Symptom notes", value: "\(report.notes.count), \(report.symptomFreeDays) symptom-free days" + (report.byCategory.isEmpty ? "" : " · " + report.byCategory.prefix(4).map { "\($0.0.title) \($0.1)" }.joined(separator: ", ")))
            Pair(label: "Workouts", value: report.workoutsPlanned == 0 ? "No plan" : "\(report.workoutsDone) of \(report.workoutsPlanned) planned")
            ForEach(report.checks) { check in
                Pair(label: "Alert went off", value: "\(check.text) (\(check.days) day\(check.days == 1 ? "" : "s"))", alert: true)
            }
            ForEach(report.doseChanges) { change in
                Pair(label: "Dose changed", value: "\(change.medicine) \(change.from.strength) → \(change.to.strength) on \(change.date.formatted(.dateTime.day().month(.abbreviated)))")
            }
            // Only the person's own numbers go to a doctor: sample numbers would mislead.
            if MetricsData.shared.isReal {
                Pair(label: "Sleep, steps, heart rate", value: "\(HealthProfileEngine.hours(report.sleep)) a night, \(Int(report.steps).formatted()) steps a day, resting \(Int(report.heart.rounded())) bpm (Apple Health)")
            }

            Heading(text: "Health score, last 30 days")
            Chart(trend) { snapshot in
                LineMark(x: .value("Day", snapshot.day, unit: .day), y: .value("Score", snapshot.score))
                    .foregroundStyle(Theme.Card.myHealth)
                    .lineStyle(StrokeStyle(lineWidth: 1.8))
            }
            .chartYScale(domain: 0...100)
            .chartYAxis { AxisMarks(position: .leading, values: [0, 50, 100]) { _ in AxisGridLine(); AxisValueLabel().font(Typography.drawn(7)) } }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 5)) { _ in AxisValueLabel(format: .dateTime.day().month(.abbreviated)).font(Typography.drawn(7)) } }
            .frame(height: 96)

            Spacer(minLength: 0)
        }
        .foregroundStyle(inkColor)
        .padding(.horizontal, 36)
        .padding(.top, 36)
        .padding(.bottom, 48)
    }
}

// MARK: - Page two

private struct PageTwo: View {
    let person: UserProfile
    let report: PeriodReport
    let documents: [MedicalDocument]
    let profile: CrossProfile

    var body: some View {
        let labs = RecordTrends.labs(in: documents)
        let tests = (labs.trends + labs.singles).sorted { ($0.latest.flag != .normal ? 0 : 1, $0.test) < ($1.latest.flag != .normal ? 0 : 1, $1.test) }
        let watch = profile.insights.filter { $0.effect == .watch }

        VStack(alignment: .leading, spacing: 6) {
            Text("Results and notes")
                .font(Typography.drawn(18, .bold))

            Heading(text: "Latest lab results")
            if tests.isEmpty {
                Pair(label: "Lab results", value: "None recorded")
            }
            HStack {
                Text("Test").frame(width: 150, alignment: .leading)
                Text("Latest").frame(width: 110, alignment: .leading)
                Text("Range").frame(width: 100, alignment: .leading)
                Text("Before").frame(alignment: .leading)
                Spacer()
            }
            .font(Typography.drawn(8.5, .bold))
            .foregroundStyle(subtleColor)
            ForEach(Array(tests.prefix(18).enumerated()), id: \.offset) { _, test in
                HStack(alignment: .firstTextBaseline) {
                    Text(test.test).frame(width: 150, alignment: .leading)
                    Text("\(test.latest.display) · \(test.last.date.formatted(.dateTime.day().month(.abbreviated).year(.twoDigits)))")
                        .font(Typography.drawn(9, test.latest.flag != .normal ? .bold : .regular))
                        .foregroundStyle(test.latest.flag != .normal ? alertColor : inkColor)
                        .frame(width: 110, alignment: .leading)
                    Text(test.latest.range.isEmpty ? "–" : "\(test.latest.range) \(test.unit)").frame(width: 100, alignment: .leading)
                    Text(test.previous.map { "\($0.value.formatted(.number.precision(.fractionLength(0...1)))) \(test.unit)" } ?? "–")
                    Spacer()
                }
                .font(Typography.drawn(9))
            }

            Heading(text: "Symptom notes this \(report.period.length.rawValue)")
            if report.notes.isEmpty {
                Pair(label: "Notes", value: "None")
            }
            ForEach(Array(report.notes.suffix(12).enumerated()), id: \.offset) { _, note in
                Pair(label: "\(note.createdAt.formatted(.dateTime.day().month(.abbreviated))) · \(note.category.title)", value: note.text + (note.temperature.map { " (\($0.formatted(.number.precision(.fractionLength(1)))) °C)" } ?? ""))
            }

            Heading(text: "What the Health Profile is watching")
            if watch.isEmpty {
                Pair(label: "Connections", value: "Nothing to watch")
            }
            ForEach(watch.prefix(7)) { insight in
                Pair(label: insight.sourceLine, value: insight.title, alert: insight.id.hasPrefix("you-allergy-"))
            }

            Spacer(minLength: 0)
        }
        .foregroundStyle(inkColor)
        .padding(.horizontal, 36)
        .padding(.top, 36)
        .padding(.bottom, 48)
    }
}

private extension String {
    func nonEmptyOr(_ fallback: String) -> String { isEmpty ? fallback : self }
}
