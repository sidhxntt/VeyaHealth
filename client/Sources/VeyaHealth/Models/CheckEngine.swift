import Foundation
import SwiftData
import UserNotifications

/// What a check is watching for, read from its sentence ("Alert me if resting
/// heart rate goes above 80 bpm for 3 days in a row.").
enum CheckRule: Hashable {
    enum Measure: Hashable { case sleep, heart, steps }
    enum Direction: Hashable { case above, below }

    /// A daily measure past a line for N days running (1 = any single day).
    case measure(Measure, Direction, Double, days: Int)
    /// Resting heart rate a number above the usual for N days.
    case heartAboveUsual(Double, days: Int)
    /// Energy check-ins under a rating for N days running.
    case energyBelow(Double, days: Int)
    /// More than N tired-day notes in the last 7 days.
    case tiredDays(Int)
    /// The same kind of symptom noted N days running; nil category means any.
    case symptomStreak(SymptomCategory?, days: Int)
    /// A dose not taken this many minutes after it was due.
    case lateDose(minutes: Int)
    /// A lab report in the last 7 days with results out of range.
    case flaggedReport
    /// No workout of a kind for N days.
    case noWorkout(PlanSession.Kind?, days: Int)
    /// A period more than N days late (Women's Health).
    case periodLate(days: Int)
    /// A cycle longer than N days.
    case cycleLong(days: Int)
    /// More than N heavy-flow days in the latest period.
    case heavyDays(Int)
    /// The latest logged blood pressure at or above a systolic/diastolic line (Men's Health).
    case bloodPressureAbove(systolic: Int, diastolic: Int)
    /// Getting up at night to pee N or more times, from the prostate check.
    case nightPee(Int)
    /// The latest mood check-in (PHQ-2) at or above a score.
    case moodCheck(Int)
    /// Mood logged as low (1–2 of 5) N days running (Mindfulness).
    case lowMood(days: Int)
    /// The latest PHQ-9 or GAD-7 at or above a score.
    case mindScore(MindLogKind, Int)
    /// Protein under a line (grams) on N logged days running (My Fitness › Food).
    case proteinBelow(Double, days: Int)
    /// Calories over or under a line on N logged days running.
    case calories(Direction, Double, days: Int)
    /// Weight up (or down) more than a number of kilos within N days (My Fitness › Weight).
    case weightChange(Direction, Double, days: Int)
    /// The weight trend above or below a number of kilos.
    case weightLine(Direction, Double)
    /// A reminder.
    case reminder(Schedule)
    /// Something the app can't measure yet (weight, protein, bedtime).
    case unsupported(String)

    enum Schedule: Hashable {
        case daily(minute: Int)
        case weekly(weekday: Int, minute: Int)
        /// Every N days from when it was set (fortnightly, every 3 months).
        case every(days: Int, minute: Int)
        /// Daily for a number of days from when it was set.
        case dailyFor(days: Int, minute: Int)
        case once(Date)
        /// Handled elsewhere (medicine reminders), or tied to an event.
        case covered(String)
    }
}

/// Where a check stands now.
struct CheckStatus {
    enum State { case clear, triggered, reminder, unsupported }
    let state: State
    /// "Resting heart rate above 80 bpm for 3 days", "All clear", "Every day at 8:00 PM".
    let headline: String
    /// The numbers behind it, or why it can't be checked.
    let detail: String
}

/// Reads each check's sentence into a rule, checks it against the records every
/// time the app opens, raises alerts (in Today, on the goal and as a
/// notification once a day) and schedules reminders. See DESIGN.md › Checks.
@MainActor
enum CheckEngine {
    // MARK: Reading the sentence

    static func rule(for goal: PersonalGoal) -> CheckRule {
        let text = goal.text.lowercased()
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        func numbers() -> [Double] {
            let cleaned = text.replacingOccurrences(of: ",", with: "")
            var out: [Double] = []
            var current = ""
            for character in cleaned {
                if character.isNumber || (character == "." && !current.isEmpty) { current.append(character) } else {
                    if let value = Double(current) { out.append(value) }
                    current = ""
                }
            }
            if let value = Double(current) { out.append(value) }
            return out
        }
        /// "for 3 days in a row" → 3; "2 nights in a row" → 2; none → 1 (any single day).
        func run() -> Int {
            let words = text.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
            for (index, word) in words.enumerated() where index > 0 && ["days", "nights", "day", "night"].contains(word) {
                if let value = Int(words[index - 1]) { return max(1, value) }
            }
            return 1
        }
        let values = numbers()

        if text.hasPrefix("remind") { return .reminder(schedule(text, goal: goal)) }

        if has("period") && has("late") { return .periodLate(days: Int(values.first ?? 7)) }
        if has("cycle") && (has("over") || has("longer")) { return .cycleLong(days: Int(values.first ?? 35)) }
        if has("heavy days") { return .heavyDays(Int(values.first ?? 3)) }
        if has("blood pressure") && (has("higher") || has("above") || has("over")) {
            return .bloodPressureAbove(systolic: Int(values.first ?? 140), diastolic: Int(values.count > 1 ? values[1] : 90))
        }
        if has("pee") && has("night") { return .nightPee(Int(values.first ?? 2)) }
        if has("mood check-in") { return .moodCheck(Int(values.first ?? 3)) }
        if has("mood is low") { return .lowMood(days: run()) }
        if has("phq-9") { return .mindScore(.phq9, Int(values.last ?? 10)) }
        if has("gad-7") { return .mindScore(.gad7, Int(values.last ?? 10)) }

        if has("dose") && has("late") {
            return .lateDose(minutes: has("hour") ? 60 : Int(values.first ?? 60))
        }
        if has("report") && (has("high") || has("low") || has("out of range")) { return .flaggedReport }
        if has("energy") && has("below") { return .energyBelow(values.first ?? 2, days: run()) }
        if has("tired days") { return .tiredDays(Int(values.first ?? 4)) }
        if has("logged") && has("in a row") {
            let category = SymptomCategory.allCases.first { has($0.title.lowercased()) && $0 != .general }
            return .symptomStreak(category, days: run())
        }
        if has("resting heart rate") {
            if has("above normal") || has("above usual") { return .heartAboveUsual(values.first ?? 5, days: run()) }
            if let value = values.first { return .measure(.heart, has("below") ? .below : .above, value, days: run()) }
        }
        if has("sleep") && (has("less than") || has("below")), let value = values.first {
            return .measure(.sleep, .below, value, days: run())
        }
        if has("steps") && (has("below") || has("drop")), let value = values.first {
            return .measure(.steps, .below, value, days: run())
        }
        if has("cardio") && (has("week without") || has("miss")) {
            return .noWorkout(.cardio, days: has("week") ? 7 : run())
        }
        if has("strength") && (has("skip") || has("miss")) {
            return .noWorkout(.strength, days: has("week") ? 7 : run())
        }
        if has("miss workouts") || has("skip workouts") { return .noWorkout(nil, days: run()) }
        if has("protein") && (has("under") || has("below") || has("less than")), let value = values.first {
            return .proteinBelow(value, days: run())
        }
        if (has("calorie") || has("kcal")) && !has("active") && !has("burn") {
            if has("over") || has("above") || has("more than"), let value = values.first { return .calories(.above, value, days: run()) }
            if has("under") || has("below") || has("less than"), let value = values.first { return .calories(.below, value, days: run()) }
        }
        if has("weight") && (has("rises") || has("goes up") || has("gain") || has("up by")) && has("more than") {
            return .weightChange(.above, values.first ?? 1, days: has("month") ? 30 : 7)
        }
        if has("weight") && (has("drops") || has("falls") || has("goes down") || has("down by")) && has("more than") {
            return .weightChange(.below, values.first ?? 1, days: has("month") ? 30 : 7)
        }
        if has("weight") && (has("above") || has("over")), let value = values.first { return .weightLine(.above, value) }
        if has("weight") && (has("below") || has("under")), let value = values.first { return .weightLine(.below, value) }
        if has("weight") || has("protein") || has("kg") { return .unsupported("Log your weight and food in My Fitness, and set the check as \"Alert me if protein is under 80 g for 2 days in a row\" or \"Alert me if weight rises more than 1 kg in a week\".") }
        if has("bedtime") || has("later than") { return .unsupported("Bedtime checks aren't read automatically yet. Daily Metrics shows last night's bedtime from Apple Health.") }
        return .unsupported("Veya Health can't read this one automatically yet.")
    }

    private static func schedule(_ text: String, goal: PersonalGoal) -> CheckRule.Schedule {
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }
        // A time in the sentence: "at 10 PM", "at 9:30 am".
        var minute = has("morning") ? 8 * 60 : has("evening", "night") ? 20 * 60 : 9 * 60
        if let range = text.range(of: #"(\d{1,2})(:(\d{2}))?\s*(am|pm)"#, options: .regularExpression) {
            let match = String(text[range])
            let digits = match.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Int.init)
            var hour = digits.first ?? 9
            let mins = digits.count > 1 ? digits[1] : 0
            if match.contains("pm"), hour < 12 { hour += 12 }
            if match.contains("am"), hour == 12 { hour = 0 }
            minute = hour * 60 + mins
        }
        if has("before each dose", "refill") { return .covered("Medicine reminders handle this, from Medicines.") }
        if has("each session", "every session", "before each workout", "after training") {
            return .covered("Shown with each workout session in your plan.")
        }
        if has("discuss new results") { return .covered("Today on Home flags new results out of range.") }
        if has("retest is due") { return .covered("Today on Home shows when a test is due.") }
        if has("screening is due") { return .covered("Today on Home shows when a screening is due.") }
        if let range = text.range(of: #"around (\d{1,2}) ([a-z]{3})"#, options: .regularExpression) {
            let parts = String(text[range]).dropFirst("around ".count).split(separator: " ")
            if parts.count == 2, let day = Int(parts[0]) {
                let formatter = DateFormatter()
                formatter.dateFormat = "d MMM yyyy"
                formatter.locale = Locale(identifier: "en_GB")
                formatter.calendar = Day.calendar
                formatter.timeZone = Day.calendar.timeZone
                let year = Day.calendar.component(.year, from: .now)
                for candidate in [year, year + 1] {
                    if let date = formatter.date(from: "\(day) \(parts[1].capitalized) \(candidate)"), date > .now {
                        return .once(Day.time(minute, on: Day.key(of: date)))
                    }
                }
            }
        }
        if has("every day for 2 weeks") { return .dailyFor(days: 14, minute: minute) }
        if has("every 2 weeks") { return .every(days: 14, minute: minute) }
        if has("every month", "once a month") { return .every(days: 30, minute: minute == 9 * 60 ? 10 * 60 : minute) }
        if has("every 3 months") { return .every(days: 91, minute: minute) }
        if has("every 6 months") { return .every(days: 182, minute: minute) }
        if has("once a year") { return .every(days: 365, minute: minute) }
        let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        if let index = weekdays.firstIndex(where: { text.contains($0) }) { return .weekly(weekday: index + 1, minute: minute == 9 * 60 ? 10 * 60 : minute) }
        if has("every week") { return .weekly(weekday: 1, minute: minute == 9 * 60 ? 10 * 60 : minute) }
        return .daily(minute: minute == 9 * 60 ? 20 * 60 : minute)
    }

    // MARK: Checking

    struct Records {
        let notes: [SymptomNote]
        let documents: [MedicalDocument]
        let medications: [Medication]
        let plan: WorkoutPlan?
        let goals: [PersonalGoal]
    }

    static func status(for goal: PersonalGoal, records: Records, now: Date = Day.now) -> CheckStatus {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: -offset, to: today) ?? today }
        func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }
        func span(_ days: Int, _ word: String = "day") -> String { days == 1 ? "today" : "\(days) \(word)s in a row" }

        switch rule(for: goal) {
        case let .measure(measure, direction, line, days):
            // Only the person's own numbers from Apple Health, never samples, and never a missing day
            // filled in from an older one.
            guard MetricsData.shared.isReal else { return needsAppleHealth }
            let readings = (0..<max(days, 1)).map { offset -> Double? in
                guard let reading = MetricsData.shared.exactDay(day(offset)) else { return nil }
                let value: Double = switch measure {
                case .sleep: reading.sleep
                case .heart: reading.restingHeartRate
                case .steps: reading.steps
                }
                return value > 0 ? value : nil
            }
            let values = readings.compactMap { $0 }
            let name: String
            let format: (Double) -> String
            switch measure {
            case .sleep: name = "Sleep"; format = { HealthProfileEngine.hours($0) }
            case .heart: name = "Resting heart rate"; format = { "\(Int($0.rounded())) bpm" }
            case .steps: name = "Steps"; format = { "\(Int($0).formatted())" }
            }
            guard !values.isEmpty else {
                return CheckStatus(state: .clear, headline: "Waiting for Apple Health", detail: "No \(name.lowercased()) recorded for these days yet.")
            }
            // Every day in the run has to have a reading past the line.
            let crossed = values.count == readings.count && values.allSatisfy { direction == .above ? $0 > line : $0 < line }
            let lineText = measure == .sleep ? "\(number(line)) hours" : (measure == .heart ? "\(Int(line)) bpm" : Int(line).formatted())
            let recent = values.reversed().map(format).joined(separator: ", ")
            return crossed
                ? CheckStatus(state: .triggered, headline: "\(name) \(direction == .above ? "above" : "under") \(lineText) \(span(days, measure == .sleep ? "night" : "day"))", detail: "Latest: \(recent). From Apple Health.")
                : CheckStatus(state: .clear, headline: "All clear", detail: "Latest: \(recent).")

        case let .heartAboveUsual(margin, days):
            guard MetricsData.shared.isReal else { return needsAppleHealth }
            let usualDays = (7..<35).compactMap { MetricsData.shared.exactDay(day($0))?.restingHeartRate }.filter { $0 > 0 }
            let recent = (0..<max(days, 1)).map { MetricsData.shared.exactDay(day($0))?.restingHeartRate ?? 0 }
            guard usualDays.count >= 7 else {
                return CheckStatus(state: .clear, headline: "Learning your usual", detail: "Needs a week or more of resting heart rate from Apple Health first.")
            }
            let usual = usualDays.reduce(0, +) / Double(usualDays.count)
            let crossed = recent.allSatisfy { $0 > 0 && $0 >= usual + margin }
            return CheckStatus(state: crossed ? .triggered : .clear,
                               headline: crossed ? "Resting heart rate \(Int(margin)) bpm above usual \(span(days))" : "All clear",
                               detail: "Usual \(Int(usual.rounded())) bpm; latest \(recent.reversed().filter { $0 > 0 }.map { "\(Int($0))" }.joined(separator: ", ")) bpm.")

        case let .energyBelow(line, days):
            let energyGoals = records.goals.filter { $0.checkIn != nil && $0.text.lowercased().contains("energy") }
            guard !energyGoals.isEmpty else {
                return CheckStatus(state: .unsupported, headline: "Needs energy ratings", detail: "Add the goal \"Rate my energy…\" so you rate it each day on Home.")
            }
            let ratings = (0..<days).map { offset in energyGoals.compactMap { $0.log(on: Day.key(of: day(offset), calendar: calendar))?.value }.min() }
            let crossed = ratings.allSatisfy { ($0 ?? 99) < line }
            return CheckStatus(state: crossed ? .triggered : .clear,
                               headline: crossed ? "Energy under \(number(line)) of 5 \(span(days))" : "All clear",
                               detail: ratings.contains(where: { $0 == nil }) ? "Some days weren't rated yet." : "Ratings: \(ratings.reversed().compactMap { $0 }.map { number($0) }.joined(separator: ", ")).")

        case let .tiredDays(limit):
            let since = day(6)
            let tired = Set(records.notes.filter { $0.createdAt >= since && $0.category == .fatigue }.map { calendar.startOfDay(for: $0.createdAt) }).count
            return CheckStatus(state: tired > limit ? .triggered : .clear,
                               headline: tired > limit ? "\(tired) tired days this week" : "All clear",
                               detail: "\(tired) tired day\(tired == 1 ? "" : "s") noted in the last 7 days; the line is \(limit).")

        case let .symptomStreak(category, days):
            var hit: SymptomCategory?
            for candidate in category.map({ [$0] }) ?? SymptomCategory.allCases.filter({ $0 != .general }) {
                let noted = (0..<days).allSatisfy { offset in records.notes.contains { $0.category == candidate && calendar.isDate($0.createdAt, inSameDayAs: day(offset)) } }
                if noted { hit = candidate; break }
            }
            if let hit {
                return CheckStatus(state: .triggered, headline: "\(hit.title) noted \(span(days))", detail: "Consider talking to your doctor if it keeps coming back.")
            }
            return CheckStatus(state: .clear, headline: "All clear", detail: "No symptom noted \(days) days running.")

        case let .lateDose(minutes):
            let minuteNow = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
            var late: [String] = []
            let todayKey = Day.key(of: now, calendar: calendar)
            for medication in records.medications where medication.schedule != .asNeeded && medication.isDue(on: todayKey) {
                for time in medication.dueTimes(on: todayKey) where minuteNow - time > minutes {
                    let log = medication.log(at: time, on: todayKey)
                    if log?.takenAt == nil && log?.skipped != true { late.append("\(medication.name) (\(MedicationText.time(time)))") }
                }
            }
            return late.isEmpty
                ? CheckStatus(state: .clear, headline: "All clear", detail: "Every dose so far today was taken or logged in time.")
                : CheckStatus(state: .triggered, headline: "\(late.count) dose\(late.count == 1 ? "" : "s") over \(minutes >= 60 ? "an hour" : "\(minutes) min") late", detail: late.joined(separator: ", "))

        case .flaggedReport:
            let since = day(6)
            let reports = records.documents.counted.filter { $0.kind == .labReport && $0.createdAt >= since }
            let flagged = reports.flatMap { report in report.results.filter { $0.flag != .normal }.map { "\($0.test) \(number($0.value)) \($0.unit) (\($0.flag == .high ? "high" : "low"))" } }
            return flagged.isEmpty
                ? CheckStatus(state: .clear, headline: "All clear", detail: reports.isEmpty ? "No new reports this week." : "New results this week are in range.")
                : CheckStatus(state: .triggered, headline: "\(flagged.count) new result\(flagged.count == 1 ? "" : "s") out of range", detail: flagged.prefix(4).joined(separator: ", "))

        case let .noWorkout(kind, days):
            guard let plan = records.plan else {
                return CheckStatus(state: .unsupported, headline: "Needs a workout plan", detail: "Build a Personal Workout Plan so sessions are logged.")
            }
            let content = plan.content
            let done = plan.logs.filter { log in
                log.done && (kind == nil || content.sessions.first { $0.id == log.sessionID }?.kind == kind)
            }
            // Log days and the plan's start are day keys: counted as local dates.
            let last = done.map(\.day).max().map { Day.local($0, calendar: calendar) }
            let gap = last.map { calendar.dateComponents([.day], from: $0, to: today).day ?? 0 }
                ?? (calendar.dateComponents([.day], from: Day.local(plan.startDate, calendar: calendar), to: today).day ?? 0)
            let what = kind == .cardio ? "cardio" : kind == .strength ? "strength training" : "workouts"
            return gap >= days
                ? CheckStatus(state: .triggered, headline: "No \(what) for \(gap) days", detail: last.map { "Last one on \($0.formatted(.dateTime.day().month(.abbreviated)))." } ?? "None logged since the plan started.")
                : CheckStatus(state: .clear, headline: "All clear", detail: last.map { "Last \(what == "workouts" ? "workout" : what) on \($0.formatted(.dateTime.day().month(.abbreviated)))." } ?? "Plan started recently.")

        case let .periodLate(limit):
            let cycle = CycleCache.summary
            guard cycle.hasData else {
                return CheckStatus(state: .unsupported, headline: "Needs your period logged", detail: "Log a period in Women's Health so Veya Health can tell when the next one is due.")
            }
            return cycle.lateBy > limit
                ? CheckStatus(state: .triggered, headline: "Period \(cycle.lateBy) days late", detail: "Stress, travel and illness can delay a period. If it might be pregnancy, a home test can tell you; if it keeps happening, talk to your doctor.")
                : CheckStatus(state: .clear, headline: "All clear", detail: cycle.nextStart.map { "Next period expected \($0.formatted(.dateTime.day().month(.abbreviated)))." } ?? "On track.")

        case let .cycleLong(limit):
            let cycle = CycleCache.summary
            guard cycle.cycleLengths.count >= 1 else {
                return CheckStatus(state: .unsupported, headline: "Needs two periods logged", detail: "Once two periods are logged, Veya Health can measure your cycle.")
            }
            let last = cycle.cycleLengths.last ?? 0
            return last > limit
                ? CheckStatus(state: .triggered, headline: "Your last cycle was \(last) days", detail: "Over \(limit) days. One long cycle is common; several in a row are worth mentioning to your doctor.")
                : CheckStatus(state: .clear, headline: "All clear", detail: "Your last cycle was \(last) days.")

        case let .heavyDays(limit):
            let cycle = CycleCache.summary
            guard let start = cycle.starts.last else {
                return CheckStatus(state: .unsupported, headline: "Needs your period logged", detail: "Log your flow each day in Women's Health so Veya Health can count heavy days.")
            }
            let heavy = CycleCache.days.filter { $0.day >= start && $0.flow == .heavy }.count
            return heavy > limit
                ? CheckStatus(state: .triggered, headline: "\(heavy) heavy days this period", detail: "Over \(limit). Very heavy periods can lower iron and are worth raising with your doctor, especially if you feel tired or dizzy.")
                : CheckStatus(state: .clear, headline: "All clear", detail: "\(heavy) heavy day\(heavy == 1 ? "" : "s") in your latest period.")

        case let .bloodPressureAbove(systolicLine, diastolicLine):
            guard let latest = MensCache.summary.latest else {
                return CheckStatus(state: .unsupported, headline: "Needs a blood pressure reading", detail: "Log one in Men's Health from a home monitor or the pharmacy.")
            }
            let high = latest.systolic >= systolicLine || latest.diastolic >= diastolicLine
            return high
                ? CheckStatus(state: .triggered, headline: "Blood pressure \(latest.systolic)/\(latest.diastolic)", detail: "At or over \(systolicLine)/\(diastolicLine). Measure again on a few mornings; if it stays high, see your doctor.")
                : CheckStatus(state: .clear, headline: "All clear", detail: "Latest \(latest.systolic)/\(latest.diastolic) on \(latest.day.formatted(.dateTime.day().month(.abbreviated))).")

        case let .nightPee(limit):
            guard let prostate = MensCache.summary.prostate else {
                return CheckStatus(state: .unsupported, headline: "Needs a prostate check", detail: "Take the seven-question check in Men's Health.")
            }
            return prostate.night >= limit
                ? CheckStatus(state: .triggered, headline: "Up \(prostate.night == 5 ? "5 or more" : "\(prostate.night)") times a night", detail: "Waking to pee often is common with age, and treatable. Less fluid in the evening helps; mention it to your doctor.")
                : CheckStatus(state: .clear, headline: "All clear", detail: "Up \(prostate.night) time\(prostate.night == 1 ? "" : "s") a night in your last check.")

        case let .moodCheck(line):
            guard let mood = MensCache.summary.mood else {
                return CheckStatus(state: .unsupported, headline: "Needs a mood check-in", detail: "Answer the two quick questions in Men's Health.")
            }
            return mood.score >= line
                ? CheckStatus(state: .triggered, headline: "Your last check-in was low", detail: "Talking helps: your doctor, or someone you trust. If you ever think about harming yourself, call your local emergency number now.")
                : CheckStatus(state: .clear, headline: "All clear", detail: "Last check-in on \(mood.day.formatted(.dateTime.day().month(.abbreviated))).")

        case let .lowMood(days):
            let summary = MindCache.summary
            guard !summary.moods.isEmpty else {
                return CheckStatus(state: .unsupported, headline: "Needs your mood logged", detail: "Log how you feel in Mind: one tap a day.")
            }
            return summary.lowRun >= days
                ? CheckStatus(state: .triggered, headline: "Low mood \(summary.lowRun) days in a row", detail: "Be gentle with yourself. A mood check in Mind shows more, and talking to someone you trust helps.")
                : CheckStatus(state: .clear, headline: "All clear", detail: summary.today.map { "Today: \(MindStyle.words[min(max(Int($0.values.first ?? 3) - 1, 0), 4)].lowercased())." } ?? "No low run.")

        case let .mindScore(kind, line):
            let summary = MindCache.summary
            guard let check = MindCheck.check(kind) else { return CheckStatus(state: .unsupported, headline: "Can't check this yet", detail: "") }
            guard let last = summary.latest(kind) else {
                return CheckStatus(state: .unsupported, headline: "Needs a check-in", detail: "Take the \(check.title) in Mind.")
            }
            return last.score >= line
                ? CheckStatus(state: .triggered, headline: "\(check.short) check at \(last.score)", detail: "\(check.band(last.score).title): \(check.band(last.score).advice)")
                : CheckStatus(state: .clear, headline: "All clear", detail: "Last \(check.short.lowercased()) check \(last.score) of \(check.maxScore) on \(last.day.formatted(.dateTime.day().month(.abbreviated))).")

        case let .proteinBelow(line, days):
            let recent = FitnessCache.summary.recent(days) { $0.protein }
            guard recent.count >= days else {
                return CheckStatus(state: .unsupported, headline: "Needs food logged", detail: "Log your meals in My Fitness › Food and Calories so protein can be counted.")
            }
            let crossed = recent.allSatisfy { $0.value < line }
            let shown = recent.reversed().map { "\(Int($0.value.rounded())) g" }.joined(separator: ", ")
            return crossed
                ? CheckStatus(state: .triggered, headline: "Protein under \(Int(line)) g \(span(days))", detail: "Logged: \(shown). Dal, curd, paneer, eggs, chicken or a glass of milk help.")
                : CheckStatus(state: .clear, headline: "All clear", detail: "Logged: \(shown).")

        case let .calories(direction, line, days):
            let recent = FitnessCache.summary.recent(days) { $0.calories }
            guard recent.count >= days else {
                return CheckStatus(state: .unsupported, headline: "Needs food logged", detail: "Log your meals in My Fitness › Food and Calories.")
            }
            let crossed = recent.allSatisfy { direction == .above ? $0.value > line : $0.value < line }
            let shown = recent.reversed().map { "\(Int($0.value.rounded()))" }.joined(separator: ", ")
            return crossed
                ? CheckStatus(state: .triggered, headline: "Calories \(direction == .above ? "over" : "under") \(Int(line)) \(span(days))", detail: "Logged: \(shown) kcal.")
                : CheckStatus(state: .clear, headline: "All clear", detail: "Logged: \(shown) kcal.")

        case let .weightChange(direction, kilos, days):
            let summary = FitnessCache.summary
            guard summary.weights.count >= 2 else {
                return CheckStatus(state: .unsupported, headline: "Needs two weigh-ins", detail: "Log your weight in My Fitness › Weight and Body.")
            }
            let change = summary.trendChange(days: days) ?? 0
            let crossed = direction == .above ? change > kilos : change < -kilos
            let word = days >= 28 ? "this month" : "this week"
            return crossed
                ? CheckStatus(state: .triggered, headline: "Weight \(direction == .above ? "up" : "down") \(FoodText.kg(abs(change))) kg \(word)", detail: "On the smoothed trend, which evens out water and salt. Over \(FoodText.kg(kilos)) kg.")
                : CheckStatus(state: .clear, headline: "All clear", detail: "Trend \(change >= 0 ? "+" : "−")\(FoodText.kg(abs(change))) kg \(word).")

        case let .weightLine(direction, line):
            guard let trend = FitnessCache.summary.trend.last else {
                return CheckStatus(state: .unsupported, headline: "Needs a weigh-in", detail: "Log your weight in My Fitness › Weight and Body.")
            }
            let crossed = direction == .above ? trend.kg > line : trend.kg < line
            return crossed
                ? CheckStatus(state: .triggered, headline: "Weight \(direction == .above ? "above" : "under") \(FoodText.kg(line)) kg", detail: "Trend \(FoodText.kg(trend.kg)) kg.")
                : CheckStatus(state: .clear, headline: "All clear", detail: "Trend \(FoodText.kg(trend.kg)) kg.")

        case let .reminder(schedule):
            return CheckStatus(state: .reminder, headline: describe(schedule, from: goal.createdAt), detail: "A notification reminds you.")

        case let .unsupported(reason):
            return CheckStatus(state: .unsupported, headline: "Can't check this yet", detail: reason)
        }
    }

    /// Sleep, steps and heart rate checks before Apple Health is connected on this iPhone: the demo
    /// account's sample numbers never set one off.
    private static var needsAppleHealth: CheckStatus {
        CheckStatus(state: .unsupported, headline: "Needs Apple Health",
                    detail: MetricsData.shared.isSample
                        ? "The numbers in Daily Metrics are samples, so this check waits until you connect Apple Health in Daily Metrics."
                        : "Connect Apple Health in Daily Metrics so Veya Health can read your sleep, steps and heart rate.")
    }

    static func describe(_ schedule: CheckRule.Schedule, from start: Date) -> String {
        func clock(_ minute: Int) -> String { MedicationText.time(minute) }
        switch schedule {
        case let .daily(minute): return "Every day at \(clock(minute))"
        case let .weekly(weekday, minute): return "Every \(Calendar.current.weekdaySymbols[weekday - 1]) at \(clock(minute))"
        case let .every(days, minute):
            let label = days == 14 ? "Every 2 weeks" : days == 30 ? "Every month" : days == 91 ? "Every 3 months" : days == 182 ? "Every 6 months" : days == 365 ? "Once a year" : "Every \(days) days"
            return "\(label) at \(clock(minute)) · next \(nextOccurrence(every: days, minute: minute, from: start).formatted(.dateTime.day().month(.abbreviated)))"
        case let .dailyFor(days, minute):
            let end = Day.calendar.date(byAdding: .day, value: days, to: start) ?? start
            return end > .now ? "Every day at \(clock(minute)) until \(end.formatted(.dateTime.day().month(.abbreviated)))" : "Finished"
        case let .once(date): return "On \(date.formatted(.dateTime.day().month(.abbreviated))) at \(date.formatted(date: .omitted, time: .shortened))"
        case let .covered(reason): return reason
        }
    }

    private static func nextOccurrence(every days: Int, minute: Int, from start: Date) -> Date {
        let calendar = Day.calendar
        // Whole days on, then the clock time on that date, so a clock change in between doesn't shift it an hour.
        var day = calendar.startOfDay(for: start)
        var date = Day.time(minute, on: Day.key(of: day, calendar: calendar), calendar: calendar)
        while date <= .now {
            day = calendar.date(byAdding: .day, value: days, to: day) ?? day.addingTimeInterval(86_400)
            date = Day.time(minute, on: Day.key(of: day, calendar: calendar), calendar: calendar)
        }
        return date
    }

    // MARK: Running

    /// A steady key for a goal, for notifications and "seen" marks.
    static func key(_ goal: PersonalGoal) -> String {
        var hash: UInt64 = 5381
        for byte in "\(goal.text)|\(goal.createdAt.timeIntervalSince1970)".utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        return String(hash, radix: 36)
    }

    /// Checks that went off, as "key@day". Travels with the account's settings (SyncDefaults), so a
    /// check that alerted on one phone doesn't alert again on another once they've synced.
    static let firedKey = "checks.fired"
    /// The same marks kept on this iPhone only, so a sync that brings an older list can't drop the
    /// ones made here since (and set the same alert off twice).
    static let firedHereKey = "checks.fired.local"
    private static let dismissedKey = "checks.dismissed"

    /// Every fired mark known here: the account's and this iPhone's.
    static var firedMarks: [String] {
        let defaults = UserDefaults.standard
        return mergedMarks(defaults.stringArray(forKey: firedKey) ?? [], defaults.stringArray(forKey: firedHereKey) ?? [])
    }

    /// Two lists of marks as one, in order, without repeats, newest 800 kept.
    nonisolated static func mergedMarks(_ a: [String], _ b: [String]) -> [String] {
        var seen = Set<String>()
        return Array((a + b).filter { seen.insert($0).inserted }.suffix(800))
    }

    /// The local date (ISO 8601 alone would give the UTC date, a day out in the small hours east of Greenwich).
    private static func dayStamp(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()) }

    /// Triggered today and not dismissed from Home.
    static func isDismissed(_ goal: PersonalGoal, now: Date = .now) -> Bool {
        (UserDefaults.standard.stringArray(forKey: dismissedKey) ?? []).contains("\(key(goal))@\(dayStamp(now))")
    }

    static func dismiss(_ goal: PersonalGoal, now: Date = .now) {
        var list = UserDefaults.standard.stringArray(forKey: dismissedKey) ?? []
        list.append("\(key(goal))@\(dayStamp(now))")
        UserDefaults.standard.set(Array(list.suffix(400)), forKey: dismissedKey)
    }

    /// Days a check went off, as "yyyy-MM-dd", for reports.
    static func firedDays(_ goal: PersonalGoal) -> [String] {
        let prefix = "\(key(goal))@"
        return firedMarks.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
    }

    /// Checks everything, notifies once a day for each newly triggered check,
    /// and schedules the reminders. Called when the app opens or comes back. When Apple Health
    /// is connected here and due a read, it's read too and the checks run again with the new numbers.
    static func run(in context: ModelContext, now: Date = .now) {
        evaluate(in: context, now: now)
        if !UserDefaults.standard.bool(forKey: ProfileKeys.watchConnected), MetricsData.shared.isReal {
            MetricsData.shared.forgetAppleHealth()
        }
        guard HealthReadings.isDue else { return }
        Task { @MainActor in
            if await HealthReadings.refresh() == .connected { evaluate(in: context, now: .now, reminders: false) }
        }
    }

    /// The same, while the app is closed: from the background refresh task (BGAppRefreshTask,
    /// registered by the reminders code). Reads Apple Health when it can (not while the phone is
    /// locked), refreshes the caches the checks read, and alerts once a day per check as usual.
    static func runInBackground(container: ModelContainer) async {
        if HealthReadings.isDue { await HealthReadings.refresh() }
        let context = ModelContext(container)
        CycleCache.refresh(in: context)
        MensCache.refresh(in: context)
        MindCache.refresh(in: context)
        FitnessCache.refresh(in: context)
        DoseCache.refresh(in: context)
        evaluate(in: context, now: .now, reminders: false)
    }

    private static func evaluate(in context: ModelContext, now: Date, reminders: Bool = true) {
        let goals = (try? context.fetch(FetchDescriptor<PersonalGoal>())) ?? []
        let records = Records(
            notes: (try? context.fetch(FetchDescriptor<SymptomNote>())) ?? [],
            documents: (try? context.fetch(FetchDescriptor<MedicalDocument>())) ?? [],
            medications: (try? context.fetch(FetchDescriptor<Medication>())) ?? [],
            plan: ((try? context.fetch(FetchDescriptor<WorkoutPlan>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []).first,
            goals: goals
        )
        // Women's Health checks rest while Women-friendly is off.
        let person = UserProfile.current
        let checks = goals.filter { $0.kind == .check && $0.area.isOn(for: person) }
        var fired = firedMarks
        let center = UNUserNotificationCenter.current()
        for goal in checks {
            let status = status(for: goal, records: records, now: now)
            guard status.state == .triggered else { continue }
            let mark = "\(key(goal))@\(dayStamp(now))"
            guard !fired.contains(mark) else { continue }
            fired.append(mark)
            // Still counted for reports when alerts are off; just not sent.
            guard NotificationPrefs.isOn(.checkAlerts) else { continue }
            let content = UNMutableNotificationContent()
            // Women's Health stays discreet on the lock screen, like cycle reminders.
            let discreet = goal.area == .womensHealth || goal.area == .mensHealth || goal.area == .mind
            content.title = discreet ? "Veya Health" : status.headline
            content.body = discreet ? "One of your checks needs a look. Open Veya Health to see it." : "\(status.detail) · Your check: \(goal.text)"
            content.sound = NotificationPrefs.sound
            center.add(UNNotificationRequest(identifier: "check.alert.\(mark)", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)), withCompletionHandler: nil)
        }
        fired = Array(fired.suffix(800))
        UserDefaults.standard.set(fired, forKey: firedKey)
        UserDefaults.standard.set(fired, forKey: firedHereKey)
        // Reminders are scheduled ahead, so opening the app keeps them up to date; the background run leaves them.
        if reminders { scheduleReminders(checks) }
    }

    /// One notification schedule per reminder check, replacing the last set.
    private static func scheduleReminders(_ checks: [PersonalGoal]) {
        let center = UNUserNotificationCenter.current()
        let calendar = Day.calendar
        Task {
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            guard granted else { return }
            let pending = await center.pendingNotificationRequests()
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("check.remind.") })
            guard NotificationPrefs.isOn(.checkReminders) else { return }
            for goal in checks {
                guard case let .reminder(schedule) = rule(for: goal) else { continue }
                let content = UNMutableNotificationContent()
                content.title = "Reminder"
                content.body = goal.area == .womensHealth || goal.area == .mensHealth || goal.area == .mind
                    ? "A private reminder: open Veya Health to see it."
                    : goal.text.replacingOccurrences(of: "Remind me to ", with: "Time to ")
                content.sound = NotificationPrefs.sound
                let id = "check.remind.\(key(goal))"
                var requests: [UNNotificationRequest] = []
                switch schedule {
                case let .daily(minute):
                    requests.append(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: minute / 60, minute: minute % 60), repeats: true)))
                case let .weekly(weekday, minute):
                    requests.append(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: minute / 60, minute: minute % 60, weekday: weekday), repeats: true)))
                case let .every(days, minute):
                    let next = nextOccurrence(every: days, minute: minute, from: goal.createdAt)
                    requests.append(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: Day.trigger(next), repeats: false)))
                case let .dailyFor(days, minute):
                    for offset in 0..<days {
                        guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: goal.createdAt)) else { continue }
                        let fire = Day.time(minute, on: Day.key(of: day, calendar: calendar), calendar: calendar)
                        guard fire > .now else { continue }
                        requests.append(UNNotificationRequest(identifier: "\(id).\(offset)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: Day.trigger(fire), repeats: false)))
                    }
                case let .once(date):
                    if date > .now {
                        requests.append(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: Day.trigger(date), repeats: false)))
                    }
                case .covered:
                    break
                }
                for request in requests { try? await center.add(request) }
            }
        }
    }
}
