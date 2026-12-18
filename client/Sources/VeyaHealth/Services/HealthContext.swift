import Foundation

/// What Care+ knows when you ask about a symptom note: a short, relevant slice of
/// the Health Profile across all four sources (Daily Metrics, Lab Reports,
/// Prescriptions, Symptoms) and the links between them. It's built on the
/// device for each question and kept small, because the on-device model reads
/// only a few thousand words at once. See DESIGN.md › Care+ chat.
@MainActor
enum HealthContext {
    /// The line above the findings the Health Profile has already worked out. Both Care+ prompts
    /// (`CareAdvisor`, the server's `care.SYSTEM`) name it: those findings are explained, never contradicted.
    static let findingsHeading = "Findings the app has already checked:"

    /// A record the answer drew on, shown as a chip under it.
    struct Reference: Identifiable, Hashable, Sendable {
        let source: HealthSource
        let title: String
        var id: String { source.rawValue + title }
    }

    struct Context: Sendable {
        let text: String
        let references: [Reference]
    }

    /// A medicine the person has stopped in Medicines (archived, its history kept) is no
    /// longer one they take, whatever its prescription still says, so Care+ never speaks
    /// about it as if it were.
    private static func isStopped(_ name: String, among medications: [Medication]) -> Bool {
        medications.contains { !$0.isActive && Medication.namesMatch($0.name, name) }
    }

    static func build(
        for note: SymptomNote,
        notes: [SymptomNote],
        documents: [MedicalDocument],
        medications: [Medication] = [],
        now: Date = .now
    ) -> Context {
        let calendar = Day.calendar
        let noteDay = calendar.startOfDay(for: note.createdAt)
        var lines: [String] = []
        var references: [Reference] = []
        func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated).year()) }

        // The note.
        var noteLine = "Note (\(NoteDates.short(note.createdAt)), \(note.category.title)): \(note.text)"
        if let temperature = note.temperature { noteLine += " Temperature \(String(format: "%.1f", temperature)) °C." }
        lines.append(noteLine)
        // Who they are, from Edit profile.
        if let about = UserProfile.current.careText { lines.append(about) }

        // Daily Metrics around the note. The line says whose numbers these are, so Care+
        // never reads the demo account's samples back as the person's own; with none at
        // all it isn't there.
        if MetricsSource.hasAny {
            let nights = (0..<3).compactMap { calendar.date(byAdding: .day, value: -$0, to: noteDay) }.reversed()
            let usual = (3..<31).compactMap { calendar.date(byAdding: .day, value: -$0, to: noteDay) }.map { SampleDaily.values(for: $0) }
            let usualSleep = usual.map(\.sleep).reduce(0, +) / Double(max(usual.count, 1))
            let usualHR = usual.map(\.restingHeartRate).reduce(0, +) / Double(max(usual.count, 1))
            let usualSteps = usual.map(\.steps).reduce(0, +) / Double(max(usual.count, 1))
            let sleepList = nights.map { "\($0.formatted(.dateTime.weekday(.abbreviated))) \(HealthProfileEngine.hours(SampleDaily.values(for: $0).sleep))" }.joined(separator: ", ")
            let today = SampleDaily.values(for: noteDay)
            lines.append("\(MetricsSource.label): sleep the last 3 nights \(sleepList) (usual \(HealthProfileEngine.hours(usualSleep))). Resting heart rate that day \(Int(today.restingHeartRate)) bpm (usual \(Int(usualHR.rounded()))). Steps that day \(Int(today.steps).formatted()) (usual \(Int(usualSteps).formatted())).")
            references.append(Reference(source: .metrics, title: "Sleep & heart, 3 nights"))
        }

        // Prescriptions: current or from the last 4 months.
        let recentRx = documents.counted
            .filter { $0.kind == .prescription }
            .filter { rx in
                let ended = rx.endDate.map { $0 < calendar.date(byAdding: .day, value: -14, to: noteDay) ?? noteDay } ?? false
                return rx.createdAt <= note.createdAt.addingTimeInterval(86_400) && !ended
                    && (calendar.dateComponents([.day], from: rx.createdAt, to: noteDay).day ?? 0) <= 120
            }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(5)
        if !recentRx.isEmpty {
            lines.append("Prescriptions:")
            for rx in recentRx {
                // A medicine they've stopped stays out, so the note isn't read against something
                // they no longer take.
                let taking = rx.items.filter { !Self.isStopped($0.name, among: medications) }
                let items = taking.isEmpty ? rx.displayTitle : taking.map { "\($0.name) (\($0.dose)\($0.days.map { ", \($0) days" } ?? ", ongoing"))" }.joined(separator: "; ")
                let since = calendar.dateComponents([.day], from: rx.createdAt, to: noteDay).day ?? 0
                lines.append("- Started \(day(rx.createdAt)) (\(since) days before the note), for \(rx.category.title): \(items)")
                references.append(Reference(source: .prescriptions, title: "\(taking.first?.name ?? rx.displayTitle) · \(rx.createdAt.challengeDay)"))
            }
        }

        // Lab results: out of range in the last year, plus the latest of each test.
        let reports = documents.counted.filter { $0.kind == .labReport && !$0.results.isEmpty }.sorted { $0.createdAt > $1.createdAt }
        var seen: Set<String> = []
        var labLines: [String] = []
        for report in reports where (calendar.dateComponents([.day], from: report.createdAt, to: now).day ?? 0) <= 365 {
            let picks = report.results.filter { !seen.contains($0.key) && $0.flag != .normal }
            for value in picks {
                seen.insert(value.key)
                labLines.append("- \(value.test) \(value.display) (range \(value.range), \(value.flag.rawValue)) on \(day(report.createdAt))")
            }
            if !picks.isEmpty { references.append(Reference(source: .labs, title: "\(report.displayTitle) · \(report.createdAt.challengeDay)")) }
            if labLines.count >= 6 { break }
        }
        if !labLines.isEmpty {
            lines.append("Lab results out of range:")
            lines += labLines
        }

        // Results in range that bear on this kind of note. A normal thyroid or iron rules something
        // out, so Care+ is told it was checked rather than left to guess (docs/care-plus.md).
        var clearLines: [String] = []
        var newest: Set<String> = []
        for report in reports where (calendar.dateComponents([.day], from: report.createdAt, to: now).day ?? 0) <= 365 {
            for value in report.results where !newest.contains(value.key) {
                newest.insert(value.key)
                guard value.flag == .normal, !seen.contains(value.key), clearLines.count < 4,
                      CrossProfile.symptomsFor(test: value.key).contains(note.category) else { continue }
                clearLines.append("- \(value.test) \(value.display) (range \(value.range), in range) on \(day(report.createdAt))")
            }
        }
        if !clearLines.isEmpty {
            lines.append("Lab results in range that relate to this note:")
            lines += clearLines
        }

        // Other symptom notes in the last 30 days.
        let others = notes
            .filter { $0.persistentModelID != note.persistentModelID && abs($0.createdAt.timeIntervalSince(note.createdAt)) < 30 * 86_400 }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(5)
        if !others.isEmpty {
            lines.append("Other symptom notes:")
            for other in others { lines.append("- \(NoteDates.short(other.createdAt)), \(other.category.title): \(other.text)") }
            references.append(Reference(source: .symptoms, title: "\(others.count) other note\(others.count == 1 ? "" : "s")"))
        }

        // Links the profile found that touch this note's area, a recent prescription or a flagged test.
        let profile = CrossProfile.build(notes: notes, documents: documents, now: now)
        let rxIDs = Set(recentRx.map { "doc:\($0.fileID)" })
        let relevant = profile.insights.filter { insight in
            insight.entities.contains("cat:\(note.category.rawValue)") || !insight.entities.isDisjoint(with: rxIDs)
                || seen.contains { insight.entities.contains("test:\($0)") }
        }.prefix(4)
        if !relevant.isEmpty {
            // Straight after the note, so a long profile never loses them off the end: these are
            // what the Health Profile's cards say, and Care+ explains them rather than re-deriving them.
            let block = [HealthContext.findingsHeading] + relevant.map { "- \($0.title). \($0.detail)" }
            lines.insert(contentsOf: block, at: min(1, lines.count))
        }

        // Newest and most relevant first, so a long profile loses whole lines off the
        // end and says that it did, rather than stopping mid-record.
        let text = CareSafety.trimProfile(lines.joined(separator: "\n"), limit: 3_200)
        return Context(text: text, references: Array(references.prefix(6)))
    }

    /// The whole profile around an insight (a lab trend, a dose change, a
    /// connection) rather than a note: the last week of Daily Metrics, current
    /// medicines and dose changes, lab trends, recent notes and the strongest
    /// connections.
    static func build(
        topic: CareTopic,
        notes: [SymptomNote],
        documents: [MedicalDocument],
        medications: [Medication] = [],
        now: Date = .now
    ) -> Context {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: now)
        func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated).year()) }
        func number(_ value: Double) -> String {
            value.rounded() == value ? value.formatted(.number.precision(.fractionLength(0))) : value.formatted(.number.precision(.fractionLength(1)))
        }
        func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(max(values.count, 1)) }

        // A magazine story is named only: its text goes to Care+ on its own, quoted as data (`CareAdvisor.Subject.story`).
        var lines = [topic.isMagazine
            ? "Asking about a story in this week's Health Edit, Veya's health magazine: \(topic.title)."
            : "Insight (\(topic.source.title)): \(topic.title). \(topic.summary)"]
        // Who they are, from Edit profile.
        if let about = UserProfile.current.careText { lines.append(about) }
        var references: [Reference] = []

        // Daily Metrics: the last 7 days against the 4 weeks before. The line says whose
        // numbers these are; with none at all it isn't there.
        if MetricsSource.hasAny {
            let week = (0..<7).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }.map { SampleDaily.values(for: $0) }
            let before = (7..<35).compactMap { calendar.date(byAdding: .day, value: -$0, to: today) }.map { SampleDaily.values(for: $0) }
            lines.append("\(MetricsSource.label), last 7 days: sleep \(HealthProfileEngine.hours(mean(week.map(\.sleep)))) a night (usual \(HealthProfileEngine.hours(mean(before.map(\.sleep))))), resting heart rate \(Int(mean(week.map(\.restingHeartRate)).rounded())) bpm (usual \(Int(mean(before.map(\.restingHeartRate)).rounded()))), \(Int(mean(week.map(\.steps))).formatted()) steps a day (usual \(Int(mean(before.map(\.steps))).formatted())).")
            references.append(Reference(source: .metrics, title: "Last 7 days"))
        }

        // Prescriptions: what they take now and how doses changed.
        let medicines = RecordTrends.prescriptions(in: documents, now: now)
        // A prescription can still be inside its dates while the person has stopped taking
        // it in Medicines. Their own list wins: a stopped medicine is never current.
        let current = medicines.active.filter { !Self.isStopped($0.medicine, among: medications) }
        if !current.isEmpty {
            lines.append("Current medicines: " + current.prefix(8).map { "\($0.name) (\($0.instructions), since \(day($0.start)), for \($0.category.title.lowercased()))" }.joined(separator: "; "))
            references.append(Reference(source: .prescriptions, title: "\(current.count) current medicines"))
        }
        let taking = medications.filter(\.isActive)
        if !taking.isEmpty {
            lines.append("Medicines they log as taking now: " + taking.prefix(8).map { "\($0.name) \($0.doseText)" }.joined(separator: "; "))
        }
        if !medicines.changes.isEmpty {
            lines.append("Dose changes: " + medicines.changes.prefix(4).map { "\($0.medicine) \($0.from.strength) → \($0.to.strength) on \(day($0.date))" }.joined(separator: "; "))
        }

        // Lab results: how tests moved, and what's out of range.
        let labs = RecordTrends.labs(in: documents)
        var labLines = labs.trends.prefix(8).compactMap { trend -> String? in
            guard let previous = trend.previous else { return nil }
            return "- \(trend.test) \(number(previous.value)) → \(number(trend.last.value)) \(trend.unit) (\(day(previous.date)) → \(day(trend.last.date)), range \(trend.latest.range))"
        }
        labLines += labs.singles.filter { $0.latest.flag != .normal }.prefix(4).map {
            "- \($0.test) \($0.latest.display) on \(day($0.last.date)) (range \($0.latest.range), \($0.latest.flag.rawValue))"
        }
        if !labLines.isEmpty {
            lines.append("Lab results:")
            lines += labLines
            references.append(Reference(source: .labs, title: "\(labs.trends.count + labs.singles.count) lab tests"))
        }

        // Symptom notes in the last 30 days.
        let since = calendar.date(byAdding: .day, value: -30, to: today) ?? today
        let recent = notes.filter { $0.createdAt >= since }.sorted { $0.createdAt > $1.createdAt }.prefix(6)
        if !recent.isEmpty {
            lines.append("Symptom notes, last 30 days:")
            lines += recent.map { "- \(NoteDates.short($0.createdAt)), \($0.category.title): \($0.text)" }
            references.append(Reference(source: .symptoms, title: "\(recent.count) recent notes"))
        }

        // The strongest links the profile found.
        let profile = CrossProfile.build(notes: notes, documents: documents, now: now)
        let links = profile.insights.filter { $0.effect != .neutral || $0.reconciled }.prefix(5)
        if !links.isEmpty {
            // Straight after the first line, so a long profile never loses them off the end.
            let block = [HealthContext.findingsHeading] + links.map { "- \($0.title). \($0.detail)" }
            lines.insert(contentsOf: block, at: min(1, lines.count))
        }

        return Context(text: CareSafety.trimProfile(lines.joined(separator: "\n"), limit: 3_400), references: references)
    }
}

/// How the sleep, steps and resting heart rate line names itself in the Health Profile,
/// from where the numbers came (`MetricsData.source`). Until Apple Health is connected
/// they are the demo account's sample days, and Care+ must never read them back as the
/// person's own: the line says so, and both prompts tell the model to say so too. With
/// no numbers at all the line is left out.
enum MetricsSource {
    /// Whether the numbers are the person's own, from Apple Health on this iPhone.
    static var areReal: Bool { MetricsData.shared.isReal }

    /// Whether there is anything worth putting in the profile.
    static var hasAny: Bool { MetricsData.shared.source != .none && MetricsData.shared.hasData }

    static var label: String { areReal ? "Daily metrics" : "Daily metrics (sample numbers, not this person's own)" }
}
