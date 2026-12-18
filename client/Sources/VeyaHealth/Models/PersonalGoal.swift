import Foundation
import SwiftData

/// A personal goal ("Keep sleep at 7 hours or more on 5 nights per week.") or a
/// check ("Alert me if resting heart rate goes above 80 bpm for 3 days in a row.").
@Model
final class PersonalGoal {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var areaID: String
    var kindID: String
    var text: String
    var createdAt: Date
    /// Suggested by Care+ rather than picked from the built-in list or built by hand.
    var isFromCare: Bool
    /// Why Care+ suggested it, from the Health Profile ("You've averaged 6h 50m…").
    var reason: String = ""
    /// Daily check-ins, for goals the app can't follow on its own (see `GoalCheckIn`).
    @Relationship(deleteRule: .cascade, inverse: \GoalLog.goal) var logs: [GoalLog] = []

    init(area: TrackArea, kind: GoalKind, text: String, isFromCare: Bool, createdAt: Date = .now) {
        self.areaID = area.rawValue
        self.kindID = kind.rawValue
        self.text = text
        self.isFromCare = isFromCare
        self.createdAt = createdAt
    }

    var area: TrackArea { TrackArea(rawValue: areaID) ?? .sleep }
    var kind: GoalKind { GoalKind(rawValue: kindID) ?? .goal }

    /// The check-in on the day `date` (a key).
    func log(on date: Date) -> GoalLog? {
        let day = Day.key(fromKey: date)
        return logs.first { $0.day == day }
    }

    /// How it's checked in each day, or nil when the app follows it itself.
    var checkIn: GoalCheckIn? { GoalCheckIn(for: self) }
}

/// One day's check-in on a goal: a 1–5 rating, or 1 for done and 0 for not today.
@Model
final class GoalLog {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var day: Date
    var value: Double
    var loggedAt: Date
    var goal: PersonalGoal?

    /// `day` is a day key (`Day.today` for one made now).
    init(day: Date, value: Double) {
        self.day = Day.key(fromKey: day)
        self.value = value
        self.loggedAt = .now
    }
}

/// How a goal is checked in each day. Goals the app follows on its own
/// (sleep hours, steps, resting heart rate from Daily Metrics; doses from the
/// medicines list; symptom-free days from notes; workouts from the plan) and
/// checks (alerts and reminders) don't need one; retests aren't daily.
enum GoalCheckIn: Hashable {
    /// 1 to 5, low to great.
    case rating(String)
    /// Done today, or not.
    case done(String)

    var question: String {
        switch self {
        case let .rating(question), let .done(question): question
        }
    }

    init?(for goal: PersonalGoal) {
        guard goal.kind == .goal else { return nil }
        let text = goal.text.lowercased()
        func has(_ words: String...) -> Bool { words.contains { text.contains($0) } }

        if has("energy") { self = .rating("How's your energy today?"); return }
        if has("mood") { self = .rating("How was your mood today?"); return }
        if has("rested") { self = .rating("How rested do you feel?"); return }
        // Followed from records, or not a daily thing.
        if has("retest", "test ", "bring ", "lose ", "gain ", "kg", "waist", "blood pressure", "self-check", "when i'm", "every 2 weeks", "steps", "bpm", "resting heart", "hours", "average", "-free", "log every", "% or more", "strength workouts", "doses", "note any day") { return nil }
        switch goal.area {
        case .medicationTiming, .labs, .restingHeartRate: return nil
        case .sleep:
            if has("bed by", "bedtime", "in bed") { self = .done("In bed on time last night?"); return }
            return nil
        default:
            self = .done("Done today?")
        }
    }
}

enum GoalKind: String, CaseIterable, Identifiable, Hashable {
    case goal, check

    var id: Self { self }
    var title: String { self == .goal ? "Goals" : "Checks" }
    var singular: String { self == .goal ? "Goal" : "Check" }
}

/// How the setup flow was started.
enum GoalSetupMode: Hashable {
    /// Care+ writes suggestions (none picked for you).
    case care
    /// Built-in suggestions, nothing preselected.
    case manual
}

/// Which set of goals: Personal Goals and Checks (My Health), or Fitness Goals and Checks (My Fitness).
/// Both use the same guided setup and list.
enum GoalProgram: String, Hashable, CaseIterable {
    case health, workout

    /// Women's and Men's Health only show while their switch is on.
    var areas: [TrackArea] {
        let person = UserProfile.current
        return TrackArea.allCases.filter { area in
            area.program == self && area.isOn(for: person)
        }
    }

    var introTitle: String { self == .health ? "Set Personal\nGoals and\nChecks" : "Set Fitness\nGoals and\nChecks" }
    /// For labels: "Add goals and checks", "Add fitness goals and checks".
    var name: String { self == .health ? "goals and checks" : "fitness goals and checks" }
}

// MARK: - Areas

enum TrackArea: String, CaseIterable, Identifiable, Hashable {
    case sleep, fatigue, restingHeartRate, medicationTiming, symptoms, labs, mind, womensHealth, mensHealth
    case fatLoss, weightGain, bodyRecomposition, leanBulking, endurance, cardio

    var id: Self { self }

    var program: GoalProgram {
        switch self {
        case .sleep, .fatigue, .restingHeartRate, .medicationTiming, .symptoms, .labs, .mind, .womensHealth, .mensHealth: .health
        case .fatLoss, .weightGain, .bodyRecomposition, .leanBulking, .endurance, .cardio: .workout
        }
    }

    /// As listed on "Choose what you want to track".
    var title: String {
        switch self {
        case .sleep: "Sleep"
        case .fatigue: "Fatigue"
        case .restingHeartRate: "Resting heart rate"
        case .medicationTiming: "Medication timing"
        case .symptoms: "Symptoms"
        case .labs: "Labs"
        case .mind: "Mind"
        case .womensHealth: "Women's Health"
        case .mensHealth: "Men's Health"
        case .fatLoss: "Fat Loss"
        case .weightGain: "Weight Gain"
        case .bodyRecomposition: "Body Recomposition"
        case .leanBulking: "Lean Bulking"
        case .endurance: "Increase Endurance"
        case .cardio: "Cardio"
        }
    }

    /// Section headers on the goals list.
    var heading: String {
        switch self {
        case .restingHeartRate: "Resting Heart Rate"
        case .medicationTiming: "Medication Timing"
        case .womensHealth: "Women's Health"
        case .mensHealth: "Men's Health"
        default: title
        }
    }

    /// Women's Health and Men's Health follow their switches; the rest are always on.
    func isOn(for person: UserProfile) -> Bool {
        switch self {
        case .womensHealth: person.womensHealthEnabled
        case .mensHealth: person.mensHealthEnabled
        default: true
        }
    }

    /// "nights" for sleep, "days" otherwise.
    var dayWord: String { self == .sleep ? "night" : "day" }

    var metrics: [GoalMetric] {
        switch self {
        case .sleep:
            [
                GoalMetric(id: "sleep", name: "Sleep", phrase: "sleep", unit: "hours", input: .number(4...12, step: 0.5, start: 7)),
                GoalMetric(id: "bedtime", name: "Bedtime", phrase: "bedtime", unit: "", input: .time(start: 22 * 60 + 30)),
                GoalMetric(id: "timeInBed", name: "Time in bed", phrase: "time in bed", unit: "hours", input: .number(5...12, step: 0.5, start: 8)),
            ]
        case .fatigue:
            [
                GoalMetric(id: "energy", name: "Energy rating", phrase: "my energy rating", unit: "out of 5", input: .number(1...5, step: 1, start: 3)),
                GoalMetric(id: "tiredDays", name: "Tired days", phrase: "tired days", unit: "days", input: .number(0...7, step: 1, start: 2), period: .weekly),
                GoalMetric(id: "naps", name: "Naps", phrase: "naps", unit: "minutes", input: .number(0...120, step: 10, start: 30)),
            ]
        case .restingHeartRate:
            [
                GoalMetric(id: "rhr", name: "Resting heart rate", phrase: "resting heart rate", unit: "bpm", input: .number(40...110, step: 1, start: 65)),
            ]
        case .medicationTiming:
            [
                GoalMetric(id: "onTime", name: "Doses on time", phrase: "doses on time", unit: "%", input: .number(50...100, step: 5, start: 90)),
                GoalMetric(id: "doseTime", name: "Dose time", phrase: "my dose time", unit: "", input: .time(start: 9 * 60)),
            ]
        case .symptoms:
            [
                GoalMetric(id: "symptomFree", name: "Symptom-free days", phrase: "symptom-free days", unit: "days", input: .number(0...7, step: 1, start: 5), period: .weekly),
                GoalMetric(id: "symptomLogs", name: "Symptom notes", phrase: "symptom notes", unit: "notes", input: .number(0...14, step: 1, start: 3), period: .weekly),
            ]
        case .labs:
            [
                GoalMetric(id: "hba1c", name: "HbA1c", phrase: "HbA1c", unit: "%", input: .number(4...12, step: 0.1, start: 5.7)),
                GoalMetric(id: "ldl", name: "LDL cholesterol", phrase: "LDL cholesterol", unit: "mg/dL", input: .number(50...250, step: 5, start: 100)),
                GoalMetric(id: "vitaminD", name: "Vitamin D", phrase: "vitamin D", unit: "ng/mL", input: .number(10...100, step: 5, start: 30)),
            ]
        case .womensHealth:
            [
                GoalMetric(id: "cycleLength", name: "Cycle length", phrase: "cycle length", unit: "days", input: .number(20...45, step: 1, start: 28)),
                GoalMetric(id: "periodLength", name: "Period length", phrase: "period length", unit: "days", input: .number(2...10, step: 1, start: 5)),
                GoalMetric(id: "heavyDays", name: "Heavy days", phrase: "heavy-flow days", unit: "days", input: .number(0...10, step: 1, start: 2)),
                GoalMetric(id: "periodPain", name: "Period pain", phrase: "period pain", unit: "out of 10", input: .number(0...10, step: 1, start: 4)),
                GoalMetric(id: "pelvicFloor", name: "Pelvic floor sets", phrase: "pelvic floor sets", unit: "sets", input: .number(1...5, step: 1, start: 3)),
            ]
        case .mind:
            [
                GoalMetric(id: "moodDays", name: "Mood logged", phrase: "days with my mood logged", unit: "days", input: .number(1...7, step: 1, start: 5), period: .weekly),
                GoalMetric(id: "breathing", name: "Breathing", phrase: "minutes of slow breathing", unit: "minutes", input: .number(1...30, step: 1, start: 5)),
                GoalMetric(id: "outside", name: "Time outside", phrase: "time outside", unit: "minutes", input: .number(5...120, step: 5, start: 20)),
                GoalMetric(id: "friends", name: "Time with people", phrase: "calls or meet-ups with people I like", unit: "times", input: .number(1...7, step: 1, start: 2), period: .weekly),
                GoalMetric(id: "phq9", name: "Mood check score", phrase: "mood check (PHQ-9) score", unit: "of 27", input: .number(0...27, step: 1, start: 9)),
            ]
        case .mensHealth:
            [
                GoalMetric(id: "waist", name: "Waist", phrase: "waist", unit: "cm", input: .number(60...160, step: 1, start: 94)),
                GoalMetric(id: "systolic", name: "Blood pressure (top number)", phrase: "top blood pressure number", unit: "mmHg", input: .number(90...180, step: 1, start: 130)),
                GoalMetric(id: "drinks", name: "Drinks a week", phrase: "drinks a week", unit: "drinks", input: .number(0...30, step: 1, start: 7), period: .weekly),
                GoalMetric(id: "alcoholFree", name: "Alcohol-free days", phrase: "alcohol-free days", unit: "days", input: .number(1...7, step: 1, start: 3), period: .weekly),
                Self.strengthSessions,
            ]
        case .fatLoss:
            [Self.workouts, Self.steps, Self.activeEnergy, Self.bodyWeight]
        case .weightGain, .leanBulking:
            [Self.strengthSessions, Self.protein, Self.bodyWeight]
        case .bodyRecomposition:
            [Self.strengthSessions, Self.protein, Self.steps, Self.bodyWeight]
        case .endurance:
            [Self.cardioMinutes, Self.longSession, Self.restingHR]
        case .cardio:
            [Self.cardioMinutes, Self.zone2, Self.workoutTime]
        }
    }

    // Measures shared by the workout areas.
    private static let workouts = GoalMetric(id: "workouts", name: "Workouts", phrase: "workouts", unit: "sessions", input: .number(1...7, step: 1, start: 4), period: .weekly)
    private static let strengthSessions = GoalMetric(id: "strength", name: "Strength sessions", phrase: "strength sessions", unit: "sessions", input: .number(1...7, step: 1, start: 3), period: .weekly)
    private static let steps = GoalMetric(id: "steps", name: "Daily steps", phrase: "daily steps", unit: "steps", input: .number(2000...20000, step: 500, start: 8000))
    private static let activeEnergy = GoalMetric(id: "activeEnergy", name: "Active energy", phrase: "active energy", unit: "kcal", input: .number(100...1500, step: 50, start: 400))
    private static let protein = GoalMetric(id: "protein", name: "Protein", phrase: "daily protein", unit: "g", input: .number(40...250, step: 5, start: 100))
    private static let bodyWeight = GoalMetric(id: "bodyWeight", name: "Body weight", phrase: "body weight", unit: "kg", input: .number(30...200, step: 0.5, start: 70))
    private static let cardioMinutes = GoalMetric(id: "cardioMinutes", name: "Cardio minutes", phrase: "cardio", unit: "minutes", input: .number(30...600, step: 15, start: 150), period: .weekly)
    private static let longSession = GoalMetric(id: "longSession", name: "Long session", phrase: "my longest session", unit: "minutes", input: .number(10...240, step: 5, start: 45), period: .weekly)
    private static let zone2 = GoalMetric(id: "zone2", name: "Zone 2 minutes", phrase: "zone 2 time", unit: "minutes", input: .number(10...120, step: 5, start: 30))
    private static let workoutTime = GoalMetric(id: "workoutTime", name: "Workout time", phrase: "my workout start", unit: "", input: .time(start: 7 * 60))
    private static let restingHR = GoalMetric(id: "rhr", name: "Resting heart rate", phrase: "resting heart rate", unit: "bpm", input: .number(40...110, step: 1, start: 65))

    /// Built-in suggestions, used in Manual Setting and whenever Care+ isn't available.
    func suggestions(_ kind: GoalKind) -> [String] {
        switch (self, kind) {
        case (.sleep, .goal): [
            "Sleep at least 7 hours on 5 nights per week.",
            "Reach 80% sleep-goal completion this month.",
            "Keep bedtime between 10:30 PM and 11:30 PM.",
            "Reduce nights with less than 6 hours of sleep.",
            "Improve average sleep from 6 hours 20 minutes to 7 hours.",
            "Keep time in bed between 7 and 9 hours.",
        ]
        case (.sleep, .check): [
            "Alert me if I sleep less than 6 hours for 2 nights in a row.",
            "Remind me to wind down at 10 PM every night.",
            "Alert me if bedtime is later than midnight.",
            "Remind me to log how rested I feel every morning.",
        ]
        case (.fatigue, .goal): [
            "Rate my energy 3 out of 5 or higher on 5 days per week.",
            "Keep tired days to 2 or fewer a week.",
            "Keep naps under 30 minutes every day.",
            "Take a 10-minute walk when energy dips.",
        ]
        case (.fatigue, .check): [
            "Alert me if my energy rating drops below 2 for 3 days in a row.",
            "Remind me to log my energy every evening.",
            "Alert me if I have more than 4 tired days in a week.",
        ]
        case (.restingHeartRate, .goal): [
            "Keep resting heart rate between 55 and 70 bpm.",
            "Bring my weekly average resting heart rate down by 3 bpm this month.",
            "Check resting heart rate every morning.",
        ]
        case (.restingHeartRate, .check): [
            "Alert me if resting heart rate goes above 80 bpm for 3 days in a row.",
            "Alert me if resting heart rate drops below 45 bpm.",
            "Remind me to sit quietly for a reading every morning.",
        ]
        case (.medicationTiming, .goal): [
            "Take 90% or more of doses on time this month.",
            "Take my morning dose between 8:30 AM and 9:30 AM.",
            "Don't miss a dose on 7 days per week.",
        ]
        case (.medicationTiming, .check): [
            "Remind me 10 minutes before each dose.",
            "Alert me if a dose is more than an hour late.",
            "Remind me to refill when a week of doses is left.",
        ]
        case (.symptoms, .goal): [
            "Have 5 or more symptom-free days a week.",
            "Log symptoms within an hour of noticing them.",
            "Write a symptom note at least 3 times a week.",
        ]
        case (.symptoms, .check): [
            "Alert me if the same symptom is logged 3 days in a row.",
            "Remind me to log how I feel every evening.",
            "Remind me to review my symptom notes every week.",
        ]
        case (.labs, .goal): [
            "Upload every new lab report within a week.",
            "Retest HbA1c every 3 months, as agreed with my doctor.",
            "Book a yearly check-up blood test.",
        ]
        case (.labs, .check): [
            "Remind me when a retest is due.",
            "Alert me when a new report has results marked high or low.",
            "Remind me to discuss new results with my doctor.",
        ]
        case (.womensHealth, .goal): [
            "Log my period and body every day this month.",
            "Do 3 sets of pelvic floor exercises every day.",
            "Eat an iron-rich food every day during my period.",
            "Ask my doctor whether I need folic acid or a prenatal vitamin.",
            "Eat a calcium-rich food every day: milk, curd, ragi, tofu or greens.",
            "Use a heat pad, a walk or stretching for period pain before reaching for painkillers.",
        ]
        case (.womensHealth, .check): [
            "Alert me if my period is more than 7 days late.",
            "Alert me if my cycle is longer than 35 days.",
            "Alert me if I have more than 3 heavy days in a period.",
            "Remind me to log my period every evening.",
            "Remind me to check my breasts every month.",
            "Remind me when a screening is due.",
        ]
        case (.mind, .goal): [
            "Log my mood every day.",
            "Do 5 minutes of slow breathing every day.",
            "Get outside for 20 minutes every day.",
            "Talk to a friend or family member twice a week.",
            "Keep screens out of bed every night.",
            "Do a mood check every 2 weeks.",
        ]
        case (.mind, .check): [
            "Alert me if my mood is low 3 days in a row.",
            "Alert me if my PHQ-9 score is 10 or more.",
            "Alert me if my GAD-7 score is 10 or more.",
            "Remind me to log my mood every evening.",
            "Remind me to do a mood check every 2 weeks.",
        ]
        case (.mensHealth, .goal): [
            "Keep my waist under 94 cm.",
            "Have at least 3 alcohol-free days every week.",
            "Do 2 strength workouts every week.",
            "Measure my blood pressure once a week.",
            "Do my testicular self-check every month.",
            "Talk to someone I trust when I'm feeling low.",
        ]
        case (.mensHealth, .check): [
            "Alert me if my blood pressure is 140/90 or higher.",
            "Alert me if I get up to pee 2 or more times a night.",
            "Alert me if my mood check-in is 3 or more.",
            "Remind me to do a testicular self-check every month.",
            "Remind me to check my blood pressure every Sunday.",
            "Remind me when a screening is due.",
        ]
        case (.fatLoss, .goal): [
            "Work out on at least 4 days per week.",
            "Walk 8,000 steps or more on 5 days per week.",
            "Burn 400 kcal of active energy on most days.",
            "Do 2 strength sessions every week to keep muscle.",
            "Swap one sitting hour for a walk each day.",
            "Lose weight gradually, about 0.5 kg a week at most.",
        ]
        case (.fatLoss, .check): [
            "Alert me if I miss workouts 3 days in a row.",
            "Remind me to log my weight every week.",
            "Alert me if daily steps drop below 4,000 for 2 days in a row.",
            "Remind me to drink water before each workout.",
        ]
        case (.weightGain, .goal): [
            "Strength train 3 days per week.",
            "Eat 120 g of protein or more every day.",
            "Have a protein-rich snack after each workout.",
            "Gain weight gradually, about 0.25 to 0.5 kg a week.",
            "Add weight to my main lifts every 2 weeks.",
            "Sleep at least 7 hours on 5 nights per week.",
        ]
        case (.weightGain, .check): [
            "Remind me to log my weight every week.",
            "Alert me if protein is under 80 g for 2 days in a row.",
            "Remind me to eat within an hour after training.",
        ]
        case (.bodyRecomposition, .goal): [
            "Strength train 3 to 4 days per week.",
            "Eat protein with every meal.",
            "Walk 7,000 steps or more every day.",
            "Measure my waist every 2 weeks.",
            "Keep body weight within 1 kg of today's this month.",
            "Add one rep or a little weight to a lift each week.",
        ]
        case (.bodyRecomposition, .check): [
            "Remind me to log workouts after each session.",
            "Alert me if I skip strength training for a week.",
            "Remind me to measure my waist every 2 weeks.",
        ]
        case (.leanBulking, .goal): [
            "Strength train 4 days per week.",
            "Eat 140 g of protein or more every day.",
            "Gain no more than 0.5 kg a week.",
            "Set a new best on a main lift each month.",
            "Sleep at least 7 hours on 5 nights per week.",
            "Keep cardio to 2 light sessions a week.",
        ]
        case (.leanBulking, .check): [
            "Alert me if weight rises more than 1 kg in a week.",
            "Remind me to log my lifts after each session.",
            "Remind me to weigh in every week.",
        ]
        case (.endurance, .goal): [
            "Do 150 minutes of cardio every week.",
            "Make one session a week 10 minutes longer.",
            "Do a long run or ride every weekend.",
            "Spend 30 minutes in zone 2 three times a week.",
            "Take one full rest day every week.",
            "Run 5 km without stopping this month.",
        ]
        case (.endurance, .check): [
            "Alert me if I go a week without cardio.",
            "Alert me if resting heart rate stays 5 bpm above normal for 3 days.",
            "Remind me to stretch after every session.",
        ]
        case (.cardio, .goal): [
            "Do 30 minutes of cardio on 5 days per week.",
            "Reach 150 minutes of cardio every week.",
            "Start workouts by 7 AM on weekdays.",
            "Add one interval session each week.",
            "Walk briskly for 20 minutes after dinner.",
            "Spend 30 minutes in zone 2 three times a week.",
        ]
        case (.cardio, .check): [
            "Remind me to warm up before each session.",
            "Alert me if I miss cardio 3 days in a row.",
            "Remind me to log how hard each session felt.",
        ]
        }
    }
}

// MARK: - Custom goal form

/// Something a custom goal or check can measure.
struct GoalMetric: Identifiable, Hashable {
    enum Input: Hashable {
        /// A number in `range`, moved in `step`s, starting at `start`.
        case number(ClosedRange<Double>, step: Double, start: Double)
        /// A time of day in minutes after midnight, moved in 15-minute steps.
        case time(start: Int)
    }

    /// Whether the value is counted per day or per week.
    enum Period: Hashable { case daily, weekly }

    let id: String
    let name: String
    /// How it reads mid-sentence: "resting heart rate", "HbA1c".
    let phrase: String
    let unit: String
    let input: Input
    var period: Period = .daily

    var isTime: Bool {
        if case .time = input { return true }
        return false
    }

    /// Whether the phrase takes a plural verb ("workouts drop", "tired days go").
    var isPlural: Bool {
        ["workouts", "strength sessions", "daily steps", "tired days", "symptom-free days",
         "symptom notes", "naps", "doses on time"].contains(phrase)
    }

    var start: Double {
        switch input {
        case let .number(_, _, start): start
        case let .time(start): Double(start)
        }
    }

    var step: Double {
        switch input {
        case let .number(_, step, _): step
        case .time: 15
        }
    }

    var range: ClosedRange<Double> {
        switch input {
        case let .number(range, _, _): range
        case .time: 0...(24 * 60 - 15)
        }
    }

    /// "7 hours", "7.5 hours", "65 bpm", "90%", "10:30 PM".
    func format(_ value: Double) -> String {
        if isTime {
            let minutes = Int(value)
            var parts = DateComponents()
            parts.hour = minutes / 60
            parts.minute = minutes % 60
            let date = Day.calendar.date(from: parts) ?? .now
            return date.formatted(date: .omitted, time: .shortened)
        }
        let number = step < 1 && value.rounded() != value
            ? value.formatted(.number.precision(.fractionLength(1)))
            : value.formatted(.number.precision(.fractionLength(0)))
        switch unit {
        case "": return number
        case "%": return "\(number)%"
        default: return "\(number) \(unit)"
        }
    }
}

/// What the measure should do.
enum GoalRule: String, Hashable, CaseIterable {
    case atLeast, atMost, between, above, below, remind

    func title(for metric: GoalMetric) -> String {
        switch self {
        case .atLeast: "At least a number"
        case .atMost: metric.isTime ? "No later than a time" : "No more than a number"
        case .between: metric.isTime ? "Within a time window" : "Within a range"
        case .above: metric.isTime ? "Alert if it's later than…" : "Alert if it goes above…"
        case .below: "Alert if it drops below…"
        case .remind: "Just remind me to log it"
        }
    }

    var needsValue: Bool { self != .remind }

    static func options(for kind: GoalKind, metric: GoalMetric) -> [GoalRule] {
        switch (kind, metric.isTime) {
        case (.goal, false): [.atLeast, .atMost, .between]
        case (.goal, true): [.between, .atMost]
        case (.check, false): [.above, .below, .remind]
        case (.check, true): [.above, .remind]
        }
    }
}

/// How often it applies.
enum GoalCadence: Hashable {
    case everyDay
    case daysPerWeek(Int)
    case thisMonth
    case anyDay
    case inARow(Int)
    case daily
    case weekly
    case anyWeek
    case weeksInARow(Int)

    func title(dayWord: String) -> String {
        switch self {
        case .everyDay: "Every \(dayWord)"
        case let .daysPerWeek(count): "\(count) \(dayWord)s per week"
        case .thisMonth: "Across this month"
        case .anyDay: "Any single \(dayWord)"
        case let .inARow(count): "\(count) \(dayWord)s in a row"
        case .daily: "Every day"
        case .weekly: "Every week"
        case .anyWeek: "Any single week"
        case let .weeksInARow(count): "\(count) weeks in a row"
        }
    }

    func phrase(dayWord: String) -> String {
        switch self {
        case .everyDay: " every \(dayWord)"
        case let .daysPerWeek(count): " on \(count) \(dayWord)s per week"
        case .thisMonth: " this month"
        case .anyDay: ""
        case let .inARow(count): " for \(count) \(dayWord)s in a row"
        case .daily: " every day"
        case .weekly: " every week"
        case .anyWeek: " in any week"
        case let .weeksInARow(count): " for \(count) weeks in a row"
        }
    }

    /// Weekly measures (sessions, cardio minutes, tired days) count by the week.
    static func options(for kind: GoalKind, rule: GoalRule, metric: GoalMetric) -> [GoalCadence] {
        switch (kind, rule, metric.period) {
        case (_, .remind, _): [.daily, .weekly]
        case (.goal, _, .daily): [.everyDay, .daysPerWeek(5), .thisMonth]
        case (.goal, _, .weekly): [.weekly, .thisMonth]
        case (.check, _, .daily): [.anyDay, .inARow(2), .inARow(3)]
        case (.check, _, .weekly): [.anyWeek, .weeksInARow(2)]
        }
    }
}

/// Answers so far in the custom goal form, and the sentence they make.
struct GoalDraft: Hashable {
    var kind: GoalKind
    var area: TrackArea
    var metric: GoalMetric?
    var rule: GoalRule?
    var low: Double = 0
    var high: Double = 0
    var cadence: GoalCadence?

    var sentence: String {
        guard let metric, let rule else { return "" }
        let low = metric.format(low), high = metric.format(high)
        let body: String = switch rule {
        case .atLeast: "Keep \(metric.phrase) at \(low) or more"
        case .atMost: metric.isTime ? "Keep \(metric.phrase) no later than \(low)" : "Keep \(metric.phrase) at \(low) or less"
        case .between: "Keep \(metric.phrase) between \(low) and \(high)"
        case .above: metric.isTime
            ? "Alert me if \(metric.phrase) is later than \(low)"
            : "Alert me if \(metric.phrase) \(metric.isPlural ? "go" : "goes") above \(low)"
        case .below: "Alert me if \(metric.phrase) \(metric.isPlural ? "drop" : "drops") below \(low)"
        case .remind: "Remind me to log \(metric.phrase)"
        }
        let text = body + (cadence?.phrase(dayWord: area.dayWord) ?? "") + "."
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
