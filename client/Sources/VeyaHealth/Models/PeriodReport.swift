import Foundation

/// A week or a month, starting Monday or the 1st.
struct ReportPeriod: Hashable {
    enum Length: String, Hashable { case week, month }

    let length: Length
    /// The first day.
    let start: Date

    static func current(_ length: Length, now: Date = .now) -> ReportPeriod {
        var calendar = Day.calendar
        calendar.firstWeekday = 2
        let start: Date = switch length {
        case .week: calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        case .month: calendar.dateInterval(of: .month, for: now)?.start ?? calendar.startOfDay(for: now)
        }
        return ReportPeriod(length: length, start: start)
    }

    /// The day after the last day.
    var end: Date {
        Day.calendar.date(byAdding: length == .week ? .weekOfYear : .month, value: 1, to: start) ?? start
    }

    func shifted(_ by: Int) -> ReportPeriod {
        ReportPeriod(length: length, start: Day.calendar.date(byAdding: length == .week ? .weekOfYear : .month, value: by, to: start) ?? start)
    }

    var isCurrent: Bool { Date.now >= start && Date.now < end }

    /// "10–16 Nov 2026" or "November 2026".
    var title: String {
        switch length {
        case .week:
            let last = Day.calendar.date(byAdding: .day, value: -1, to: end) ?? end
            return "\(start.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated).year()))"
        case .month:
            return start.formatted(.dateTime.month(.wide).year())
        }
    }

    /// Days so far in the period (not past today).
    var days: [Date] {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: .now)
        var out: [Date] = []
        var day = start
        while day < end, day <= today {
            out.append(day)
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? end
        }
        return out
    }

    func contains(_ date: Date) -> Bool { date >= start && date < end }
}

/// What happened in a week or a month, across every part of the app.
@MainActor
struct PeriodReport {
    struct Adherence: Identifiable { let name: String; let taken: Int; let due: Int; var id: String { name } }
    struct ChallengeLine: Identifiable { let title: String; let kept: Int; let logged: Int; var id: String { title } }
    struct CheckInLine: Identifiable { let text: String; let count: Int; let summary: String; var id: String { text } }
    struct CheckLine: Identifiable { let text: String; let days: Int; var id: String { text } }
    struct ReportLine: Identifiable { let title: String; let date: Date; let flagged: [String]; var id: String { "\(title)\(date)" } }

    let period: ReportPeriod
    let dayCount: Int

    // Score
    let scores: [ScoreSnapshot]
    var averageScore: Int? { scores.isEmpty ? nil : Int((Double(scores.map(\.score).reduce(0, +)) / Double(scores.count)).rounded()) }
    var scoreChange: Int? { guard let first = scores.first, let last = scores.last, scores.count > 1 else { return nil }; return last.score - first.score }

    // Medicines
    let adherence: [Adherence]
    var dosesDue: Int { adherence.map(\.due).reduce(0, +) }
    var dosesTaken: Int { adherence.map(\.taken).reduce(0, +) }

    // Workouts
    let workoutsDone: Int
    let workoutsPlanned: Int

    // Challenges, goals, checks
    let challenges: [ChallengeLine]
    let checkIns: [CheckInLine]
    let checks: [CheckLine]

    // Symptoms
    let notes: [SymptomNote]
    let symptomFreeDays: Int
    var byCategory: [(SymptomCategory, Int)] {
        Dictionary(grouping: notes, by: \.category).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
    }

    // Records
    let reports: [ReportLine]
    let started: [(name: String, date: Date)]
    let doseChanges: [RecordTrends.DoseChange]

    // Cycle (Women-friendly): nil when off or nothing was logged in the period.
    struct CycleLine {
        let starts: [Date]
        let periodDays: Int
        let heavyDays: Int
        let loggedDays: Int
        /// The most-logged body symptoms, with counts.
        let symptoms: [(BodySymptom, Int)]
    }
    let cycle: CycleLine?

    // Men's health (Men-friendly): nil when off or nothing was logged in the period.
    struct MenLine {
        let readings: Int
        let average: (systolic: Int, diastolic: Int)?
        let high: Int
        let waist: Double?
        let mood: Int?
        let prostate: Int?
    }
    let men: MenLine?

    // Mindfulness: nil when nothing was logged in the period.
    struct MindLine {
        let moodDays: Int
        let average: Double?
        let lowDays: Int
        let tags: [String]
        /// Check-ins taken: short name, score, max and band.
        let checks: [(name: String, score: Int, max: Int, band: String)]
        let journal: Int
        let gratitude: Int
        let boosters: Int
    }
    let mind: MindLine?

    // Metrics (sample data)
    let sleep: Double
    let steps: Double
    let heart: Double

    init(
        period: ReportPeriod,
        snapshots: [ScoreSnapshot],
        notes: [SymptomNote],
        documents: [MedicalDocument],
        medications: [Medication],
        plan: WorkoutPlan?,
        challenges: [PersonalChallenge],
        goals: [PersonalGoal],
        cycleDays: [CycleDay] = [],
        cycleStarts: [Date] = [],
        mensEntries: [MensEntry] = [],
        mindEntries: [MindEntry] = []
    ) {
        let calendar = Day.calendar
        let days = period.days
        self.period = period
        dayCount = days.count
        // Stored days are day keys (see `Day`): compared as local dates.
        scores = snapshots.filter { period.contains(Day.local($0.day)) }.sorted { $0.day < $1.day }

        adherence = medications.filter { $0.schedule != .asNeeded }.compactMap { medication in
            var due = 0, taken = 0
            for day in days where day >= Day.local(medication.startDate, calendar: calendar) {
                let key = Day.key(of: day, calendar: calendar)
                let times = medication.dueTimes(on: key)
                due += times.count
                taken += times.filter { medication.log(at: $0, on: key)?.takenAt != nil }.count
            }
            return due == 0 ? nil : Adherence(name: medication.name, taken: taken, due: due)
        }

        if let plan {
            let planStart = Day.local(plan.startDate, calendar: calendar)
            workoutsPlanned = days.filter { $0 >= planStart && plan.session(on: Day.key(of: $0, calendar: calendar)) != nil }.count
            workoutsDone = plan.logs.filter { $0.done && period.contains(Day.local($0.day)) }.count
        } else {
            workoutsPlanned = 0
            workoutsDone = 0
        }

        self.challenges = challenges.compactMap { challenge in
            let logs = challenge.logs.filter { period.contains(Day.local($0.date)) }
            return logs.isEmpty ? nil : ChallengeLine(title: challenge.title, kept: logs.filter(\.kept).count, logged: logs.count)
        }

        checkIns = goals.compactMap { goal in
            guard let checkIn = goal.checkIn else { return nil }
            let logs = goal.logs.filter { period.contains(Day.local($0.day)) }
            guard !logs.isEmpty else { return nil }
            let summary: String = switch checkIn {
            case .rating: "average \((logs.map(\.value).reduce(0, +) / Double(logs.count)).formatted(.number.precision(.fractionLength(0...1)))) of 5"
            case .done: "done on \(logs.filter { $0.value >= 1 }.count) of \(logs.count)"
            }
            return CheckInLine(text: goal.text, count: logs.count, summary: summary)
        }

        // The marks are Gregorian dates (CheckEngine.dayStamp), whatever calendar the phone shows.
        let formatter = DateFormatter()
        formatter.calendar = Day.calendar
        formatter.timeZone = Day.calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        checks = goals.filter { $0.kind == .check }.compactMap { goal in
            let fired = CheckEngine.firedDays(goal).compactMap { formatter.date(from: $0) }.filter { period.contains($0) }
            return fired.isEmpty ? nil : CheckLine(text: goal.text, days: Set(fired).count)
        }

        self.notes = notes.filter { period.contains($0.createdAt) }.sorted { $0.createdAt < $1.createdAt }
        let noted = Set(self.notes.map { calendar.startOfDay(for: $0.createdAt) })
        symptomFreeDays = days.filter { !noted.contains($0) }.count

        reports = documents.counted.filter { $0.kind == .labReport && period.contains($0.createdAt) }
            .sorted { $0.createdAt < $1.createdAt }
            .map { report in
                ReportLine(title: report.displayTitle, date: report.createdAt, flagged: report.results.filter { $0.flag != .normal }.map {
                    "\($0.test) \($0.value.formatted(.number.precision(.fractionLength(0...1)))) \($0.unit) (\($0.flag == .high ? "high" : "low"))"
                })
            }
        started = documents.counted.filter { $0.kind == .prescription && period.contains($0.createdAt) }
            .sorted { $0.createdAt < $1.createdAt }
            .map { (name: $0.items.first?.name ?? $0.displayTitle, date: $0.createdAt) }
        doseChanges = RecordTrends.prescriptions(in: documents).changes.filter { period.contains($0.date) }

        let logged = cycleDays.filter { period.contains($0.day) }
        if logged.isEmpty {
            cycle = nil
        } else {
            var counts: [BodySymptom: Int] = [:]
            for day in logged { for symptom in day.symptoms { counts[symptom, default: 0] += 1 } }
            cycle = CycleLine(
                starts: cycleStarts.filter { period.contains($0) },
                periodDays: logged.filter { $0.flow.isPeriod }.count,
                heavyDays: logged.filter { $0.flow == .heavy }.count,
                loggedDays: Set(logged.map { calendar.startOfDay(for: $0.day) }).count,
                symptoms: counts.sorted { $0.value > $1.value }.prefix(4).map { ($0.key, $0.value) }
            )
        }

        let mine = mensEntries.filter { period.contains($0.day) }
        if mine.isEmpty {
            men = nil
        } else {
            let pressure = mine.filter { $0.kind == .bloodPressure && $0.values.count >= 2 }
            let average: (systolic: Int, diastolic: Int)? = pressure.isEmpty ? nil : (
                systolic: Int((pressure.map { $0.values[0] }.reduce(0, +) / Double(pressure.count)).rounded()),
                diastolic: Int((pressure.map { $0.values[1] }.reduce(0, +) / Double(pressure.count)).rounded())
            )
            men = MenLine(
                readings: pressure.count,
                average: average,
                high: pressure.filter { $0.values[0] >= 140 || $0.values[1] >= 90 }.count,
                waist: mine.last(where: { $0.kind == .waist })?.values.first,
                mood: mine.last(where: { $0.kind == .mood }).map { Int($0.values.prefix(2).reduce(0, +)) },
                prostate: mine.last(where: { $0.kind == .prostate }).map { Int($0.values.prefix(7).reduce(0, +)) }
            )
        }

        let mindHere = mindEntries.filter { period.contains($0.day) }
        if mindHere.isEmpty {
            mind = nil
        } else {
            let moods = mindHere.filter { $0.kind == .mood && !$0.values.isEmpty }
            var tagCounts: [String: Int] = [:]
            for entry in moods { for tag in entry.tags { tagCounts[tag, default: 0] += 1 } }
            let checks: [(name: String, score: Int, max: Int, band: String)] = mindHere.compactMap { entry in
                guard let check = MindCheck.check(entry.kind) else { return nil }
                return (check.short, entry.score, check.maxScore, check.band(entry.score).title)
            }
            mind = MindLine(
                moodDays: Set(moods.map { calendar.startOfDay(for: $0.day) }).count,
                average: moods.isEmpty ? nil : moods.map { $0.values[0] }.reduce(0, +) / Double(moods.count),
                lowDays: moods.filter { $0.values[0] <= 2 }.count,
                tags: tagCounts.sorted { $0.value > $1.value }.prefix(3).map { $0.key },
                checks: checks,
                journal: mindHere.filter { $0.kind == .journal && !$0.tags.contains("Tomorrow") }.count,
                gratitude: mindHere.filter { $0.kind == .gratitude }.count,
                boosters: mindHere.filter { $0.kind == .booster }.count
            )
        }

        let readings = days.map { SampleDaily.values(for: $0) }
        func mean(_ list: [Double]) -> Double { list.reduce(0, +) / Double(max(list.count, 1)) }
        sleep = mean(readings.map(\.sleep))
        steps = mean(readings.map(\.steps))
        heart = mean(readings.map(\.restingHeartRate))
    }
}
