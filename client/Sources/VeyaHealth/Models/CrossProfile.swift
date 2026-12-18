import SwiftUI

/// The four things the Health Profile links. Goals are left out; the dose log is read
/// only to judge a repeated test (`ProfileReconcile.swift`). See DESIGN.md › Overall Health Profile.
enum HealthSource: String, CaseIterable, Identifiable, Hashable, Sendable {
    case metrics, labs, prescriptions, symptoms

    var id: Self { self }

    var title: String {
        switch self {
        case .metrics: "Daily Metrics"
        case .labs: "Lab Reports"
        case .prescriptions: "Prescriptions"
        case .symptoms: "Symptoms & mood"
        }
    }

    var short: String {
        switch self {
        case .metrics: "Metrics"
        case .labs: "Labs"
        case .prescriptions: "Prescriptions"
        case .symptoms: "Symptoms"
        }
    }

    var symbol: String {
        switch self {
        case .metrics: "waveform.path.ecg"
        case .labs: "testtube.2"
        case .prescriptions: "pills.fill"
        case .symptoms: "note.text"
        }
    }

    var color: Color {
        switch self {
        case .metrics: Theme.Card.metrics
        case .labs: Theme.Card.labs
        case .prescriptions: Theme.Card.prescriptions
        case .symptoms: Theme.Card.symptoms
        }
    }
}

/// A finding that joins two or more sources, worded from the records behind it.
struct CrossInsight: Identifiable, Hashable {
    enum Effect: Hashable { case helping, watch, neutral }

    let id: String
    let sources: [HealthSource]
    let title: String
    let detail: String
    let effect: Effect
    /// 0...1: how much it moves the score.
    let weight: Double
    /// What it's about ("test:ldl", "doc:<id>", "cat:head", "metric:sleep"), for linking.
    let entities: Set<String>
    let usesSampleData: Bool
    /// Other insights that share something with this one.
    var linked: [String] = []
    /// The data behind it, drawn on its detail screen.
    var charts: [InsightChart] = []
    /// Joins the records to Edit profile (a condition, allergy, family history,
    /// sleep times, work, smoking, injuries): shown with "You" beside the sources.
    var fromProfile = false
    /// Made by reading findings against each other (`ProfileReconcile.swift`): two records that
    /// disagree, a result nothing else mentions, notes nothing explains. These lead the list and
    /// what Care+ is given, so the cards and Care+ say the same thing.
    var reconciled = false
    /// Can't be outvoted: while one stands, the score is held (`ScoreGuard`).
    var serious = false

    /// The score points this adds or takes away.
    var points: Double {
        switch effect {
        case .helping: 8 * weight
        case .watch: -8 * weight
        case .neutral: 0
        }
    }

    func touches(_ source: HealthSource) -> Bool { sources.contains(source) }

    /// Show "sample" with it: it reads Daily Metrics and those aren't the person's own yet.
    var showsSampleLabel: Bool { usesSampleData && !MetricsData.shared.isReal }
}

// MARK: - Charts for a connection

/// A daily measure from Daily Metrics (sample data until Apple Health is connected).
enum ProfileMetric: String, Hashable, Sendable {
    case sleep, steps, heart

    var title: String {
        switch self {
        case .sleep: "Sleep"
        case .steps: "Steps"
        case .heart: "Resting heart rate"
        }
    }

    var color: Color {
        switch self {
        case .sleep: Theme.Metric.purple
        case .steps: Theme.Metric.blue
        case .heart: Theme.Metric.red
        }
    }

    func value(on date: Date) -> Double {
        let values = SampleDaily.values(for: date)
        switch self {
        case .sleep: return values.sleep
        case .steps: return values.steps
        case .heart: return values.restingHeartRate
        }
    }
}

struct ProfilePoint: Hashable, Identifiable {
    let date: Date
    let value: Double
    /// A day the connection is about (a symptom day, say).
    let marked: Bool
    var id: Date { date }
}

/// An average over a stretch, drawn as a line across it.
struct ChartAverage: Hashable, Identifiable {
    let label: String
    let value: Double
    let start: Date
    let end: Date
    var id: String { label }
}

struct ProfileSeries: Hashable {
    let metric: ProfileMetric
    let points: [ProfilePoint]
    var markedLabel: String?
    var event: Date?
    var eventLabel: String?
    var averages: [ChartAverage] = []
}

/// One test, before and after.
struct LabChange: Hashable, Identifiable {
    let test: String
    let unit: String
    let before: Double
    let after: Double
    let beforeDate: Date
    let afterDate: Date
    let low: Double?
    let high: Double?
    var id: String { test }
}

struct NoteMark: Hashable, Identifiable {
    let id: String
    let date: Date
    let category: SymptomCategory
}

/// Symptom notes on a date line, around an event such as a prescription starting.
struct NoteTimeline: Hashable {
    let start: Date
    let end: Date
    let notes: [NoteMark]
    var event: Date?
    var eventLabel: String?
}

struct InsightChart: Hashable, Identifiable {
    enum Kind: Hashable {
        case daily(ProfileSeries)
        case labs([LabChange], event: Date?, eventLabel: String?)
        case ranges([LabValue])
        case timeline(NoteTimeline)
    }

    let title: String
    var note: String?
    let kind: Kind
    var id: String { title }
}

/// The Health Profile: every link it can find between Daily Metrics, Lab Reports,
/// Prescriptions and Symptoms, the score built from those links, and how each
/// source stands. Rule-based, from the user's records. Sleep, steps and heart rate
/// (`SampleDaily`) move the score only when they're the person's own from Apple Health:
/// the demo account's samples show, labelled, but count for nothing, and with no
/// Daily Metrics at all the links that need them are left out.
@MainActor
struct CrossProfile {
    let insights: [CrossInsight]
    /// 0...100.
    let score: Int
    /// 0...1 per source: 0.7 plus what its links add or take away.
    let standing: [HealthSource: Double]
    /// Why the score is lower than its links add up to, when a finding is holding it (`ScoreGuard`).
    var held: String? = nil

    /// When some links help and others need watching, the score nets them out and can read as
    /// "fine" over a real concern. This says so; nil when the links agree.
    var disagreement: String? {
        let helping = insights.filter { $0.effect == .helping && $0.points != 0 }.count
        let watching = insights.filter { $0.effect == .watch && $0.points != 0 }.count
        guard helping > 0, watching > 0 else { return nil }
        return "\(helping) \(helping == 1 ? "thing is" : "things are") helping and \(watching) \(watching == 1 ? "needs" : "need") watching. The score balances them out, so look at the ones to watch on their own."
    }

    var band: String {
        switch score {
        case 85...: "Excellent"
        case 70..<85: "Good"
        case 50..<70: "Fair"
        default: "Needs attention"
        }
    }

    /// Insights joining exactly these two sources (in either order), or touching one.
    func insights(between a: HealthSource, and b: HealthSource) -> [CrossInsight] {
        insights.filter { $0.touches(a) && $0.touches(b) }
    }

    // MARK: Building

    static func build(notes: [SymptomNote], documents: [MedicalDocument], now: Date = .now) -> CrossProfile {
        let labs = documents.counted.filter { $0.kind == .labReport }.sorted { $0.createdAt < $1.createdAt }
        let prescriptions = documents.counted.filter { $0.kind == .prescription }.sorted { $0.createdAt < $1.createdAt }
        var found: [CrossInsight] = []
        let groups = changes(labs: labs, prescriptions: prescriptions)
        found += labsAndPrescriptions(groups)
        found += labsAfterPrescription(prescriptions: prescriptions, labs: labs)
        found += labsAndMetrics(groups)
        found += prescriptionsAndSymptoms(prescriptions: prescriptions, notes: notes, now: now)
        found += possibleSideEffects(prescriptions: prescriptions, notes: notes, now: now)
        found += symptomsAndSleep(notes: notes, now: now)
        found += symptomsAndHeart(notes: notes, now: now)
        found += labsAndSymptoms(labs: labs, notes: notes, now: now)
        found += prescriptionsAndMetrics(prescriptions: prescriptions, now: now)
        found += profileLinks(UserProfile.current, labs: labs, prescriptions: prescriptions, notes: notes, now: now)
        found += mindLinks(MindSummary(entries: MindCache.entries.filter { $0.day <= now }), person: UserProfile.current, labs: labs, prescriptions: prescriptions, notes: notes, now: now)
        if MetricsData.shared.source == .none { found.removeAll(where: \.usesSampleData) }
        // Findings read against each other (ProfileReconcile.swift, docs/profile-rules.md).
        found += readTogether(found, labs: labs, prescriptions: prescriptions, notes: notes, groups: groups, now: now)

        // Link insights that share a record, test, category or metric.
        var linked = found
        for index in linked.indices {
            linked[index].linked = found
                .filter { $0.id != found[index].id && !$0.entities.isDisjoint(with: found[index].entities) }
                .map(\.id)
        }
        // An allergy to something prescribed is the one finding nothing can outvote (ScoreGuard).
        for index in linked.indices where linked[index].id.hasPrefix("you-allergy-") { linked[index].serious = true }
        // Serious first, then findings read against each other, then the strongest; ones that
        // change the score before neutral ones.
        linked.sort { a, b in
            if a.serious != b.serious { return a.serious }
            if a.reconciled != b.reconciled { return a.reconciled }
            return abs(a.points) == abs(b.points) ? a.sources.count > b.sources.count : abs(a.points) > abs(b.points)
        }

        // 72 with nothing either way; the curve keeps a pile of small findings
        // from running it to the floor or the ceiling.
        // Samples never move the score.
        let counted = MetricsData.shared.isReal ? linked : linked.filter { !$0.usesSampleData }
        let net = counted.reduce(0) { $0 + $1.points }
        let unheld = Int(max(20, min(98, 72 + 26 * tanh(net / 30))).rounded())
        // Good things never cancel a finding that needs a look: the score is held while one stands.
        let hold = ScoreGuard.hold(for: counted)
        let score = min(unheld, hold?.cap ?? unheld)
        var standing: [HealthSource: Double] = [:]
        for source in HealthSource.allCases {
            let delta = counted.filter { $0.touches(source) }.reduce(0) { $0 + $1.points } / 80
            standing[source] = max(0.15, min(0.98, 0.72 + delta))
        }
        return CrossProfile(insights: linked, score: score, standing: standing, held: score < unheld ? hold?.text : nil)
    }

    // MARK: Mind

    /// Mood logs and check-ins from Mind, read against sleep and steps, a new
    /// mental-health medicine, lab results that can lower mood, symptom notes on
    /// low days, the cycle (Women-friendly), alcohol and the men's signs. Mood
    /// counts as part of Symptoms & mood. Ids start "mind-". See DESIGN.md › Mind.
    private static func mindLinks(_ mind: MindSummary, person: UserProfile, labs: [MedicalDocument], prescriptions: [MedicalDocument], notes: [SymptomNote], now: Date) -> [CrossInsight] {
        var out: [CrossInsight] = []
        let moods = mind.days(90, now: now).compactMap { item in item.mood.map { (day: item.day, mood: $0) } }
        let recent = moods.filter { $0.day >= (calendar.date(byAdding: .day, value: -30, to: now) ?? now) }
        func mean(_ list: [Double]) -> Double { list.reduce(0, +) / Double(max(list.count, 1)) }
        func number(_ value: Double) -> String { String(format: "%.1f", value) }
        let since30 = calendar.date(byAdding: .day, value: -30, to: now) ?? now

        // Mood against the night before's sleep, and against steps (sample data).
        if recent.count >= 7 {
            let short = recent.filter { SampleDaily.values(for: calendar.date(byAdding: .day, value: -1, to: $0.day) ?? $0.day).sleep < 6.5 }.map { $0.mood }
            let long = recent.filter { SampleDaily.values(for: calendar.date(byAdding: .day, value: -1, to: $0.day) ?? $0.day).sleep >= 7 }.map { $0.mood }
            if short.count >= 2, long.count >= 2, mean(long) - mean(short) >= 0.5 {
                out.append(CrossInsight(
                    id: "mind-sleep", sources: [.symptoms, .metrics],
                    title: "Your mood is lower after short nights",
                    detail: "Mood averages \(number(mean(short))) of 5 after nights under 6½ hours, and \(number(mean(long))) after 7 or more. Protecting your sleep is one of the surest ways to protect your mood.",
                    effect: .watch, weight: 0.35, entities: ["metric:sleep", "mind:mood"], usesSampleData: true,
                    charts: [InsightChart(title: "Sleep, last 30 days", kind: .daily(dailySeries(.sleep, from: since30, to: now)))]
                ))
            }
            let active = recent.filter { SampleDaily.values(for: $0.day).steps >= 8000 }.map { $0.mood }
            let still = recent.filter { SampleDaily.values(for: $0.day).steps < 5000 }.map { $0.mood }
            if active.count >= 2, still.count >= 2, mean(active) - mean(still) >= 0.5 {
                out.append(CrossInsight(
                    id: "mind-steps", sources: [.symptoms, .metrics],
                    title: "More active days are better days",
                    detail: "Mood averages \(number(mean(active))) of 5 on days with 8,000+ steps, against \(number(mean(still))) under 5,000. Movement is working for you.",
                    effect: .helping, weight: 0.3, entities: ["metric:steps", "mind:mood"], usesSampleData: true,
                    charts: [InsightChart(title: "Steps, last 30 days", kind: .daily(dailySeries(.steps, from: since30, to: now)))]
                ))
            }
        }

        // The latest mood or anxiety check-in from the last 60 days.
        let since60 = calendar.date(byAdding: .day, value: -60, to: now) ?? now
        for kind in [MindLogKind.phq9, .gad7, .epds] {
            guard let entry = mind.latest(kind), entry.day >= since60, let check = MindCheck.check(kind) else { continue }
            let band = check.band(entry.score)
            let high = kind == .epds ? entry.score >= 13 : entry.score >= 10
            let low = kind == .epds ? entry.score < 10 : entry.score < 5
            guard high || low else { continue }
            out.append(CrossInsight(
                id: "mind-check-\(kind.rawValue)", sources: [.symptoms],
                title: high ? "Your \(check.short.lowercased()) check was \(band.title.lowercased())" : "Your \(check.short.lowercased()) check looks good",
                detail: "\(check.title): \(entry.score) of \(check.maxScore) on \(day(entry.day)). \(band.advice)",
                effect: high ? .watch : .helping, weight: high ? (entry.score >= 15 ? 1 : 0.7) : 0.25,
                entities: ["mind:mood"], usesSampleData: false
            ))
        }

        // Mood before and after a mental-health medicine started.
        if let rx = prescriptions.last(where: { $0.category == .mind && days(from: $0.createdAt, to: now) <= 120 }) {
            let before = moods.filter { $0.day < rx.createdAt && days(from: $0.day, to: rx.createdAt) <= 30 }.map { $0.mood }
            let after = moods.filter { $0.day >= rx.createdAt }.map { $0.mood }
            if before.count >= 3, after.count >= 3 {
                let change = mean(after) - mean(before)
                if abs(change) >= 0.5 {
                    out.append(CrossInsight(
                        id: "mind-rx-\(rx.fileID)", sources: [.prescriptions, .symptoms],
                        title: change > 0 ? "Your mood has lifted since starting \(name(of: rx))" : "Your mood is lower since starting \(name(of: rx))",
                        detail: "Mood averaged \(number(mean(before))) of 5 in the month before \(day(rx.createdAt)) and \(number(mean(after))) since." + (change > 0 ? " Keep taking it as prescribed." : " The first weeks can be up and down; tell your doctor, and don't stop it suddenly."),
                        effect: change > 0 ? .helping : .watch, weight: change > 0 ? 0.5 : 0.6,
                        entities: ["doc:\(rx.fileID)", "mind:mood"], usesSampleData: false
                    ))
                }
            }
        }

        // Low mood, with a result that can cause it.
        let lowMood = (recent.count >= 5 && mean(recent.map { $0.mood }) < 3) || (mind.latest(.phq9).map { $0.day >= since60 && $0.score >= 10 } ?? false)
        if lowMood {
            let tests = series(labs)
            for key in ["tsh", "vitamin d", "vitamin b12", "haemoglobin", "hemoglobin", "ferritin", "testosterone"] {
                guard let result = tests[key]?.last, result.value.flag != .normal else { continue }
                out.append(CrossInsight(
                    id: "mind-lab-\(key.replacingOccurrences(of: " ", with: "-"))", sources: [.labs, .symptoms],
                    title: "Low mood, and \(result.value.test) \(result.value.flag == .high ? "above" : "below") range",
                    detail: "\(result.value.test) was \(number(result.value.value)) \(result.value.unit) on \(day(result.date)). It can affect mood and energy, so it's worth raising with your doctor alongside how you've been feeling.",
                    effect: .watch, weight: 0.5, entities: ["test:\(key)", "doc:\(result.document.fileID)", "mind:mood"], usesSampleData: false,
                    charts: [InsightChart(title: "Latest result", kind: .ranges([result.value]))]
                ))
                break
            }
        }

        // Symptom notes on low-mood days.
        let lowDays = Set(recent.filter { $0.mood <= 2 }.map { calendar.startOfDay(for: $0.day) })
        if lowDays.count >= 2 {
            let onLow = notes.filter { $0.createdAt >= since30 && lowDays.contains(calendar.startOfDay(for: $0.createdAt)) && [.head, .stomach, .fatigue, .sleep].contains($0.category) }
            if onLow.count >= 2 {
                let areas = Set(onLow.map(\.category))
                out.append(CrossInsight(
                    id: "mind-notes", sources: [.symptoms],
                    title: { let list = areas.map { $0.title.lowercased() }.sorted().joined(separator: " and "); return list.prefix(1).uppercased() + list.dropFirst() + " notes come on your low days" }(),
                    detail: "\(onLow.count) notes fell on the \(lowDays.count) low-mood days in the last month. Body and mood often move together; easing one can help the other.",
                    effect: .watch, weight: 0.3, entities: Set(areas.map { "cat:\($0.rawValue)" }).union(["mind:mood"]), usesSampleData: false,
                    charts: [InsightChart(title: "Notes, last 30 days", kind: .timeline(timeline(notes, in: areas, from: since30, to: now)))]
                ))
            }
        }

        // Women-friendly: mood before a period.
        if person.womensHealthEnabled, (person.stage ?? .periods).tracksCycle {
            let cycle = CycleCache.summary
            if cycle.starts.count >= 2, moods.count >= 10 {
                func beforePeriod(_ date: Date) -> Bool { cycle.starts.contains { start in (1...5).contains(days(from: date, to: start)) } }
                let before = moods.filter { beforePeriod($0.day) }.map { $0.mood }
                let rest = moods.filter { !beforePeriod($0.day) }.map { $0.mood }
                if before.count >= 3, !rest.isEmpty, mean(rest) - mean(before) >= 0.8 {
                    out.append(CrossInsight(
                        id: "mind-cycle", sources: [.symptoms],
                        title: "Your mood dips before your period",
                        detail: "\(number(mean(before))) of 5 in the 5 days before a period, against \(number(mean(rest))) otherwise. That's PMS for many women; if it's severe enough to disrupt life, ask your doctor about PMDD.",
                        effect: .watch, weight: 0.3, entities: ["mind:mood"], usesSampleData: false, fromProfile: true
                    ))
                }
            }
        }

        // Alcohol from the profile, with low mood.
        if person.details.alcohol == .often, recent.count >= 5, mean(recent.map { $0.mood }) < 3.2 {
            out.append(CrossInsight(
                id: "mind-alcohol", sources: [.symptoms],
                title: "Alcohol most weeks, and a low month",
                detail: "Your mood has averaged \(number(mean(recent.map { $0.mood }))) of 5 over 30 days. Alcohol lifts mood for an hour and lowers it for days after; a few alcohol-free weeks often show the difference.",
                effect: .watch, weight: 0.3, entities: ["mind:mood"], usesSampleData: false, fromProfile: true
            ))
        }

        // Men-friendly: how low mood can show up in men.
        if person.mensHealthEnabled, let signs = mind.latest(.menSigns), signs.day >= since60, signs.score >= 7 {
            out.append(CrossInsight(
                id: "mind-men", sources: [.symptoms],
                title: "Signs of low mood showing up as anger, drinking or pulling away",
                detail: "\(signs.score) of 14 on \(day(signs.day)). In men, low mood often looks like this rather than sadness. Your doctor can help; it's a strong move, not a weak one.",
                effect: .watch, weight: 0.5, entities: ["mind:mood"], usesSampleData: false, fromProfile: true
            ))
        }
        return out
    }

    // MARK: Helpers

    static var calendar: Calendar { Day.calendar }

    static func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }

    static func days(from start: Date, to end: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
    }

    private static func span(_ count: Int) -> String {
        count >= 56 ? "\(Int((Double(count) / 30).rounded())) months" : (count >= 14 ? "\(count / 7) weeks" : "\(count) day\(count == 1 ? "" : "s")")
    }

    /// The first item's name, or the document's title.
    static func name(of prescription: MedicalDocument) -> String {
        prescription.items.first?.name ?? prescription.displayTitle
    }

    /// Lab results for one test across reports, oldest first.
    static func series(_ labs: [MedicalDocument]) -> [String: [(date: Date, value: LabValue, document: MedicalDocument)]] {
        var result: [String: [(date: Date, value: LabValue, document: MedicalDocument)]] = [:]
        for report in labs {
            for value in report.results {
                result[value.key, default: []].append((report.createdAt, value, report))
            }
        }
        return result
    }

    /// Whether moving from `first` to `last` heads into range, or stays in it.
    static func improved(_ first: LabValue, _ last: LabValue) -> Bool {
        if let high = last.high, first.value > high || last.value > high { return last.value < first.value }
        if let low = last.low, first.value < low || last.value < low { return last.value > first.value }
        return true
    }

    /// Average daily steps between two dates (sample data).
    static func averageSteps(from start: Date, to end: Date) -> Double {
        let count = max(days(from: start, to: end), 1)
        let values = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.map { SampleDaily.values(for: $0).steps }
        return values.reduce(0, +) / Double(max(values.count, 1))
    }

    /// Symptom categories a prescription is meant to help.
    private static func treats(_ category: DocumentCategory) -> Set<SymptomCategory> {
        switch category {
        case .infection, .ent: [.cold, .ent]
        case .allergy: [.allergy, .eyes, .ent]
        case .bones: [.ortho]
        case .eyes: [.eyes]
        case .mind: [.mood, .sleep]
        case .stomach: [.stomach]
        case .heart, .bloodPressure: [.chest]
        case .skin: [.skin]
        case .diabetes: [.fatigue]
        case .womensHealth: [.period]
        default: []
        }
    }

    /// Symptom categories a lab test can show up in.
    static func symptomsFor(test key: String) -> Set<SymptomCategory> {
        switch key {
        case "vitamin d", "vitamin b12", "haemoglobin", "hemoglobin", "tsh", "free t4", "hba1c", "fasting glucose": [.fatigue, .mood, .sleep]
        case "alt", "ast", "bilirubin": [.stomach, .fatigue]
        case "ldl", "total", "triglycerides": [.chest]
        default: []
        }
    }

    /// Tests a kind of prescription is known to affect, worth watching after it starts.
    private static func watchedTests(after category: DocumentCategory) -> Set<String> {
        switch category {
        case .heart: ["alt", "ast"]
        case .diabetes: ["vitamin b12", "creatinine"]
        case .bloodPressure: ["creatinine", "egfr"]
        default: []
        }
    }

    // MARK: Chart data

    static func dailySeries(_ metric: ProfileMetric, from start: Date, to end: Date, marked: Set<Date> = [], markedLabel: String? = nil, event: Date? = nil, eventLabel: String? = nil, averages: [ChartAverage] = []) -> ProfileSeries {
        let first = calendar.startOfDay(for: start)
        let count = max(days(from: first, to: end), 0)
        let points = (0...count)
            .compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
            .map { ProfilePoint(date: $0, value: metric.value(on: $0), marked: marked.contains($0)) }
        return ProfileSeries(metric: metric, points: points, markedLabel: markedLabel, event: event, eventLabel: eventLabel, averages: averages)
    }

    static func average(_ metric: ProfileMetric, label: String, from start: Date, to end: Date) -> ChartAverage {
        let first = calendar.startOfDay(for: start)
        let count = max(days(from: first, to: end), 1)
        let values = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }.map { metric.value(on: $0) }
        return ChartAverage(label: label, value: mean(values), start: first, end: end)
    }

    static func timeline(_ notes: [SymptomNote], in areas: Set<SymptomCategory>, from start: Date, to end: Date, event: Date? = nil, eventLabel: String? = nil) -> NoteTimeline {
        let marks = notes
            .filter { $0.createdAt >= start && $0.createdAt <= end && areas.contains($0.category) }
            .map { NoteMark(id: "\($0.createdAt.timeIntervalSince1970)-\($0.category.rawValue)", date: $0.createdAt, category: $0.category) }
        return NoteTimeline(start: start, end: end, notes: marks, event: event, eventLabel: eventLabel)
    }

    private static func labChange(_ change: Change) -> LabChange {
        LabChange(test: short(change.last), unit: change.last.unit, before: change.first.value, after: change.last.value, beforeDate: change.firstDate, afterDate: change.lastDate, low: change.last.low, high: change.last.high)
    }

    private static func labChart(_ group: [Change]) -> InsightChart? {
        guard let lead = group.first else { return nil }
        return InsightChart(
            title: "\(panel(lead.report)) before and after",
            note: "Shaded: normal range. Dashed: \(name(of: lead.prescription)) started.",
            kind: .labs(group.map(labChange), event: lead.prescription.createdAt, eventLabel: name(of: lead.prescription))
        )
    }

    // MARK: Rules

    /// A short test name: "LDL", "HDL", "Total cholesterol", "HbA1c".
    static func short(_ value: LabValue) -> String {
        value.key == "total" ? "Total cholesterol" : value.test.replacingOccurrences(of: " cholesterol", with: "")
    }

    /// "118", "5.8".
    static func number(_ value: Double) -> String {
        value.rounded() == value ? value.formatted(.number.precision(.fractionLength(0))) : value.formatted(.number.precision(.fractionLength(1)))
    }

    /// "A", "A and B", "A, B and C".
    static func list(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        return items.count == 1 ? last : items.dropLast().joined(separator: ", ") + " and " + last
    }

    /// A report's title without its tag: "HbA1c (Nov)" → "HbA1c".
    static func panel(_ report: MedicalDocument) -> String {
        report.displayTitle.components(separatedBy: " (").first ?? report.displayTitle
    }

    /// One test that moved between two reports, with a prescription for the same area in between.
    struct Change {
        let key: String
        let first: LabValue
        let last: LabValue
        let firstDate: Date
        let lastDate: Date
        let report: MedicalDocument
        let prescription: MedicalDocument
    }

    /// Changes grouped by prescription and latest report, so a panel reads as one finding.
    static func changes(labs: [MedicalDocument], prescriptions: [MedicalDocument]) -> [[Change]] {
        var groups: [String: [Change]] = [:]
        for (key, points) in series(labs) where points.count >= 2 {
            guard let first = points.first, let last = points.last else { continue }
            let area = last.document.category
            guard let rx = prescriptions.first(where: { $0.category == area && $0.createdAt > first.date && $0.createdAt < last.date }) else { continue }
            let change = Change(key: key, first: first.value, last: last.value, firstDate: first.date, lastDate: last.date, report: last.document, prescription: rx)
            groups["\(rx.fileID)-\(last.document.fileID)", default: []].append(change)
        }
        return groups.values
            .map { group in group.sorted { position(of: $0) < position(of: $1) } }
            .sorted { ($0.first?.lastDate ?? .distantPast) > ($1.first?.lastDate ?? .distantPast) }
    }

    /// Where a test sits in its report, to keep the report's own order.
    private static func position(of change: Change) -> Int {
        change.report.results.firstIndex { $0.key == change.key } ?? 0
    }

    static func entities(of group: [Change]) -> Set<String> {
        var set = Set(group.map { "test:\($0.key)" })
        if let lead = group.first {
            set.formUnion(["doc:\(lead.prescription.fileID)", "doc:\(lead.report.fileID)", "area:\(lead.report.category.rawValue)"])
        }
        return set
    }

    /// Labs ↔ Prescriptions: a panel that moved after a prescription for the same
    /// area, as one finding ("Lipid Profile better since Atorvastatin").
    private static func labsAndPrescriptions(_ groups: [[Change]]) -> [CrossInsight] {
        groups.compactMap { group -> CrossInsight? in
            guard let lead = group.first else { return nil }
            let rx = lead.prescription
            let better = group.filter { improved($0.first, $0.last) }.count
            let worse = group.count - better
            let still = group.filter { $0.last.flag != .normal }.map { short($0.last) }
            let moves = group.map { "\(short($0.last)) \(number($0.first.value)) → \(number($0.last.value))" }
            let verdict = worse == 0 ? "better" : (better == 0 ? "worse" : (better > worse ? "mostly better" : "mixed"))
            let ending = still.isEmpty ? "All in range now." : "\(list(still)) still out of range."
            return CrossInsight(
                id: "lab-rx-\(rx.fileID)-\(lead.report.fileID)",
                sources: [.labs, .prescriptions],
                title: "\(panel(lead.report)) \(verdict) since \(name(of: rx))",
                detail: "\(list(moves)) between \(day(lead.firstDate)) and \(day(lead.lastDate)). \(name(of: rx)) started on \(day(rx.createdAt)). \(ending)",
                effect: better > worse ? .helping : .watch,
                weight: better > worse ? min(1, 0.35 + 0.15 * Double(better)) : 0.6,
                entities: entities(of: group),
                usesSampleData: false,
                charts: [labChart(group)].compactMap { $0 }
            )
        }
    }

    /// Labs ↔ Prescriptions ↔ Daily Metrics: whether more activity could explain a
    /// panel that improved, or whether it lines up with the prescription alone.
    private static func labsAndMetrics(_ groups: [[Change]]) -> [CrossInsight] {
        var out: [CrossInsight] = []
        for group in groups {
            guard let lead = group.first,
                  [DocumentCategory.heart, .diabetes].contains(lead.report.category),
                  group.contains(where: { improved($0.first, $0.last) }) else { continue }
            let rx = lead.prescription
            let during = averageSteps(from: lead.firstDate, to: lead.lastDate)
            let before = averageSteps(from: calendar.date(byAdding: .day, value: -30, to: lead.firstDate) ?? lead.firstDate, to: lead.firstDate)
            let change = (during - before) / max(before, 1)
            let moved = change >= 0.05
            let monthBefore = calendar.date(byAdding: .day, value: -30, to: lead.firstDate) ?? lead.firstDate
            let steps = InsightChart(
                title: "Steps a day",
                note: "Lines: average in the month before the first test, and between the tests.",
                kind: .daily(dailySeries(.steps, from: monthBefore, to: lead.lastDate, event: rx.createdAt, eventLabel: name(of: rx), averages: [
                    average(.steps, label: "Before", from: monthBefore, to: lead.firstDate),
                    average(.steps, label: "Between tests", from: lead.firstDate, to: lead.lastDate),
                ]))
            )
            out.append(CrossInsight(
                id: "lab-steps-\(rx.fileID)-\(lead.report.fileID)",
                sources: [.labs, .prescriptions, .metrics],
                title: moved ? "You moved more as \(panel(lead.report)) improved" : "\(panel(lead.report)) improved with steps unchanged",
                detail: moved
                    ? "\(Int(during).formatted()) steps a day between the two tests, up from \(Int(before).formatted()) in the month before. Alongside \(name(of: rx)), that likely helped."
                    : "\(Int(during).formatted()) steps a day between the two tests, about the same as \(Int(before).formatted()) before, so the change lines up with \(name(of: rx)) rather than more activity.",
                effect: moved ? .helping : .neutral,
                weight: moved ? 0.5 : 0,
                entities: entities(of: group).union(["metric:steps"]),
                usesSampleData: true,
                charts: [steps, labChart(group)].compactMap { $0 }
            ))
        }
        return out
    }

    /// Prescriptions ↔ Symptoms: notes in the area a prescription treats, before and after it started.
    private static func prescriptionsAndSymptoms(prescriptions: [MedicalDocument], notes: [SymptomNote], now: Date) -> [CrossInsight] {
        var out: [CrossInsight] = []
        for rx in prescriptions {
            let areas = treats(rx.category)
            guard !areas.isEmpty, let windowStart = calendar.date(byAdding: .day, value: -14, to: rx.createdAt) else { continue }
            let windowEnd = min(now, calendar.date(byAdding: .day, value: 14, to: rx.createdAt) ?? now)
            let related = notes.filter { areas.contains($0.category) }
            let before = related.filter { $0.createdAt >= windowStart && $0.createdAt < rx.createdAt }
            let after = related.filter { $0.createdAt >= rx.createdAt && $0.createdAt <= windowEnd }
            guard !before.isEmpty || !after.isEmpty else { continue }
            let area = (before.first ?? after.first)?.category.title ?? "Related"
            let since = days(from: rx.createdAt, to: windowEnd)
            let tags = Set(["doc:\(rx.fileID)"]).union(areas.map { "cat:\($0.rawValue)" })
            let notesChart = InsightChart(
                title: "\(area) notes, 2 weeks either side",
                note: "Dashed: \(name(of: rx)) started.",
                kind: .timeline(timeline(notes, in: areas, from: windowStart, to: windowEnd, event: rx.createdAt, eventLabel: name(of: rx)))
            )
            if after.count < before.count, since >= 3 {
                out.append(CrossInsight(
                    id: "rx-symptoms-\(rx.fileID)",
                    sources: [.prescriptions, .symptoms],
                    title: "\(area) notes eased after \(name(of: rx))",
                    detail: "\(before.count) in the 2 weeks before it started on \(day(rx.createdAt)), \(after.count == 0 ? "none" : "\(after.count)") in the \(span(since)) since.",
                    effect: .helping,
                    weight: min(1, 0.4 + Double(before.count - after.count) * 0.2),
                    entities: tags,
                    usesSampleData: false,
                    charts: [notesChart]
                ))
            } else if after.count > before.count, after.count >= 2 {
                out.append(CrossInsight(
                    id: "rx-symptoms-\(rx.fileID)",
                    sources: [.prescriptions, .symptoms],
                    title: "\(area) notes kept coming after \(name(of: rx))",
                    detail: "\(after.count) since it started on \(day(rx.createdAt)), against \(before.count) in the 2 weeks before. Worth telling your doctor.",
                    effect: .watch,
                    weight: 0.6,
                    entities: tags,
                    usesSampleData: false,
                    charts: [notesChart]
                ))
            }
        }
        return out
    }

    /// Symptom areas a kind of prescription can cause as a side effect.
    private static func sideEffects(of category: DocumentCategory) -> Set<SymptomCategory> {
        switch category {
        case .bloodPressure: [.head, .fatigue]
        case .heart: [.ortho, .stomach]
        case .diabetes: [.stomach]
        case .infection: [.stomach, .skin]
        case .allergy: [.fatigue, .sleep]
        case .mind: [.sleep, .stomach]
        case .bones: [.stomach]
        default: []
        }
    }

    /// Prescriptions ↔ Symptoms: more notes in an area the medicine can cause as a
    /// side effect in the 2 weeks after it started than in the 2 weeks before.
    private static func possibleSideEffects(prescriptions: [MedicalDocument], notes: [SymptomNote], now: Date) -> [CrossInsight] {
        var out: [CrossInsight] = []
        for rx in prescriptions where days(from: rx.createdAt, to: now) <= 60 {
            let areas = sideEffects(of: rx.category).subtracting(treats(rx.category))
            guard !areas.isEmpty,
                  let windowEnd = calendar.date(byAdding: .day, value: 14, to: rx.createdAt),
                  let lookback = calendar.date(byAdding: .day, value: -14, to: rx.createdAt) else { continue }
            for category in areas.sorted(by: { $0.rawValue < $1.rawValue }) {
                let after = notes.filter { $0.category == category && $0.createdAt > rx.createdAt && $0.createdAt <= windowEnd }
                let before = notes.filter { $0.category == category && $0.createdAt >= lookback && $0.createdAt <= rx.createdAt }
                guard after.count >= 2, after.count > before.count else { continue }
                let since = max(days(from: rx.createdAt, to: min(now, windowEnd)), 1)
                out.append(CrossInsight(
                    id: "rx-side-\(rx.fileID)-\(category.rawValue)",
                    sources: [.prescriptions, .symptoms],
                    title: "More \(category.title.lowercased()) notes since \(name(of: rx))",
                    detail: "\(after.count) in the \(span(since)) since it started on \(day(rx.createdAt)), against \(before.isEmpty ? "none" : "\(before.count)") in the 2 weeks before. \(category.title) can be a side effect of this kind of medicine; tell your doctor if it keeps happening.",
                    effect: .watch,
                    weight: min(1, 0.4 + Double(after.count) * 0.15),
                    entities: ["doc:\(rx.fileID)", "cat:\(category.rawValue)"],
                    usesSampleData: false,
                    charts: [InsightChart(
                        title: "\(category.title) notes, before and after",
                        note: "Dashed: \(name(of: rx)) started.",
                        kind: .timeline(timeline(notes, in: [category], from: lookback, to: min(now, windowEnd), event: rx.createdAt, eventLabel: name(of: rx)))
                    )]
                ))
            }
        }
        return out
    }

    /// Days in the last 4 weeks with a symptom note, and the rest.
    private static func symptomDays(notes: [SymptomNote], now: Date) -> (notes: [SymptomNote], with: [Date], without: [Date], start: Date, end: Date)? {
        guard let start = calendar.date(byAdding: .day, value: -28, to: calendar.startOfDay(for: now)) else { return nil }
        let recent = notes.filter { $0.createdAt >= start && $0.category != .general }
        let with = Set(recent.map { calendar.startOfDay(for: $0.createdAt) })
        guard with.count >= 2 else { return nil }
        let all = (0..<28).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        return (recent, Array(with), all.filter { !with.contains($0) }, start, all.last ?? start)
    }

    static func mean(_ values: [Double]) -> Double {
        values.reduce(0, +) / Double(max(values.count, 1))
    }

    /// Symptoms ↔ Daily Metrics: sleep before symptom days against other nights.
    /// Reported either way: ruling sleep out is a finding too.
    private static func symptomsAndSleep(notes: [SymptomNote], now: Date) -> [CrossInsight] {
        guard let split = symptomDays(notes: notes, now: now) else { return [] }
        let withSleep = mean(split.with.map { SampleDaily.values(for: $0).sleep })
        let otherSleep = mean(split.without.map { SampleDaily.values(for: $0).sleep })
        let gap = otherSleep - withSleep
        let top = Dictionary(grouping: split.notes, by: \.category).max { $0.value.count < $1.value.count }
        let lead = (top?.value.count ?? 0) >= 2 ? (top?.key.title ?? "Symptoms") : "Symptoms"
        let tags = Set(["metric:sleep"] + split.notes.map { "cat:\($0.category.rawValue)" })
        let chart = InsightChart(
            title: "Sleep, last 4 weeks",
            note: "Highlighted: days you logged a symptom. Lines: the two averages.",
            kind: .daily(dailySeries(.sleep, from: split.start, to: split.end, marked: Set(split.with), markedLabel: "Symptom day", averages: [
                ChartAverage(label: "Symptom days", value: withSleep, start: split.start, end: split.end),
                ChartAverage(label: "Other days", value: otherSleep, start: split.start, end: split.end),
            ]))
        )
        if gap >= 0.25 {
            return [CrossInsight(
                id: "symptoms-sleep",
                sources: [.symptoms, .metrics],
                title: "\(lead) follow shorter nights",
                detail: "You slept \(HealthProfileEngine.hours(withSleep)) before the \(split.with.count) days you logged a symptom, against \(HealthProfileEngine.hours(otherSleep)) on other nights (last 4 weeks).",
                effect: .watch,
                weight: min(1, gap * 1.5),
                entities: tags,
                usesSampleData: true,
                charts: [chart]
            )]
        }
        return [CrossInsight(
            id: "symptoms-sleep",
            sources: [.symptoms, .metrics],
            title: "Sleep looks unrelated to your symptoms",
            detail: "You slept \(HealthProfileEngine.hours(withSleep)) before the \(split.with.count) days you logged a symptom, about the same as \(HealthProfileEngine.hours(otherSleep)) on other nights (last 4 weeks).",
            effect: .neutral,
            weight: 0,
            entities: tags,
            usesSampleData: true,
            charts: [chart]
        )]
    }

    /// Symptoms ↔ Daily Metrics: resting heart rate on symptom days against other days.
    private static func symptomsAndHeart(notes: [SymptomNote], now: Date) -> [CrossInsight] {
        guard let split = symptomDays(notes: notes, now: now) else { return [] }
        let withRate = mean(split.with.map { SampleDaily.values(for: $0).restingHeartRate })
        let otherRate = mean(split.without.map { SampleDaily.values(for: $0).restingHeartRate })
        let gap = withRate - otherRate
        guard gap >= 1.5 else { return [] }
        let chart = InsightChart(
            title: "Resting heart rate, last 4 weeks",
            note: "Highlighted: days you logged a symptom. Lines: the two averages.",
            kind: .daily(dailySeries(.heart, from: split.start, to: split.end, marked: Set(split.with), markedLabel: "Symptom day", averages: [
                ChartAverage(label: "Symptom days", value: withRate, start: split.start, end: split.end),
                ChartAverage(label: "Other days", value: otherRate, start: split.start, end: split.end),
            ]))
        )
        return [CrossInsight(
            id: "symptoms-heart",
            sources: [.symptoms, .metrics],
            title: "Resting heart rate runs higher on symptom days",
            detail: "\(Int(withRate.rounded())) bpm on the \(split.with.count) days you logged a symptom, against \(Int(otherRate.rounded())) on other days (last 4 weeks).",
            effect: .watch,
            weight: min(1, gap / 5),
            entities: Set(["metric:heart"] + split.notes.map { "cat:\($0.category.rawValue)" }),
            usesSampleData: true,
            charts: [chart]
        )]
    }

    /// Labs ↔ Symptoms: out-of-range results in a report and notes since in the
    /// areas they can affect, one finding per report.
    private static func labsAndSymptoms(labs: [MedicalDocument], notes: [SymptomNote], now: Date) -> [CrossInsight] {
        var out: [CrossInsight] = []
        var seen: Set<String> = []
        for report in labs.reversed() where days(from: report.createdAt, to: now) <= 180 {
            // A newer report of the same test replaces an older one.
            let flagged = report.results.filter { $0.flag != .normal && !seen.contains($0.key) && !symptomsFor(test: $0.key).isEmpty }
            seen.formUnion(report.results.map(\.key))
            guard !flagged.isEmpty else { continue }
            let areas = flagged.reduce(into: Set<SymptomCategory>()) { $0.formUnion(symptomsFor(test: $1.key)) }
            let since = notes.filter { areas.contains($0.category) && $0.createdAt >= report.createdAt }
            guard since.count >= 2 else { continue }
            let names = list(Set(since.map { $0.category.title.lowercased() }).sorted())
            let lead = flagged.count == 1 ? "\(flagged[0].flag == .low ? "Low" : "High") \(short(flagged[0]))" : "\(list(flagged.map(short))) out of range"
            out.append(CrossInsight(
                id: "lab-symptoms-\(report.fileID)",
                sources: [.labs, .symptoms],
                title: "\(lead), and \(since.count) \(names) notes since",
                detail: "\(list(flagged.map { "\(short($0)) \($0.display) (range \($0.range))" })) on \(day(report.createdAt)). That can play a part in how you feel; it's worth asking whether to retest.",
                effect: .watch,
                weight: min(1, 0.3 + Double(since.count) * 0.1),
                entities: Set(flagged.map { "test:\($0.key)" } + ["doc:\(report.fileID)"] + areas.map { "cat:\($0.rawValue)" }),
                usesSampleData: false,
                charts: [
                    InsightChart(title: "Against the normal range", note: "Green: normal range.", kind: .ranges(flagged)),
                    InsightChart(
                        title: "Related notes since \(day(report.createdAt))",
                        kind: .timeline(timeline(notes, in: areas, from: report.createdAt, to: now, event: report.createdAt, eventLabel: panel(report)))
                    ),
                ]
            ))
        }
        return out
    }

    /// Prescriptions ↔ Labs: a test a prescription is known to affect, out of range
    /// in a report after it started (statins and liver tests, metformin and B12…).
    private static func labsAfterPrescription(prescriptions: [MedicalDocument], labs: [MedicalDocument]) -> [CrossInsight] {
        var out: [CrossInsight] = []
        for rx in prescriptions {
            let watched = watchedTests(after: rx.category)
            guard !watched.isEmpty else { continue }
            for report in labs where report.createdAt > rx.createdAt && days(from: rx.createdAt, to: report.createdAt) <= 180 {
                for value in report.results where watched.contains(value.key) && value.flag != .normal {
                    var charts = [InsightChart(title: "\(short(value)) against the normal range", note: "Green: normal range.", kind: .ranges([value]))]
                    if let earlier = series(labs)[value.key]?.last(where: { $0.date < rx.createdAt }) {
                        let change = LabChange(test: short(value), unit: value.unit, before: earlier.value.value, after: value.value, beforeDate: earlier.date, afterDate: report.createdAt, low: value.low, high: value.high)
                        charts.append(InsightChart(title: "\(short(value)) before and after", note: "Dashed: \(name(of: rx)) started.", kind: .labs([change], event: rx.createdAt, eventLabel: name(of: rx))))
                    }
                    out.append(CrossInsight(
                        id: "rx-lab-\(rx.fileID)-\(value.key)",
                        sources: [.prescriptions, .labs],
                        title: "\(short(value)) \(value.flag == .high ? "above" : "below") range \(span(days(from: rx.createdAt, to: report.createdAt))) into \(name(of: rx))",
                        detail: "\(short(value)) was \(value.display) (range \(value.range)) on \(day(report.createdAt)). \(name(of: rx)) can affect it, so bring this up at your next visit rather than stopping anything yourself.",
                        effect: .watch,
                        weight: 0.7,
                        entities: ["doc:\(rx.fileID)", "doc:\(report.fileID)", "test:\(value.key)"],
                        usesSampleData: false,
                        charts: charts
                    ))
                }
            }
        }
        return out
    }

    /// Prescriptions ↔ Daily Metrics: steps before and after a prescription meant to get you moving or feeling better.
    private static func prescriptionsAndMetrics(prescriptions: [MedicalDocument], now: Date) -> [CrossInsight] {
        var out: [CrossInsight] = []
        for rx in prescriptions where [DocumentCategory.bones, .heart, .diabetes].contains(rx.category) {
            let since = days(from: rx.createdAt, to: now)
            guard since >= 5, let before = calendar.date(byAdding: .day, value: -min(since, 30), to: rx.createdAt) else { continue }
            let after = averageSteps(from: rx.createdAt, to: min(now, calendar.date(byAdding: .day, value: 30, to: rx.createdAt) ?? now))
            let earlier = averageSteps(from: before, to: rx.createdAt)
            let change = (after - earlier) / max(earlier, 1)
            guard abs(change) >= 0.06 else { continue }
            let windowEnd = min(now, calendar.date(byAdding: .day, value: 30, to: rx.createdAt) ?? now)
            let chart = InsightChart(
                title: "Steps a day",
                note: "Lines: average before and since. Dashed: \(name(of: rx)) started.",
                kind: .daily(dailySeries(.steps, from: before, to: windowEnd, event: rx.createdAt, eventLabel: name(of: rx), averages: [
                    ChartAverage(label: "Before", value: earlier, start: before, end: rx.createdAt),
                    ChartAverage(label: "Since", value: after, start: rx.createdAt, end: windowEnd),
                ]))
            )
            out.append(CrossInsight(
                id: "rx-steps-\(rx.fileID)",
                sources: [.prescriptions, .metrics],
                title: "Steps \(change > 0 ? "up" : "down") \(Int((abs(change) * 100).rounded()))% since \(name(of: rx))",
                detail: "\(Int(after).formatted()) a day since it started on \(day(rx.createdAt)), against \(Int(earlier).formatted()) before.",
                effect: change > 0 ? .helping : .watch,
                weight: min(1, abs(change) * 3),
                entities: ["doc:\(rx.fileID)", "metric:steps"],
                usesSampleData: true,
                charts: [chart]
            ))
        }
        return out
    }
}

// MARK: - Links to Edit profile

extension CrossProfile {
    /// The records read against what you've said about yourself: conditions
    /// against the tests and medicines that track them, allergies against
    /// prescriptions, family history against labs, sleep times, work and smoking
    /// against Daily Metrics, and injuries and migraine against symptom notes.
    private static func profileLinks(_ person: UserProfile, labs: [MedicalDocument], prescriptions: [MedicalDocument], notes: [SymptomNote], now: Date) -> [CrossInsight] {
        var out: [CrossInsight] = []
        let d = person.details
        let active = prescriptions.filter { ($0.endDate ?? .distantFuture) > now }
        let tests = series(labs)
        let sixMonthsAgo = calendar.date(byAdding: .month, value: -6, to: now) ?? now
        let fortnightAgo = calendar.date(byAdding: .day, value: -14, to: now) ?? now

        func latest(_ keys: [String]) -> (date: Date, value: LabValue, document: MedicalDocument)? {
            keys.compactMap { tests[$0]?.last }.max { $0.date < $1.date }
        }
        func describe(_ result: (date: Date, value: LabValue, document: MedicalDocument)) -> String {
            "\(short(result.value)) \(number(result.value.value)) \(result.value.unit) on \(day(result.date))"
        }
        func insight(_ id: String, _ sources: [HealthSource], _ title: String, _ detail: String, _ effect: CrossInsight.Effect, _ weight: Double, entities: Set<String> = [], sample: Bool = false, charts: [InsightChart] = []) -> CrossInsight {
            CrossInsight(id: "you-\(id)", sources: sources, title: title, detail: detail, effect: effect, weight: weight, entities: entities, usesSampleData: sample, charts: charts, fromProfile: true)
        }

        // Allergies against prescriptions: the most important one.
        for rx in active {
            for item in rx.items {
                guard let allergy = person.allergy(for: item.name) else { continue }
                out.append(insight(
                    "allergy-\(rx.fileID)-\(item.name)", [.prescriptions],
                    "\(item.name) was prescribed, and you've listed an allergy to \(allergy)",
                    "\(name(of: rx)) from \(day(rx.createdAt)) includes \(item.name). Check with your doctor or pharmacist before taking it, and tell them about the \(allergy.lowercased()) allergy.",
                    .watch, 1, entities: ["doc:\(rx.fileID)"]
                ))
            }
        }

        // Conditions against the tests that track them.
        let tracked: [(condition: HealthCondition, keys: [String], name: String)] = [
            (.diabetes, ["hba1c", "fasting glucose"], "Diabetes"),
            (.prediabetes, ["hba1c", "fasting glucose"], "Prediabetes"),
            (.highCholesterol, ["ldl", "triglycerides", "total"], "High cholesterol"),
            (.thyroid, ["tsh"], "Thyroid"),
        ]
        for entry in tracked where person.has(entry.condition) {
            guard let result = latest(entry.keys) else {
                out.append(insight(
                    "untested-\(entry.condition.rawValue)", [.labs],
                    "\(entry.name) is in your profile, but no \(entry.keys[0] == "tsh" ? "TSH" : entry.keys[0] == "ldl" ? "cholesterol" : "HbA1c") test is in your reports",
                    "Add your latest report so the Health Profile can see how it's going, or ask your doctor when it's due.",
                    .watch, 0.3
                ))
                continue
            }
            let entities: Set<String> = ["test:\(result.value.key)", "doc:\(result.document.fileID)"]
            let ranges = InsightChart(title: "Latest result", kind: .ranges([result.value]))
            if result.date < sixMonthsAgo {
                out.append(insight(
                    "stale-\(entry.condition.rawValue)", [.labs],
                    "\(entry.name) is in your profile; your last \(short(result.value)) was over 6 months ago",
                    "\(describe(result)). With \(entry.name.lowercased()), it's usually checked every 3 to 6 months: ask your doctor if a test is due.",
                    .watch, 0.35, entities: entities, charts: [ranges]
                ))
            } else if result.value.flag == .normal {
                out.append(insight(
                    "in-range-\(entry.condition.rawValue)", [.labs],
                    "\(entry.name) looks well managed: \(short(result.value)) is in range",
                    "\(describe(result)), within \(result.value.low.map(number) ?? "")–\(result.value.high.map(number) ?? "") \(result.value.unit).",
                    .helping, 0.6, entities: entities, charts: [ranges]
                ))
            } else {
                out.append(insight(
                    "out-of-range-\(entry.condition.rawValue)", [.labs],
                    "\(entry.name) is in your profile, and \(short(result.value)) is \(result.value.flag == .high ? "above" : "below") range",
                    "\(describe(result)). Worth going over with your doctor, along with your medicines and routine.",
                    .watch, 0.7, entities: entities, charts: [ranges]
                ))
            }
        }

        // High blood pressure against the medicines that treat it.
        if person.has(.highBloodPressure) {
            if let rx = active.first(where: { $0.category == .bloodPressure }) {
                out.append(insight(
                    "bp-treated", [.prescriptions],
                    "Your high blood pressure is being treated with \(name(of: rx))",
                    "Prescribed on \(day(rx.createdAt)). Taking it at the same time each day, and checking your blood pressure weekly, shows whether it's working.",
                    .helping, 0.4, entities: ["doc:\(rx.fileID)"]
                ))
            } else {
                out.append(insight(
                    "bp-untreated", [.prescriptions],
                    "High blood pressure is in your profile, with no blood-pressure medicine in your prescriptions",
                    "That's fine if it's managed with diet and exercise. If you do take a medicine for it, add the prescription so the Health Profile can follow it.",
                    .neutral, 0
                ))
            }
        }

        // Family history against labs.
        let family: [(condition: FamilyCondition, keys: [String], name: String)] = [
            (.diabetes, ["hba1c", "fasting glucose"], "Diabetes"),
            (.heartDisease, ["ldl", "triglycerides"], "Heart disease"),
        ]
        for entry in family where person.runs(entry.condition) {
            guard let result = latest(entry.keys) else { continue }
            let entities: Set<String> = ["test:\(result.value.key)", "doc:\(result.document.fileID)"]
            let high = result.value.flag == .high
            out.append(insight(
                "family-\(entry.condition.rawValue)", [.labs],
                high ? "\(entry.name) runs in your family, and \(short(result.value)) is above range" : "\(entry.name) runs in your family; \(short(result.value)) is in range so far",
                high ? "\(describe(result)). Family history raises the risk, so this is worth acting on early with your doctor." : "\(describe(result)). Keep testing once a year, since family history raises the risk.",
                high ? .watch : .helping, high ? 0.6 : 0.3, entities: entities,
                charts: [InsightChart(title: "Latest result", kind: .ranges([result.value]))]
            ))
        }

        // Body size against labs.
        if let bmi = person.bmi, bmi >= 25 || person.waistHigh, let result = latest(["triglycerides", "hba1c", "ldl"]), result.value.flag == .high {
            out.append(insight(
                "weight-labs", [.labs],
                "\(person.waistHigh ? "Your waist size" : "A BMI of \(number(bmi))") and \(short(result.value)) above range",
                "\(describe(result)). Carrying weight around the middle often goes with this, and losing even 5% of body weight tends to help both.",
                .watch, 0.5, entities: ["test:\(result.value.key)", "doc:\(result.document.fileID)"],
                charts: [InsightChart(title: "Latest result", kind: .ranges([result.value]))]
            ))
        }

        // Sleep times against how much you actually sleep (sample data for now).
        if let window = person.sleepWindow {
            let slept = average(.sleep, label: "Average sleep", from: fortnightAgo, to: now)
            let chart = InsightChart(
                title: "Sleep, last 2 weeks",
                note: "Your planned \(HealthProfileEngine.hours(window)) in bed against what you slept.",
                kind: .daily(dailySeries(.sleep, from: fortnightAgo, to: now, averages: [slept]))
            )
            let under = slept.value < window - 0.75
            out.append(insight(
                "sleep-window", [.metrics],
                under ? "You plan \(HealthProfileEngine.hours(window)) in bed but sleep \(HealthProfileEngine.hours(slept.value)) on average" : "You're sleeping close to your planned \(HealthProfileEngine.hours(window))",
                under ? "That's the last 2 weeks against your usual \(UserProfile.clock(d.bedtime ?? 0)) to \(UserProfile.clock(d.wakeTime ?? 0)). Late screens, caffeine and stress are the usual reasons the gap opens." : "\(HealthProfileEngine.hours(slept.value)) a night over the last 2 weeks, against \(UserProfile.clock(d.bedtime ?? 0)) to \(UserProfile.clock(d.wakeTime ?? 0)).",
                under ? .watch : .helping, under ? 0.4 : 0.3, entities: ["metric:sleep"], sample: true, charts: [chart]
            ))
        }

        // A desk job against steps.
        if d.work == .desk {
            let steps = average(.steps, label: "Average steps", from: fortnightAgo, to: now)
            let low = steps.value < 7000
            out.append(insight(
                "desk-steps", [.metrics],
                low ? "A desk job and \(Int(steps.value).formatted()) steps a day" : "A desk job, and still \(Int(steps.value).formatted()) steps a day",
                low ? "Long sitting adds up. A few minutes of walking every hour and a walk after dinner close the gap." : "You're keeping moving despite sitting at work: keep it up.",
                low ? .watch : .helping, low ? 0.4 : 0.3, entities: ["metric:steps"], sample: true,
                charts: [InsightChart(title: "Steps, last 2 weeks", kind: .daily(dailySeries(.steps, from: fortnightAgo, to: now, averages: [steps])))]
            ))
        }

        // Smoking against resting heart rate.
        if d.smoking?.smokesNow == true {
            let heart = average(.heart, label: "Average", from: fortnightAgo, to: now)
            out.append(insight(
                "smoking-heart", [.metrics],
                "You smoke, and your resting heart rate averages \(Int(heart.value.rounded())) bpm",
                "Smoking raises heart rate and blood pressure. Within weeks of cutting down, resting heart rate usually drops: it's the biggest single change for your heart.",
                .watch, heart.value > 72 ? 0.6 : 0.4, entities: ["metric:heart"], sample: true,
                charts: [InsightChart(title: "Resting heart rate, last 2 weeks", kind: .daily(dailySeries(.heart, from: fortnightAgo, to: now, averages: [heart])))]
            ))
        }

        // Injuries and migraine against symptom notes.
        let recent = notes.filter { $0.createdAt >= (calendar.date(byAdding: .day, value: -60, to: now) ?? now) }
        let words: [Injury: [String]] = [.lowerBack: ["back"], .knees: ["knee"], .shoulders: ["shoulder"], .wrists: ["wrist"], .ankles: ["ankle"], .neck: ["neck"]]
        for injury in (d.injuries ?? []).sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let keys = words[injury] else { continue }
            let matching = recent.filter { note in note.category == .ortho && keys.contains { note.text.lowercased().contains($0) } }
            guard !matching.isEmpty else { continue }
            out.append(insight(
                "injury-\(injury.rawValue)", [.symptoms],
                "\(matching.count) note\(matching.count == 1 ? "" : "s") about your \(injury.title.lowercased()) in 60 days",
                "Your profile lists a \(injury.title.lowercased()) problem, and it's come up in your notes, most recently on \(day(matching.map(\.createdAt).max() ?? now)). Your workout plan already works around it.",
                .watch, 0.3, entities: ["cat:ortho"],
                charts: [InsightChart(title: "Notes, last 60 days", kind: .timeline(timeline(notes, in: [.ortho], from: calendar.date(byAdding: .day, value: -60, to: now) ?? now, to: now)))]
            ))
        }
        if person.has(.migraine) {
            let heads = notes.filter { $0.category == .head && $0.createdAt >= (calendar.date(byAdding: .day, value: -30, to: now) ?? now) }
            if heads.count >= 2 {
                out.append(insight(
                    "migraine", [.symptoms],
                    "\(heads.count) headache notes in 30 days, with migraine in your profile",
                    "Noting sleep, meals and screen time on those days helps you and your doctor find the triggers.",
                    .watch, 0.4, entities: ["cat:head"],
                    charts: [InsightChart(title: "Headaches, last 30 days", kind: .timeline(timeline(notes, in: [.head], from: calendar.date(byAdding: .day, value: -30, to: now) ?? now, to: now)))]
                ))
            }
        }

        // Pregnancy against current medicines: context, not a score change.
        if person.isPregnant, !active.isEmpty {
            out.append(insight(
                "pregnancy-medicines", [.prescriptions],
                "You're pregnant and on \(active.count) prescription\(active.count == 1 ? "" : "s")",
                "\(list(active.map(name(of:)))). Check every medicine, including ones bought over the counter, with your doctor or pharmacist.",
                .neutral, 0, entities: Set(active.map { "doc:\($0.fileID)" })
            ))
        }

        if person.womensHealthEnabled {
            out += womensLinks(person, cycleDays: CycleCache.days, notes: notes, now: now, latest: latest, describe: describe, insight: insight)
        }
        if person.mensHealthEnabled {
            out += mensLinks(person, summary: MensSummary.build(MensCache.entries, details: person.details), bloodPressureMedicine: active.first(where: { $0.category == .bloodPressure }).map(name(of:)), notes: notes, now: now, latest: latest, describe: describe, insight: insight)
        }
        return out
    }

    /// Men's health read against the records: blood pressure against medicines,
    /// waist against blood sugar, PSA against the age line, getting up at night
    /// against sleep, a low mood check-in against tiredness and sleep notes, and
    /// testosterone against tiredness. Ids start "you-him-".
    private static func mensLinks(
        _ person: UserProfile,
        summary: MensSummary,
        bloodPressureMedicine: String?,
        notes: [SymptomNote],
        now: Date,
        latest: ([String]) -> (date: Date, value: LabValue, document: MedicalDocument)?,
        describe: ((date: Date, value: LabValue, document: MedicalDocument)) -> String,
        insight: (String, [HealthSource], String, String, CrossInsight.Effect, Double, Set<String>, Bool, [InsightChart]) -> CrossInsight
    ) -> [CrossInsight] {
        var out: [CrossInsight] = []
        let monthAgo = calendar.date(byAdding: .day, value: -30, to: now) ?? now

        // Blood pressure readings against blood pressure medicine.
        if let average = summary.average {
            let high = average.systolic >= 140 || average.diastolic >= 90
            if let medicine = bloodPressureMedicine {
                out.append(insight(
                    "him-bp-medicine", [.metrics, .prescriptions],
                    high ? "Blood pressure still high on \(medicine)" : "\(medicine) is keeping your blood pressure in check",
                    high ? "Your 14-day average is \(average.systolic)/\(average.diastolic), over 140/90 while on \(medicine). Take your readings to your doctor: the dose or medicine may need a change." : "Your 14-day average is \(average.systolic)/\(average.diastolic) while on \(medicine).",
                    high ? .watch : .helping, high ? 0.8 : 0.4, [], false, []
                ))
            } else if high {
                out.append(insight(
                    "him-bp-high", [.metrics],
                    "Your blood pressure is averaging \(average.systolic)/\(average.diastolic)",
                    "Over 140/90 across \(summary.readings.count) readings. Raised blood pressure has no symptoms but raises heart and stroke risk; see your doctor with these readings.",
                    .watch, 0.7, [], false, []
                ))
            }
        }

        // Waist against blood sugar.
        if let waist = summary.waistCm, waist >= 94 {
            if let sugar = latest(["hba1c", "fasting glucose"]) {
                let high = sugar.value.flag == .high
                out.append(insight(
                    "him-waist-sugar", [.metrics, .labs],
                    high ? "A \(Int(waist)) cm waist and \(sugar.value.test) above range" : "A \(Int(waist)) cm waist, with blood sugar in range",
                    high ? "\(describe(sugar)). Fat around the waist drives blood sugar up; losing even 5 cm helps both." : "\(describe(sugar)). Over 94 cm still raises the risk of diabetes over time, so it's worth bringing down.",
                    high ? .watch : .neutral, high ? 0.6 : 0.2, ["test:\(sugar.value.key)", "doc:\(sugar.document.fileID)"], false,
                    [InsightChart(title: "Latest result", kind: .ranges([sugar.value]))]
                ))
            } else {
                out.append(insight(
                    "him-waist-sugar", [.metrics],
                    "A \(Int(waist)) cm waist, and no blood sugar test yet",
                    "Over 94 cm raises the risk of diabetes. An HbA1c test shows where you stand.",
                    .watch, 0.3, [], false, []
                ))
            }
        }

        // PSA against the line for your age.
        if let psa = latest(["psa", "prostate specific antigen"]) {
            let line = MaleLabs.psaLimit(age: person.age)
            let high = psa.value.value > line
            out.append(insight(
                "him-psa", [.labs],
                high ? "PSA above the usual line for your age" : "PSA within the usual line for your age",
                high ? "\(describe(psa)); for your age the usual upper line is \(line.formatted()). A raised PSA has many causes, most not cancer: talk it through with your doctor." : "\(describe(psa)); the usual upper line for your age is \(line.formatted()).",
                high ? .watch : .helping, high ? 0.6 : 0.2, ["test:\(psa.value.key)", "doc:\(psa.document.fileID)"], false,
                [InsightChart(title: "Latest result", kind: .ranges([psa.value]))]
            ))
        }

        // Getting up at night against sleep (sample data until Apple Health).
        if let prostate = summary.prostate, prostate.night >= 2 {
            let since = calendar.date(byAdding: .day, value: -14, to: now) ?? now
            let sleep = (0..<14).compactMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: now)) }.map { SampleDaily.values(for: $0).sleep }
            let average = sleep.reduce(0, +) / Double(max(sleep.count, 1))
            out.append(insight(
                "him-night-sleep", [.symptoms, .metrics],
                "Up \(prostate.night == 5 ? "5 or more" : "\(prostate.night)") times a night, sleeping \(HealthProfileEngine.hours(average))",
                "Broken nights add up. Less fluid in the 2 hours before bed, and less evening caffeine and alcohol, often help; your doctor can check the prostate and treat it.",
                .watch, 0.4, ["metric:sleep"], true,
                [InsightChart(title: "Sleep, last 14 days", kind: .daily(dailySeries(.sleep, from: since, to: now)))]
            ))
        }

        // A low mood check-in against tiredness and sleep notes.
        if let mood = summary.mood, mood.score >= 3 {
            let related = notes.filter { $0.createdAt >= monthAgo && [.fatigue, .sleep, .mood].contains($0.category) }
            out.append(insight(
                "him-mood", [.symptoms],
                related.isEmpty ? "Your last mood check-in was low" : "A low mood check-in, and \(related.count) tiredness, sleep or mood notes",
                "Low mood often shows up as tiredness, poor sleep or irritability in men. It's common and treatable: your doctor is a good first step.",
                .watch, 0.6, Set(related.map { "cat:\($0.category.rawValue)" }), false, []
            ))
        }

        // Testosterone against tiredness.
        if let testosterone = latest(["testosterone"]), testosterone.value.value < 300 {
            let tired = notes.filter { $0.createdAt >= monthAgo && $0.category == .fatigue }.count
            out.append(insight(
                "him-testosterone", [.labs, .symptoms],
                "Testosterone below the men's range" + (tired > 0 ? ", with \(tired) tired-day notes" : ""),
                "\(describe(testosterone)); the men's range is 300 to 1000 ng/dL, best measured in the morning. A repeat morning test is the usual next step.",
                .watch, 0.5, ["test:\(testosterone.value.key)", "doc:\(testosterone.document.fileID)"], false,
                [InsightChart(title: "Latest result", kind: .ranges([testosterone.value]))]
            ))
        }
        return out
    }

    /// Women's health read against the records: symptoms around periods, heart
    /// rate across the cycle, heavy periods against iron, irregular cycles
    /// against PCOS and thyroid, haemoglobin in pregnancy, and hot flushes
    /// against sleep. Ids start "you-her-".
    private static func womensLinks(
        _ person: UserProfile,
        cycleDays: [CycleDay],
        notes: [SymptomNote],
        now: Date,
        latest: ([String]) -> (date: Date, value: LabValue, document: MedicalDocument)?,
        describe: ((date: Date, value: LabValue, document: MedicalDocument)) -> String,
        insight: (String, [HealthSource], String, String, CrossInsight.Effect, Double, Set<String>, Bool, [InsightChart]) -> CrossInsight
    ) -> [CrossInsight] {
        var out: [CrossInsight] = []
        let cycle = CycleSummary.build(cycleDays, now: now).softened(CycleOutlook.of(person))
        let stage = person.stage

        // Symptoms that cluster around periods (3 days before to 1 after a start).
        if cycle.starts.count >= 2 {
            let areas: [SymptomCategory] = [.head, .mood, .fatigue, .stomach]
            for area in areas {
                let all = notes.filter { $0.category == area }
                guard all.count >= 2 else { continue }
                let near = all.filter { note in cycle.starts.contains { start in
                    let gap = days(from: start, to: note.createdAt)
                    return gap >= -3 && gap <= 1
                } }
                guard near.count >= 2, Double(near.count) / Double(all.count) >= 0.5 else { continue }
                let first = cycle.starts.first ?? now
                out.append(insight(
                    "her-cycle-\(area.rawValue)", [.symptoms],
                    "Your \(area.title.lowercased()) notes cluster around your period",
                    "\(near.count) of \(all.count) \(area.title.lowercased()) notes came in the 3 days before or the first day of a period. Hormone shifts cause this for many women; tracking it helps your doctor, and planning ahead (rest, water, pain relief your doctor agrees) can take the edge off.",
                    .watch, 0.35, ["cat:\(area.rawValue)"], false,
                    [InsightChart(title: "Notes around periods", kind: .timeline(timeline(notes, in: [area], from: first, to: now)))]
                ))
            }
        }

        // Resting heart rate across the cycle (sample data until Apple Health).
        if cycle.starts.count >= 2 {
            let start = cycle.starts[cycle.starts.count - 2], next = cycle.starts[cycle.starts.count - 1]
            let length = days(from: start, to: next)
            let ovulation = max(length - 14, cycle.averagePeriod + 2)
            func mean(_ range: Range<Int>) -> Double {
                let values = range.compactMap { calendar.date(byAdding: .day, value: $0, to: start) }.map { SampleDaily.values(for: $0).restingHeartRate }
                return values.reduce(0, +) / Double(max(values.count, 1))
            }
            if cycle.averagePeriod < ovulation - 2, ovulation + 2 < length {
                let follicular = mean(cycle.averagePeriod..<(ovulation - 2))
                let luteal = mean((ovulation + 2)..<length)
                let difference = Int((luteal - follicular).rounded())
                if difference >= 1 {
                    out.append(insight(
                        "her-cycle-heart", [.metrics],
                        "Resting heart rate runs \(difference) bpm higher in the second half of your cycle",
                        "That's normal: progesterone after ovulation nudges heart rate and temperature up. Knowing it means a higher reading that week isn't a worry on its own.",
                        .neutral, 0, ["metric:heart"], true,
                        [InsightChart(title: "Last full cycle", kind: .daily(dailySeries(.heart, from: start, to: next, averages: [
                            average(.heart, label: "Before ovulation", from: calendar.date(byAdding: .day, value: cycle.averagePeriod, to: start) ?? start, to: calendar.date(byAdding: .day, value: ovulation - 2, to: start) ?? start),
                            average(.heart, label: "After ovulation", from: calendar.date(byAdding: .day, value: ovulation + 2, to: start) ?? start, to: next),
                        ])))]
                    ))
                }
            }
        }

        // Heavy periods against iron.
        if cycle.heavyDaysRecent >= 3 {
            if let result = latest(["haemoglobin", "hemoglobin", "ferritin"]) {
                let range = FemaleLabs.range(for: result.value.key, pregnant: stage == .pregnant)
                let low = range?.low.map { result.value.value < $0 } ?? (result.value.flag == .low)
                out.append(insight(
                    "her-heavy-iron", [.symptoms, .labs],
                    low ? "Heavy periods and low \(result.value.test.lowercased())" : "Heavy periods, but \(result.value.test.lowercased()) is in range",
                    low ? "\(cycle.heavyDaysRecent) heavy days in 90 days, and \(describe(result)). Heavy periods are the most common cause of low iron in women: worth asking your doctor about iron and about the bleeding itself." : "\(cycle.heavyDaysRecent) heavy days in 90 days; \(describe(result)). Keep an eye on tiredness, and recheck yearly.",
                    low ? .watch : .helping, low ? 0.7 : 0.3, ["test:\(result.value.key)", "doc:\(result.document.fileID)"], false,
                    [InsightChart(title: "Latest result", kind: .ranges([result.value]))]
                ))
            } else {
                out.append(insight(
                    "her-heavy-iron", [.symptoms],
                    "Heavy periods, and no haemoglobin test yet",
                    "\(cycle.heavyDaysRecent) heavy days in 90 days. A simple blood count shows whether they're lowering your iron.",
                    .watch, 0.35, [], false, []
                ))
            }
        }

        // Irregular cycles against PCOS and thyroid.
        if let irregular = cycle.irregular {
            if person.has(.pcos) {
                out.append(insight("her-irregular", [.symptoms], "Irregular cycles, with PCOS in your profile", "\(irregular). With PCOS, cycle changes are worth tracking for your doctor, along with sugar (HbA1c) and weight.", .watch, 0.5, [], false, []))
            } else if let tsh = latest(["tsh"]), tsh.value.flag != .normal {
                out.append(insight("her-irregular", [.symptoms, .labs], "Irregular cycles and TSH out of range", "\(irregular), and \(describe(tsh)). The thyroid often affects periods: bring both to your doctor.", .watch, 0.6, ["test:tsh", "doc:\(tsh.document.fileID)"], false, [InsightChart(title: "Latest result", kind: .ranges([tsh.value]))]))
            } else {
                out.append(insight("her-irregular", [.symptoms], "Your cycles are irregular", "\(irregular). Stress, travel and weight changes are common reasons; if it continues, a thyroid test and a chat about PCOS are worth it.", .watch, 0.3, [], false, []))
            }
        }

        // Haemoglobin in pregnancy.
        if stage == .pregnant, let hb = latest(["haemoglobin", "hemoglobin"]) {
            let low = hb.value.value < 11
            out.append(insight(
                "her-pregnancy-hb", [.labs],
                low ? "Haemoglobin is low for pregnancy" : "Haemoglobin is healthy for pregnancy",
                low ? "\(describe(hb)); in pregnancy it should be 11 or more. Your doctor may suggest iron." : "\(describe(hb)): 11 or more is the aim in pregnancy.",
                low ? .watch : .helping, low ? 0.7 : 0.4, ["test:\(hb.value.key)", "doc:\(hb.document.fileID)"], false,
                [InsightChart(title: "Latest result", kind: .ranges([hb.value]))]
            ))
        }

        // Hot flushes against sleep (sample data until Apple Health).
        if stage == .perimenopause || stage == .menopause {
            let since = calendar.date(byAdding: .day, value: -30, to: now) ?? now
            let flushDays = Set(cycleDays.filter { $0.day >= since && ($0.symptoms.contains(.hotFlush) || $0.symptoms.contains(.nightSweats)) }.map { calendar.startOfDay(for: $0.day) })
            if flushDays.count >= 3 {
                let all = (0..<30).compactMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: now)) }
                func sleep(_ list: [Date]) -> Double { list.map { SampleDaily.values(for: $0).sleep }.reduce(0, +) / Double(max(list.count, 1)) }
                let withFlush = sleep(all.filter { flushDays.contains($0) })
                let without = sleep(all.filter { !flushDays.contains($0) })
                let gap = without - withFlush
                out.append(insight(
                    "her-flush-sleep", [.symptoms, .metrics],
                    gap > 0.4 ? "You sleep \(HealthProfileEngine.hours(gap)) less on nights with hot flushes" : "Hot flushes, and your sleep is holding up",
                    "\(flushDays.count) days with hot flushes or night sweats in 30. A cool room, layers and less evening caffeine and alcohol help; your doctor has more options if they're disrupting your life.",
                    gap > 0.4 ? .watch : .neutral, gap > 0.4 ? 0.4 : 0, ["metric:sleep"], true,
                    [InsightChart(title: "Sleep, last 30 days", kind: .daily(dailySeries(.sleep, from: since, to: now)))]
                ))
            }
        }
        return out
    }
}
