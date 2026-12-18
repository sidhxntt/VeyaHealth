import Foundation
import SwiftData

// Reading the Health Profile's findings against each other. `CrossProfile` finds links between
// two sources; this file asks whether findings about the same thing agree, and says so when they
// don't. The rules decide and Care+ explains: everything here is fixed logic over the person's own
// records, the cards and Care+ both read its results, and nothing here is a medical judgment.
// Every rule, its thresholds and its wording are listed in docs/profile-rules.md; the question
// each one answers is in docs/profile-questions.md.

// MARK: - The dose log, for the profile

/// One medicine's doses on one day: how many were due and how many were logged as taken.
struct DoseDay: Hashable, Sendable {
    let day: Date
    let due: Int
    let taken: Int
}

/// A medicine from Medicines with its recent days.
struct DoseRecord: Hashable, Sendable {
    let name: String
    let days: [DoseDay]
}

/// The dose log of the last six months, kept for code that has no model context (the Health
/// Profile). Refreshed with the other caches (`ContentView.refreshDaily`, `CheckEngine.runInBackground`).
/// Today is left out: a dose due this evening isn't a missed dose at noon.
@MainActor
enum DoseCache {
    static private(set) var records: [DoseRecord] = []
    static let versionKey = "doses.version"
    /// How far back the profile reads doses.
    static let window = 180

    static func update(_ medications: [Medication], now: Date = .now) {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: now)
        var next: [DoseRecord] = []
        for medication in medications {
            guard !medication.times.isEmpty else { continue }
            var days: [DoseDay] = []
            for offset in 1...window {
                guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
                // Only the course's own doses that day (none before its first, see `Medication.dueTimes`).
                let key = Day.key(of: date, calendar: calendar)
                let due = medication.dueTimes(on: key)
                guard !due.isEmpty else { continue }
                let taken = due.filter { medication.log(at: $0, on: key)?.takenAt != nil }.count
                days.append(DoseDay(day: date, due: due.count, taken: taken))
            }
            if !days.isEmpty { next.append(DoseRecord(name: medication.name, days: days)) }
        }
        next.sort { $0.name < $1.name }
        guard next != records else { return }
        records = next
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: versionKey) + 1, forKey: versionKey)
    }

    static func refresh(in context: ModelContext) {
        update((try? context.fetch(FetchDescriptor<Medication>())) ?? [])
    }

    /// Replaces the log outright (tests).
    static func set(_ next: [DoseRecord]) {
        records = next
    }

    /// Doses due and taken between two dates for any of these medicine names; nil when none of
    /// them is in Medicines, so "not tracked" is never read as "not taken".
    static func adherence(of names: [String], from start: Date, to end: Date) -> (due: Int, taken: Int)? {
        let calendar = Day.calendar
        let first = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        let matching = records.filter { record in names.contains { Medication.namesMatch(record.name, $0) } }
        guard !matching.isEmpty else { return nil }
        var due = 0
        var taken = 0
        for record in matching {
            for day in record.days where day.day >= first && day.day <= last {
                due += day.due
                taken += day.taken
            }
        }
        return (due, taken)
    }
}

// MARK: - The score guard

/// Good findings never cancel one that needs a look. The score is still built from the links, and
/// then held: at most Good while a finding worth acting on stands, at most Fair while a serious one does.
@MainActor
enum ScoreGuard {
    /// The top of Fair.
    static let seriousCap = 69
    /// The top of Good.
    static let watchCap = 84
    /// A finding to watch counts as worth acting on from this weight.
    static let watchWeight = 0.5

    /// The ceiling these findings put on the score and the sentence that explains it; nil when nothing holds it.
    static func hold(for insights: [CrossInsight]) -> (cap: Int, text: String)? {
        let serious = insights.filter { $0.serious && $0.effect == .watch }
        if let first = serious.first {
            let text = serious.count == 1
                ? "Your score is held at Fair or below until this is sorted: \(first.title)."
                : "Your score is held at Fair or below while \(serious.count) findings need sorting first, starting with: \(first.title)."
            return (seriousCap, text)
        }
        let watching = insights.filter { $0.effect == .watch && $0.weight >= watchWeight }
        guard !watching.isEmpty else { return nil }
        let text = watching.count == 1
            ? "Your score can't read Excellent while one finding needs a look. The things going well don't cancel it out."
            : "Your score can't read Excellent while \(watching.count) findings need a look. The things going well don't cancel them out."
        return (watchCap, text)
    }
}

// MARK: - Findings read together

extension CrossProfile {
    /// A short night, as the other sleep links already count it.
    static let shortNight = 6.5
    /// A full night, as the mood link already counts it.
    static let fullNight = 7.0

    /// Everything this file adds: links that read two sources against each other, then what
    /// only shows once all the findings are side by side.
    static func readTogether(
        _ found: [CrossInsight],
        labs: [MedicalDocument],
        prescriptions: [MedicalDocument],
        notes: [SymptomNote],
        groups: [[Change]],
        now: Date
    ) -> [CrossInsight] {
        var added: [CrossInsight] = []
        added += tirednessLinks(labs: labs, notes: notes, now: now)
        added += feltAndMeasuredSleep(notes: notes, now: now)
        added += dosesAndLabs(groups)
        added += effortAndOutcome(labs: labs, now: now)
        added += moodTwoWays(MindSummary(entries: MindCache.entries.filter { $0.day <= now }), now: now)
        if MetricsData.shared.source == .none { added.removeAll(where: \.usesSampleData) }

        // Only findings that count can explain something away or be weighed against each other:
        // the demo account's sample numbers never do.
        let counting = (found + added).filter { MetricsData.shared.isReal || !$0.usesSampleData }
        let quiet = silentResults(labs: labs, covered: counting, now: now)
        let unexplained = unexplainedNotes(notes, covered: counting, now: now)
        let trades = tradeOffs(prescriptions: prescriptions, in: counting)
        let clusters = grouped(counting + quiet)
        return added + quiet + unexplained + trades + clusters
    }

    // MARK: Sleep, read honestly

    /// Sleep on the nights that have a reading of their own. A night with none is left out,
    /// never filled in from the night before, so missing data doesn't read as short or long sleep.
    static func recordedSleep(from start: Date, to end: Date) -> [Double] {
        let first = calendar.startOfDay(for: start)
        let count = max(days(from: first, to: end), 0)
        var nights: [Double] = []
        for offset in 0...count {
            guard let date = calendar.date(byAdding: .day, value: offset, to: first),
                  let hours = MetricsData.shared.exactDay(date)?.sleep, hours > 0 else { continue }
            nights.append(hours)
        }
        return nights
    }

    /// Short sleep over a stretch: under the short-night line, or three quarters of an hour
    /// under this person's own usual.
    static func sleepIsShort(recent: Double, usual: Double) -> Bool {
        recent < shortNight || recent <= usual - 0.75
    }

    // MARK: Tiredness: the tests that can cause it, against sleep

    /// Which way the two records point when someone keeps noting tiredness.
    enum TirednessReading: Equatable {
        /// Tests in range, sleep short: the tests don't explain it, sleep might.
        case sleepNotTests
        /// A test out of range, sleep fine: the test is the better lead.
        case testNotSleep
        /// Both: the records can't tell which.
        case either
        /// Neither: nothing in the records explains it.
        case neither
    }

    static func tirednessReading(testOutOfRange: Bool, sleepShort: Bool) -> TirednessReading {
        switch (testOutOfRange, sleepShort) {
        case (false, true): .sleepNotTests
        case (true, false): .testNotSleep
        case (true, true): .either
        case (false, false): .neither
        }
    }

    /// Labs ↔ Daily Metrics ↔ Symptoms: notes about tiredness, the newest result of every test
    /// that can show up as tiredness (`symptomsFor`), and sleep over the last fortnight against
    /// this person's usual. Says which way they point, including when they disagree.
    private static func tirednessLinks(labs: [MedicalDocument], notes: [SymptomNote], now: Date) -> [CrossInsight] {
        guard MetricsData.shared.source != .none,
              let monthAgo = calendar.date(byAdding: .day, value: -30, to: now),
              let fortnightAgo = calendar.date(byAdding: .day, value: -13, to: now),
              let usualEnd = calendar.date(byAdding: .day, value: -14, to: now),
              let usualStart = calendar.date(byAdding: .day, value: -70, to: now) else { return [] }
        let tired = notes.filter {
            $0.createdAt >= monthAgo && $0.createdAt <= now && ($0.category == .fatigue || HealthProfileEngine.mentionsFatigue($0.text))
        }
        guard tired.count >= 2 else { return [] }

        // The newest result of each test that can show up as tiredness, from the last 6 months.
        var results: [(date: Date, value: LabValue, document: MedicalDocument)] = []
        for (key, points) in series(labs) {
            guard symptomsFor(test: key).contains(.fatigue), let last = points.last, days(from: last.date, to: now) <= 180 else { continue }
            results.append(last)
        }
        guard !results.isEmpty else { return [] }
        results.sort { $0.value.test < $1.value.test }

        // At least a week of real nights, or there's nothing to weigh.
        let recent = recordedSleep(from: fortnightAgo, to: now)
        guard recent.count >= 7 else { return [] }
        let earlier = recordedSleep(from: usualStart, to: usualEnd)
        let knowsUsual = earlier.count >= 14
        let slept: Double = mean(recent)
        let usual: Double = knowsUsual ? mean(earlier) : HealthProfileEngine.sleepGoalHours

        let flagged = results.filter { $0.value.flag != .normal }
        let clear = results.filter { $0.value.flag == .normal }
        let reading = tirednessReading(testOutOfRange: !flagged.isEmpty, sleepShort: sleepIsShort(recent: slept, usual: usual))

        func describe(_ items: [(date: Date, value: LabValue, document: MedicalDocument)]) -> String {
            list(items.prefix(4).map { "\(short($0.value)) \($0.value.display) on \(day($0.date))" })
        }
        let nights = "\(HealthProfileEngine.hours(slept)) a night over the last 2 weeks"
        let against = knowsUsual ? "your usual \(HealthProfileEngine.hours(usual))" : "your \(HealthProfileEngine.hours(usual)) goal"
        let noted = "\(tired.count) notes about tiredness this month"
        let inRange = clear.count == 1 ? "in range" : "all in range"

        let title: String
        let detail: String
        let weight: Double
        switch reading {
        case .sleepNotTests:
            title = "Your tests don't explain the tiredness, but your sleep might"
            detail = "\(describe(clear)): \(inRange). You've slept \(nights), against \(against), with \(noted). These two records point different ways. A week back at your usual sleep would show which one matters."
            weight = 0.45
        case .testNotSleep:
            title = "Sleep looks fine, so \(list(flagged.prefix(2).map { short($0.value) })) is the better lead on your tiredness"
            detail = "\(describe(flagged)): out of range. You've slept \(nights), against \(against), with \(noted). Sleep doesn't look like the reason, so the result is worth taking to your doctor."
            weight = 0.5
        case .either:
            title = "Two possible reasons for your tiredness, and your records can't tell which"
            detail = "\(describe(flagged)): out of range. You've also slept \(nights), against \(against), with \(noted). Either could be behind it. Your doctor can look at the result; a week back at your usual sleep would show how much is sleep."
            weight = 0.5
        case .neither:
            title = "Nothing in your records explains the tiredness yet"
            detail = "\(describe(clear)): \(inRange), and you've slept \(nights), against \(against). You still have \(noted). The usual checks look clear, which is worth telling your doctor as it is."
            weight = 0.3
        }

        var tags: Set<String> = ["metric:sleep", "cat:fatigue"]
        for result in results {
            tags.insert("test:\(result.value.key)")
            tags.insert("doc:\(result.document.fileID)")
        }
        let sleepChart = InsightChart(
            title: "Sleep, last 2 weeks",
            note: "Line: your average, from the nights with a reading.",
            kind: .daily(dailySeries(.sleep, from: fortnightAgo, to: now, averages: [ChartAverage(label: "Average", value: slept, start: fortnightAgo, end: now)]))
        )
        let rangeChart = InsightChart(title: "Against the normal range", note: "Green: normal range.", kind: .ranges(results.prefix(6).map { $0.value }))
        return [CrossInsight(
            id: "labs-sleep", sources: [.labs, .metrics, .symptoms], title: title, detail: detail,
            effect: .watch, weight: weight, entities: tags, usesSampleData: true,
            charts: [sleepChart, rangeChart], reconciled: true
        )]
    }

    // MARK: Sleep as felt, against sleep as measured

    static let poorSleepWords = [
        "couldn't sleep", "could not sleep", "can't sleep", "cannot sleep", "barely slept", "hardly slept",
        "didn't sleep", "did not sleep", "no sleep", "slept badly", "slept poorly", "bad sleep", "poor sleep",
        "awake all night", "kept waking", "woke up tired", "insomnia", "restless night", "sleepless",
    ]

    static func mentionsPoorSleep(_ text: String) -> Bool {
        let lower = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        return poorSleepWords.contains { lower.contains($0) }
    }

    /// The notes that call the night bad on nights the reading calls full. A note is checked against
    /// the night before it and the night of it, and only counts when every reading there is a full night.
    static func mismatchedNights(_ notes: [(date: Date, text: String)], sleep: (Date) -> Double?) -> [(date: Date, hours: Double)] {
        notes.compactMap { note -> (date: Date, hours: Double)? in
            guard mentionsPoorSleep(note.text) else { return nil }
            let morning = calendar.startOfDay(for: note.date)
            let before = calendar.date(byAdding: .day, value: -1, to: morning) ?? morning
            let readings = [morning, before].compactMap { sleep($0) }.filter { $0 > 0 }
            guard let least = readings.min(), least >= fullNight else { return nil }
            return (note.date, least)
        }
    }

    /// Symptoms ↔ Daily Metrics: the person says they slept badly and the device says they slept
    /// long. Both can be true, and the card says so rather than calling sleep "unrelated".
    private static func feltAndMeasuredSleep(notes: [SymptomNote], now: Date) -> [CrossInsight] {
        guard MetricsData.shared.source != .none, let monthAgo = calendar.date(byAdding: .day, value: -30, to: now) else { return [] }
        let recent = notes.filter { $0.createdAt >= monthAgo && $0.createdAt <= now }.map { (date: $0.createdAt, text: $0.text) }
        let nights = mismatchedNights(recent, sleep: { MetricsData.shared.exactDay($0)?.sleep })
        guard nights.count >= 2 else { return [] }
        let source = MetricsData.shared.isReal ? "Apple Health" : "Daily Metrics"
        let typical: Double = mean(nights.map { $0.hours })
        let marked = Set(nights.map { calendar.startOfDay(for: $0.date) })
        return [CrossInsight(
            id: "sleep-felt", sources: [.symptoms, .metrics],
            title: "You noted poor sleep on \(nights.count) nights that \(source) counted as 7 hours or more",
            detail: "Your notes on \(list(nights.prefix(4).map { day($0.date) })) say the night was bad; \(source) recorded \(HealthProfileEngine.hours(typical)) on average for those nights. A device measures time asleep, not how rested you feel, so both can be true. How you felt is the part to tell your doctor.",
            effect: .neutral, weight: 0, entities: ["metric:sleep", "cat:sleep"], usesSampleData: true,
            charts: [InsightChart(
                title: "Sleep, last 30 days",
                note: "Highlighted: nights you noted as bad.",
                kind: .daily(dailySeries(.sleep, from: monthAgo, to: now, marked: marked, markedLabel: "Noted as bad"))
            )],
            reconciled: true
        )]
    }

    // MARK: What was prescribed, against what was taken

    /// What the dose log says about a panel that was tested again after a prescription.
    enum DoseReading: Equatable {
        /// Doses missed and the result no better: the result can't judge the medicine yet.
        case missedAndNoBetter
        /// Doses missed (or not logged) and the result better anyway.
        case missedButBetter
        /// Doses taken and the result no better: one for the doctor.
        case takenAndNoBetter
        /// Too few doses on record, or nothing that needs saying.
        case nothingToSay
    }

    static func doseReading(taken: Int, due: Int, improved: Bool) -> DoseReading {
        guard due >= 10 else { return .nothingToSay }
        let rate = Double(taken) / Double(due)
        if rate < 0.7 { return improved ? .missedButBetter : .missedAndNoBetter }
        if rate >= 0.9, !improved { return .takenAndNoBetter }
        return .nothingToSay
    }

    /// Labs ↔ Prescriptions ↔ the dose log: a panel tested before and after a prescription, read
    /// with how many of its doses were logged as taken in between.
    private static func dosesAndLabs(_ groups: [[Change]]) -> [CrossInsight] {
        var out: [CrossInsight] = []
        for group in groups {
            guard let lead = group.first else { continue }
            let rx = lead.prescription
            guard let doses = DoseCache.adherence(of: rx.items.map(\.name), from: rx.createdAt, to: lead.lastDate) else { continue }
            let better = group.filter { improved($0.first, $0.last) }.count
            let gotBetter = better > group.count - better
            let reading = doseReading(taken: doses.taken, due: doses.due, improved: gotBetter)
            guard reading != .nothingToSay else { continue }
            let percent = Int((Double(doses.taken) / Double(max(doses.due, 1)) * 100).rounded())
            let logged = "\(doses.taken) of \(doses.due) doses were logged as taken between \(day(rx.createdAt)) and \(day(lead.lastDate))"
            let title: String
            let detail: String
            let effect: CrossInsight.Effect
            let weight: Double
            switch reading {
            case .missedAndNoBetter:
                title = "\(panel(lead.report)) didn't improve, and \(percent)% of \(name(of: rx)) doses were logged"
                detail = "\(logged). The result can't show whether the medicine works until the doses are regular. Tell your doctor about the missed ones, so the next step isn't decided on a result that doesn't reflect the medicine."
                effect = .watch
                weight = 0.6
            case .missedButBetter:
                title = "\(panel(lead.report)) improved, though only \(percent)% of \(name(of: rx)) doses were logged"
                detail = "\(logged). Either doses were taken without being logged, or something else helped. Logging each dose for the next few weeks will make the next result easier to read."
                effect = .neutral
                weight = 0
            case .takenAndNoBetter:
                title = "\(percent)% of \(name(of: rx)) doses taken, and \(panel(lead.report)) still didn't improve"
                detail = "\(logged). You've taken it as prescribed, so this isn't about missed doses. It's one for your doctor to review."
                effect = .watch
                weight = 0.6
            case .nothingToSay:
                continue
            }
            out.append(CrossInsight(
                id: "doses-lab-\(rx.fileID)-\(lead.report.fileID)", sources: [.labs, .prescriptions],
                title: title, detail: detail, effect: effect, weight: weight,
                entities: entities(of: group), usesSampleData: false, reconciled: true
            ))
        }
        return out
    }

    // MARK: Effort, against outcome

    /// Labs ↔ Daily Metrics: a heart or sugar result that moved further out of range while steps
    /// went up. The existing steps link only speaks when a panel improved.
    private static func effortAndOutcome(labs: [MedicalDocument], now: Date) -> [CrossInsight] {
        guard MetricsData.shared.source != .none else { return [] }
        var byReport: [UUID: (report: MedicalDocument, changes: [LabChange], keys: [String])] = [:]
        for (key, points) in series(labs) where points.count >= 2 {
            let last = points[points.count - 1]
            let previous = points[points.count - 2]
            guard [DocumentCategory.heart, .diabetes].contains(last.document.category),
                  days(from: last.date, to: now) <= 180,
                  days(from: previous.date, to: last.date) >= 21,
                  last.value.flag != .normal,
                  last.value.value != previous.value.value,
                  !improved(previous.value, last.value) else { continue }
            let change = LabChange(
                test: short(last.value), unit: last.value.unit, before: previous.value.value, after: last.value.value,
                beforeDate: previous.date, afterDate: last.date, low: last.value.low, high: last.value.high
            )
            var entry = byReport[last.document.fileID] ?? (report: last.document, changes: [], keys: [])
            entry.changes.append(change)
            entry.keys.append(key)
            byReport[last.document.fileID] = entry
        }

        var out: [CrossInsight] = []
        for entry in byReport.values.sorted(by: { $0.report.createdAt > $1.report.createdAt }) {
            let changes = entry.changes.sorted { $0.test < $1.test }
            guard let lead = changes.first else { continue }
            let monthBefore = calendar.date(byAdding: .day, value: -30, to: lead.beforeDate) ?? lead.beforeDate
            let before: Double = averageSteps(from: monthBefore, to: lead.beforeDate)
            let during: Double = averageSteps(from: lead.beforeDate, to: lead.afterDate)
            guard before > 0, (during - before) / before >= 0.1 else { continue }
            let moves = changes.map { "\($0.test) \(number($0.before)) → \(number($0.after))" }
            let steps = InsightChart(
                title: "Steps a day",
                note: "Lines: average in the month before the first test, and between the tests.",
                kind: .daily(dailySeries(.steps, from: monthBefore, to: lead.afterDate, averages: [
                    average(.steps, label: "Before", from: monthBefore, to: lead.beforeDate),
                    average(.steps, label: "Between tests", from: lead.beforeDate, to: lead.afterDate),
                ]))
            )
            let results = InsightChart(title: "\(panel(entry.report)) before and after", note: "Shaded: normal range.", kind: .labs(changes, event: nil, eventLabel: nil))
            var tags = Set(entry.keys.map { "test:\($0)" })
            tags.insert("doc:\(entry.report.fileID)")
            tags.insert("metric:steps")
            out.append(CrossInsight(
                id: "effort-lab-\(entry.report.fileID)", sources: [.labs, .metrics],
                title: "You moved more, and \(list(changes.map(\.test))) still went the wrong way",
                detail: "\(Int(during).formatted()) steps a day between the two tests, up from \(Int(before).formatted()) in the month before, and \(list(moves)) between \(day(lead.beforeDate)) and \(day(lead.afterDate)). Walking more hasn't moved this number, so it's worth asking your doctor what else could be.",
                effect: .watch, weight: 0.5, entities: tags, usesSampleData: true,
                charts: [steps, results], reconciled: true
            ))
        }
        return out
    }

    // MARK: Mood, said two ways

    /// Mind: daily mood taps that read well next to a recent check-in that was high. The two
    /// measure the same thing differently, and the check-in asks more.
    static func moodTwoWays(_ mind: MindSummary, now: Date) -> [CrossInsight] {
        guard let monthAgo = calendar.date(byAdding: .day, value: -30, to: now) else { return [] }
        let moods = mind.days(30, now: now).compactMap { $0.mood }
        guard moods.count >= 7, mean(moods) >= 3.8 else { return [] }
        for kind in [MindLogKind.phq9, .gad7] {
            guard let entry = mind.latest(kind), entry.day >= monthAgo, entry.day <= now, entry.score >= 10,
                  let check = MindCheck.check(kind) else { continue }
            return [CrossInsight(
                id: "mind-two-ways", sources: [.symptoms],
                title: "Your daily moods read well, but your \(check.short.lowercased()) check was high",
                detail: "Your mood taps averaged \(number(mean(moods))) of 5 over \(moods.count) days, and your \(check.title) was \(entry.score) of \(check.maxScore) on \(day(entry.day)). A quick tap and a full check-in don't always agree, and the check-in asks more. It's the one to take to your doctor.",
                effect: .watch, weight: 0, entities: ["mind:mood"], usesSampleData: false, reconciled: true
            )]
        }
        return []
    }

    // MARK: A result nothing else mentions

    /// Labs: an out-of-range result (the newest of its test, last 6 months) that no other finding
    /// touches. Feeling fine and logging nothing must not make it disappear.
    static func silentResults(labs: [MedicalDocument], covered: [CrossInsight], now: Date) -> [CrossInsight] {
        let mentioned = Set(covered.flatMap(\.entities))
        var out: [CrossInsight] = []
        var seen: Set<String> = []
        for report in labs.reversed() where days(from: report.createdAt, to: now) <= 180 {
            let quiet = report.results.filter { $0.flag != .normal && !seen.contains($0.key) && !mentioned.contains("test:\($0.key)") }
            seen.formUnion(report.results.map(\.key))
            guard let first = quiet.first else { continue }
            let one = quiet.count == 1
            let listed = list(quiet.prefix(4).map { "\(short($0)) \($0.display) (range \($0.range))" })
            var tags = Set(quiet.map { "test:\($0.key)" })
            tags.insert("doc:\(report.fileID)")
            out.append(CrossInsight(
                id: "lab-silent-\(report.fileID)", sources: [.labs],
                title: one
                    ? "\(short(first)) is \(first.flag == .high ? "above" : "below") range, and nothing else in your records touches it"
                    : "\(quiet.count) results are out of range, and nothing else in your records touches them",
                detail: "\(listed) on \(day(report.createdAt)). No symptom note, medicine or condition in your records connects to \(one ? "it" : "them"). Many results give no sign you can feel, so feeling fine doesn't settle it: show \(one ? "it" : "them") to your doctor.",
                effect: .watch, weight: min(0.7, 0.4 + 0.1 * Double(quiet.count - 1)), entities: tags, usesSampleData: false,
                charts: [InsightChart(title: "Against the normal range", note: "Green: normal range.", kind: .ranges(Array(quiet.prefix(6))))],
                reconciled: true
            ))
        }
        return out
    }

    // MARK: Notes nothing explains

    /// The kinds of note the profile has rules for, so "nothing explains it" means something was looked for.
    static let explainable: Set<SymptomCategory> = [.head, .chest, .stomach, .ortho, .skin, .fatigue, .sleep, .mood]

    /// Symptoms: four or more notes of one kind in 30 days with no finding that moves with them.
    /// Said plainly, rather than reaching for the nearest coincidence.
    static func unexplainedNotes(_ notes: [SymptomNote], covered: [CrossInsight], now: Date) -> [CrossInsight] {
        guard let monthAgo = calendar.date(byAdding: .day, value: -30, to: now) else { return [] }
        let explained = Set(covered.filter { $0.effect != .neutral }.flatMap(\.entities))
        let recent = notes.filter { $0.createdAt >= monthAgo && $0.createdAt <= now && explainable.contains($0.category) }
        let byArea = Dictionary(grouping: recent, by: \.category)
        var out: [CrossInsight] = []
        for area in byArea.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard let areaNotes = byArea[area], areaNotes.count >= 4, !explained.contains("cat:\(area.rawValue)") else { continue }
            let latest = areaNotes.map(\.createdAt).max() ?? now
            out.append(CrossInsight(
                id: "unexplained-\(area.rawValue)", sources: [.symptoms],
                title: "Nothing in your records explains your \(areaName(area)) notes yet",
                detail: "\(areaNotes.count) notes in 30 days, most recently on \(day(latest)). None of your other records moves with them so far, so there's nothing to connect them to. That's worth telling your doctor as it is: \(areaNotes.count) in a month, with no pattern found.",
                effect: .watch, weight: 0.3, entities: ["cat:\(area.rawValue)"], usesSampleData: false,
                charts: [InsightChart(title: "\(area.title) notes, last 30 days", kind: .timeline(timeline(notes, in: [area], from: monthAgo, to: now)))],
                reconciled: true
            ))
        }
        return out
    }

    // MARK: One medicine, two effects

    /// A finding that a prescription is helping and another that needs watching about the same
    /// prescription are one trade-off, shown as one.
    static func tradeOffs(prescriptions: [MedicalDocument], in found: [CrossInsight]) -> [CrossInsight] {
        var out: [CrossInsight] = []
        for rx in prescriptions {
            let tag = "doc:\(rx.fileID)"
            let about = found.filter { $0.entities.contains(tag) && !$0.reconciled }
            guard let good = about.first(where: { $0.effect == .helping }),
                  let bad = about.first(where: { $0.effect == .watch }) else { continue }
            out.append(CrossInsight(
                id: "tradeoff-\(rx.fileID)",
                sources: Array(Set(good.sources + bad.sources)).sorted { $0.rawValue < $1.rawValue },
                title: "\(name(of: rx)) is helping one thing while another needs watching",
                detail: "Helping: \(good.title). To watch: \(bad.title). These are two sides of one medicine, so tell your doctor both together, and don't stop or change it yourself.",
                effect: .watch, weight: 0, entities: good.entities.union(bad.entities),
                usesSampleData: good.usesSampleData || bad.usesSampleData, reconciled: true
            ))
        }
        return out
    }

    // MARK: Small findings that add up

    /// The parts of the body a finding is about, from its own tags and the tests-to-symptoms table.
    static func areas(of insight: CrossInsight) -> Set<SymptomCategory> {
        var areas: Set<SymptomCategory> = []
        for tag in insight.entities {
            if tag.hasPrefix("cat:"), let area = SymptomCategory(rawValue: String(tag.dropFirst(4))) { areas.insert(area) }
            if tag.hasPrefix("test:") { areas.formUnion(symptomsFor(test: String(tag.dropFirst(5)))) }
            if tag == "metric:heart" { areas.insert(.chest) }
            if tag == "metric:sleep" { areas.insert(.sleep) }
        }
        return areas
    }

    static func areaName(_ area: SymptomCategory) -> String {
        switch area {
        case .chest: "heart"
        case .fatigue: "energy"
        case .head: "headache"
        case .ortho: "muscle and joint"
        default: area.title.lowercased()
        }
    }

    /// Three or more findings to watch, from at least two sources, about the same part of the
    /// body: shown together, with no judgment on how urgent they are. Only the fullest group, so
    /// one set of findings isn't said twice under two names.
    static func grouped(_ found: [CrossInsight]) -> [CrossInsight] {
        var byArea: [SymptomCategory: [CrossInsight]] = [:]
        for insight in found where insight.effect == .watch && insight.weight > 0 {
            let touched = areas(of: insight)
            guard !touched.isEmpty, touched.count <= 3 else { continue }
            for area in touched { byArea[area, default: []].append(insight) }
        }
        let full = byArea.filter { $0.value.count >= 3 && Set($0.value.flatMap(\.sources)).count >= 2 }
        guard let best = full.max(by: { ($0.value.count, $1.key.rawValue) < ($1.value.count, $0.key.rawValue) }) else { return [] }
        let members = best.value.sorted { $0.weight > $1.weight }
        var tags: Set<String> = []
        for member in members { tags.formUnion(member.entities) }
        return [CrossInsight(
            id: "group-\(best.key.rawValue)",
            sources: Array(Set(members.flatMap(\.sources))).sorted { $0.rawValue < $1.rawValue },
            title: "\(members.count) findings are about your \(areaName(best.key)): worth showing your doctor together",
            detail: members.prefix(4).map { "\($0.title)." }.joined(separator: " ") + " Each is listed on its own below. Together they're one conversation, so take all of them to the same appointment.",
            effect: .watch, weight: 0, entities: tags,
            usesSampleData: members.contains(where: \.usesSampleData), reconciled: true
        )]
    }
}
