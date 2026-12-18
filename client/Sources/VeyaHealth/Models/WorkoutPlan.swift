import Foundation
import SwiftData

/// A personal workout plan: four weeks of sessions built from the user's answers
/// (what they train for, level, days, time, equipment, what they enjoy, what to
/// work around) and their Health Profile (a back problem, blood-pressure
/// medicine, blood sugar, their usual steps). The structure comes from
/// `WorkoutPlanner`'s rules, so it's always safe; Care+ explains it.
/// See DESIGN.md › Personal Workout Plans.
@Model
final class WorkoutPlan {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var createdAt: Date
    var startDate: Date
    var answersJSON: String
    var contentJSON: String
    @Relationship(deleteRule: .cascade, inverse: \WorkoutLog.plan) var logs: [WorkoutLog] = []

    /// Starts on the day the instant `startDate` falls on.
    init(answers: WorkoutAnswers, content: PlanContent, startDate: Date = .now) {
        self.createdAt = .now
        self.startDate = Day.key(of: startDate)
        self.answersJSON = Self.encode(answers)
        self.contentJSON = Self.encode(content)
    }

    var answers: WorkoutAnswers {
        get { Self.decode(answersJSON) ?? WorkoutAnswers() }
        set { answersJSON = Self.encode(newValue) }
    }

    var content: PlanContent {
        get { Self.decode(contentJSON) ?? PlanContent() }
        set { contentJSON = Self.encode(newValue) }
    }

    /// 1...4.
    var week: Int {
        let days = Day.distance(from: Day.key(fromKey: startDate), to: Day.today)
        return min(4, max(1, days / 7 + 1))
    }

    /// The session on the day `day` (a key).
    func session(on day: Date) -> PlanSession? {
        let weekday = Day.weekday(Day.key(fromKey: day))
        return content.sessions.first { $0.weekday == weekday }
    }

    /// The session's log on the day `date` (a key).
    func log(for session: PlanSession, on date: Date) -> WorkoutLog? {
        let day = Day.key(fromKey: date)
        return logs.first { $0.sessionID == session.id && $0.day == day }
    }

    /// Workouts marked done in the current week (Monday to Sunday).
    var doneThisWeek: Int {
        let today = Day.today
        let mondayOffset = (Day.weekday(today) + 5) % 7
        let monday = Day.adding(-mondayOffset, to: today)
        return logs.filter { $0.done && $0.day >= monday && Day.counts($0.day) }.count
    }

    /// Made before the gym set: its strength sessions still list other exercises.
    var needsGymSet: Bool {
        let content = content
        return content.exerciseSet != WorkoutPlanner.gymSet && !content.sessions.isEmpty
    }

    /// Moves the plan onto the gym set (`WorkoutPlanner.withGymSet`). Once: after it, `needsGymSet` is false.
    func adoptGymSet(context: PlanContext) {
        guard needsGymSet else { return }
        content = WorkoutPlanner.withGymSet(content, answers: answers, context: context)
    }

    private static func encode<T: Encodable>(_ value: T) -> String {
        (try? String(data: JSONEncoder().encode(value), encoding: .utf8)) ?? ""
    }

    private static func decode<T: Decodable>(_ text: String) -> T? {
        try? JSONDecoder().decode(T.self, from: Data(text.utf8))
    }
}

/// One session on one day: what was ticked off, and whether it's done.
@Model
final class WorkoutLog {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var day: Date
    var sessionID: String
    var ticked: [String]
    var done: Bool
    var plan: WorkoutPlan?

    /// `day` is a day key.
    init(day: Date, sessionID: String) {
        self.day = Day.key(fromKey: day)
        self.sessionID = sessionID
        self.ticked = []
        self.done = false
    }
}

// MARK: - Answers

enum TrainingGoal: String, Codable, CaseIterable, Identifiable, Hashable {
    case fatLoss, bodyRecomposition, leanBulking, weightGain, endurance, cardio
    var id: Self { self }

    /// The matching goals area, for its colour and icon.
    var area: TrackArea {
        switch self {
        case .fatLoss: .fatLoss
        case .bodyRecomposition: .bodyRecomposition
        case .leanBulking: .leanBulking
        case .weightGain: .weightGain
        case .endurance: .endurance
        case .cardio: .cardio
        }
    }

    var title: String { area.title }
}

enum TrainingLevel: String, Codable, CaseIterable, Identifiable, Hashable {
    case new, some, regular
    var id: Self { self }
    var title: String {
        switch self {
        case .new: "New to exercise"
        case .some: "Some experience"
        case .regular: "I train regularly"
        }
    }
    var detail: String {
        switch self {
        case .new: "Little or no exercise lately"
        case .some: "Active now and then"
        case .regular: "Two or more workouts most weeks"
        }
    }
}

enum Equipment: String, Codable, CaseIterable, Identifiable, Hashable {
    case none, basic, gym
    var id: Self { self }
    var title: String {
        switch self {
        case .none: "No equipment"
        case .basic: "Dumbbells or bands"
        case .gym: "A full gym"
        }
    }
}

enum Activity: String, Codable, CaseIterable, Identifiable, Hashable {
    case walking, running, cycling, swimming, strength, yoga, hiit
    var id: Self { self }
    var title: String {
        switch self {
        case .walking: "Walking"
        case .running: "Running"
        case .cycling: "Cycling"
        case .swimming: "Swimming"
        case .strength: "Strength"
        case .yoga: "Yoga"
        case .hiit: "HIIT"
        }
    }
    var symbol: String {
        switch self {
        case .walking: "figure.walk"
        case .running: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .swimming: "figure.pool.swim"
        case .strength: "dumbbell.fill"
        case .yoga: "figure.yoga"
        case .hiit: "bolt.heart.fill"
        }
    }
}

enum BodyLimit: String, Codable, CaseIterable, Identifiable, Hashable {
    case back, knees, shoulders, wrists, ankles
    var id: Self { self }
    var title: String { rawValue.capitalized }
}

struct WorkoutAnswers: Codable, Hashable {
    var goal: TrainingGoal = .fatLoss
    var level: TrainingLevel = .some
    /// Calendar weekdays, 1 = Sunday.
    var days: Set<Int> = [2, 4, 6]
    var minutes: Int = 30
    var equipment: Equipment = .none
    var likes: Set<Activity> = [.walking, .strength]
    var limits: Set<BodyLimit> = []
    /// How the strength days divide the body. Nil for plans made before splits: full body.
    var split: WorkoutSplit?
}

// MARK: - Splits

/// How a week's strength days divide the body. Each split is a cycle of day types the strength days go through in
/// order (Push, Pull, Legs, Push…); the Health Profile still decides which moves each day may use.
enum WorkoutSplit: String, Codable, CaseIterable, Identifiable, Hashable {
    case fullBody, upperLower, pushPull, pushPullLegs, arnold, pplUpperLower, bro
    var id: Self { self }

    var title: String {
        switch self {
        case .fullBody: "Full body"
        case .upperLower: "Upper / Lower"
        case .pushPull: "Push / Pull with legs"
        case .pushPullLegs: "Push / Pull / Legs"
        case .arnold: "Arnold split"
        case .pplUpperLower: "Push / Pull / Legs + Upper / Lower"
        case .bro: "Bro split"
        }
    }

    /// What its days train.
    var detail: String {
        switch self {
        case .fullBody: "Every muscle group in every session"
        case .upperLower: "Upper body, then lower body"
        case .pushPull: "Two days, no separate leg day: push muscles with quads, then pull muscles with hamstrings"
        case .pushPullLegs: "Chest, shoulders and triceps · back and biceps · legs"
        case .arnold: "Chest and back · shoulders and arms · legs"
        case .pplUpperLower: "Push, pull and legs, then upper and lower"
        case .bro: "One group a day: chest, back, legs, shoulders, arms"
        }
    }

    /// The day types the strength days go through, in order.
    var cycle: [SplitDay] {
        switch self {
        case .fullBody: [.fullBody]
        case .upperLower: [.upper, .lower]
        case .pushPull: [.pushLegs, .pullLegs]
        case .pushPullLegs: [.push, .pull, .legs]
        case .arnold: [.chestBack, .shouldersArms, .legs]
        case .pplUpperLower: [.push, .pull, .legs, .upper, .lower]
        case .bro: [.chest, .back, .legs, .shoulders, .arms]
        }
    }

    /// Strength days it needs a week, so no day type is left out.
    var strengthDays: Int { cycle.count }
}

/// One strength day of a split: its name and the muscle groups it trains, most important first.
enum SplitDay: String, Codable, Hashable {
    case fullBody, upper, lower, pushLegs, pullLegs, push, pull, legs, chestBack, shouldersArms, chest, back, shoulders, arms

    var title: String {
        switch self {
        case .fullBody: "Full body"
        case .upper: "Upper body"
        case .lower: "Lower body"
        case .push: "Push day"
        case .pull: "Pull day"
        case .pushLegs: "Push and quads"
        case .pullLegs: "Pull and hamstrings"
        case .legs: "Legs day"
        case .chestBack: "Chest and back"
        case .shouldersArms: "Shoulders and arms"
        case .chest: "Chest day"
        case .back: "Back day"
        case .shoulders: "Shoulders day"
        case .arms: "Arms day"
        }
    }

    /// The session's focus line: "Chest · shoulders · triceps".
    var focus: String {
        switch self {
        case .fullBody: "Legs, push, pull and core"
        case .upper: "Chest · back · shoulders · arms"
        case .lower: "Quads · hamstrings · glutes · calves"
        case .pushLegs: "Chest · shoulders · triceps · quads · calves"
        case .pullLegs: "Back · biceps · rear shoulders · hamstrings · glutes"
        case .push: "Chest · shoulders · triceps"
        case .pull: "Back · rear shoulders · biceps"
        case .legs: "Quads · hamstrings · glutes · calves"
        case .chestBack: "Chest · back"
        case .shouldersArms: "Shoulders · biceps · triceps"
        case .chest: "Chest · triceps"
        case .back: "Back · lower back · biceps"
        case .shoulders: "Shoulders · rear shoulders"
        case .arms: "Biceps · triceps"
        }
    }
}


// MARK: - Plan content

/// Something from the Health Profile the plan works around.
struct PlanNote: Codable, Hashable, Identifiable {
    let symbol: String
    /// Which records it comes from: "Symptoms · Prescriptions".
    let source: String
    let text: String
    var id: String { text }
}

struct PlanExercise: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    var sets: Int?
    var reps: String?
    var seconds: Int?
    var minutes: Int?
    /// "easy pace, you can still talk".
    var effort: String?
    /// Rest between sets, in seconds.
    var rest: Int?
    /// An easier version, or a safety cue.
    var note: String?

    /// "3 × 10 · rest 60 s", "4 × 30 s", "22 min · easy pace". Weeks 2 and 3 add a
    /// little (a set, 5 seconds, 10% more time); week 4 holds week 3.
    func prescription(week: Int) -> String {
        let step = min(max(week, 1), 3) - 1
        var text: String
        if let minutes {
            let grown = Int((Double(minutes) * (1 + 0.1 * Double(step))).rounded())
            text = "\(grown) min"
            if let effort { text += " · \(effort)" }
            return text
        }
        let setCount = sets.map { min($0 + (step >= 2 ? 1 : 0), 4) }
        if let seconds {
            let grown = seconds + 5 * step
            text = setCount.map { "\($0) × \(grown) s" } ?? "\(grown) s"
        } else {
            text = setCount.map { "\($0) × \(reps ?? "10")" } ?? (reps ?? "")
        }
        if let rest { text += " · rest \(rest) s" }
        return text
    }
}

struct PlanSession: Codable, Hashable, Identifiable {
    enum Kind: String, Codable, Hashable {
        case strength, cardio, mobility
        var symbol: String {
            switch self {
            case .strength: "dumbbell.fill"
            case .cardio: "heart.circle.fill"
            case .mobility: "figure.yoga"
            }
        }
        var title: String { rawValue.capitalized }
    }

    let id: String
    /// Calendar weekday, 1 = Sunday.
    let weekday: Int
    let kind: Kind
    let title: String
    let focus: String
    let minutes: Int
    let warmup: [PlanExercise]
    let main: [PlanExercise]
    let cooldown: [PlanExercise]

    var all: [PlanExercise] { warmup + main + cooldown }
}

struct PlanContent: Codable, Hashable {
    var title = ""
    var summary = ""
    var targets: [String] = []
    var sessions: [PlanSession] = []
    var notes: [PlanNote] = []
    /// Which exercise list the strength sessions were made from: `WorkoutPlanner.gymSet`
    /// for the gym set. A plan from before it has none (see `WorkoutPlan.adoptGymSet`).
    var exerciseSet: Int?
}

// MARK: - Health Profile

/// What the plan takes from the user's records.
struct PlanContext {
    var backCare = false
    var bloodPressure = false
    var statin = false
    var bloodSugar = false
    var dizziness = false
    var averageSteps = 7000
    var notes: [PlanNote] = []
    /// From the profile: no floor work lying on the back, no intervals or running.
    var pregnant = false
    /// From the profile: arthritis, a BMI in the obese range or pregnancy keep cardio low-impact.
    var lowImpact = false
    var deskJob = false
    /// Women-friendly is on: pelvic floor sets in mobility days and cool-downs,
    /// and the cycle tip on each session. See DESIGN.md › Women-friendly.
    var women = false
    /// Men-friendly is on: heart and strength notes, and the session tip.
    var men = false
    /// Prostate symptoms (Men-friendly): pelvic floor sets help with urgency and dribbling.
    var menPelvic = false
    /// Pelvic floor sets in mobility days and cool-downs.
    var pelvic: Bool { women || menPelvic }
    /// Injuries from the profile, for the planner and to preselect in the form.
    var profileLimits: Set<BodyLimit> = []
    /// From the profile's activity level, to preselect in the form.
    var suggestedLevel: TrainingLevel?
    /// From the profile's main focus, to preselect in the form.
    var suggestedGoal: TrainingGoal?

    @MainActor
    static func build(notes: [SymptomNote], documents: [MedicalDocument], now: Date = .now) -> PlanContext {
        let calendar = Day.calendar
        var context = PlanContext()
        func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }
        let recent = notes.filter { $0.createdAt >= (calendar.date(byAdding: .day, value: -60, to: now) ?? now) }
        let prescriptions = documents.counted.filter { $0.kind == .prescription && ($0.endDate ?? .distantFuture) > now }

        // A back problem: a muscles-and-joints note mentioning the back, or physiotherapy.
        let backNote = recent.first { $0.category == .ortho && $0.text.lowercased().contains("back") }
        let physio = prescriptions.first { $0.category == .bones }
        if backNote != nil || physio != nil {
            context.backCare = true
            let from = [backNote.map { "back stiffness noted \(day($0.createdAt))" }, physio.map { "\($0.displayTitle.lowercased()) since \(day($0.createdAt))" }]
                .compactMap { $0 }.joined(separator: " and ")
            context.notes.append(PlanNote(
                symbol: "figure.walk",
                source: [backNote == nil ? nil : "Symptoms", physio == nil ? nil : "Prescriptions"].compactMap { $0 }.joined(separator: " · "),
                text: "Your \(from): no deadlifts, back extensions or loaded crunches. Leg curls and supported knee raises instead, plus a mobility day."
            ))
        }
        if let bp = prescriptions.first(where: { $0.category == .bloodPressure }) {
            context.bloodPressure = true
            context.notes.append(PlanNote(
                symbol: "heart.fill",
                source: "Prescriptions",
                text: "\(bp.items.first?.name ?? bp.displayTitle) for blood pressure since \(day(bp.createdAt)): no all-out lifts or breath-holding. Breathe out on the effort, steady cardio over sprints, and stand up slowly after floor work."
            ))
        }
        if let statin = prescriptions.first(where: { $0.category == .heart }) {
            context.statin = true
            context.notes.append(PlanNote(
                symbol: "pills.fill",
                source: "Prescriptions",
                text: "\(statin.items.first?.name ?? statin.displayTitle): tell your doctor about any unusual muscle pain or weakness."
            ))
        }
        let sugar = documents.counted
            .filter { $0.kind == .labReport }
            .sorted { $0.createdAt > $1.createdAt }
            .lazy.compactMap { report in report.results.first { $0.key == "hba1c" && $0.flag != .normal }.map { (report, $0) } }
            .first
        if let match = sugar {
            let (report, value) = match
            context.bloodSugar = true
            context.notes.append(PlanNote(
                symbol: "testtube.2",
                source: "Lab Reports",
                text: "HbA1c \(value.display) on \(day(report.createdAt)): regular cardio and a 10-minute walk after meals help blood sugar."
            ))
        }
        if recent.contains(where: { $0.text.lowercased().contains("dizz") }) {
            context.dizziness = true
            context.notes.append(PlanNote(
                symbol: "exclamationmark.triangle.fill",
                source: "Symptoms",
                text: "A recent note mentions dizziness: stop and sit down if you feel light-headed, and mention it to your doctor."
            ))
        }
        context.addProfile(UserProfile.current)
        let steps = (1...14).compactMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: now)) }.map { SampleDaily.values(for: $0).steps }
        context.averageSteps = Int(steps.reduce(0, +) / Double(max(steps.count, 1)))
        context.notes.append(PlanNote(
            symbol: "figure.walk.motion",
            source: "Daily Metrics",
            text: "You average \(context.averageSteps.formatted()) steps a day, so cardio starts from there and builds about 10% a week."
        ))
        return context
    }

    /// Body limits the records and profile point to, to preselect in the form.
    var suggestedLimits: Set<BodyLimit> {
        let fromRecords: Set<BodyLimit> = backCare ? [.back] : []
        return fromRecords.union(profileLimits)
    }

    /// What Edit profile says: conditions the records may not show yet,
    /// injuries, pregnancy, BMI, smoking, work and activity level.
    @MainActor
    private mutating func addProfile(_ person: UserProfile) {
        let source = "Your profile"
        func note(_ symbol: String, _ text: String) {
            notes.append(PlanNote(symbol: symbol, source: source, text: text))
        }
        let injuries = person.details.injuries ?? []
        profileLimits = Set(injuries.compactMap(\.limit))
        if person.has(.arthritis) { profileLimits.insert(.knees) }
        if !injuries.isEmpty {
            let named = injuries.filter { $0 != .recentSurgery }.map { $0.title.lowercased() }.sorted()
            if !named.isEmpty {
                note("bandage.fill", "Your \(ListFormatter.localizedString(byJoining: named)): moves that load \(named.count == 1 ? "it" : "them") are swapped for gentler ones or left out.")
            }
            if injuries.contains(.lowerBack) { backCare = true }
        }
        if let own = person.details.otherInjuries, !own.isEmpty {
            note("bandage.fill", "Also in your profile: \(ListFormatter.localizedString(byJoining: own.map { $0.lowercased() })). The plan can't adjust moves for these on its own, so skip anything that hurts and check with a physio.")
        }
        if injuries.contains(.recentSurgery) {
            suggestedLevel = .new
            note("cross.case.fill", "Recent surgery: get your surgeon's go-ahead before starting, and begin at the easiest version of every move.")
        }
        if person.has(.highBloodPressure), !bloodPressure {
            bloodPressure = true
            note("heart.fill", "High blood pressure: no all-out lifts or breath-holding. Breathe out on the effort, and steady cardio over sprints.")
        }
        if person.has(.heartCondition) {
            bloodPressure = true
            note("heart.text.square.fill", "A heart condition: check this plan with your cardiologist first, and keep to an effort where you can still talk.")
        }
        if person.has(.diabetes) || person.has(.prediabetes), !bloodSugar {
            bloodSugar = true
            note("drop.fill", "\(person.has(.diabetes) ? "Diabetes" : "Prediabetes"): regular cardio and a 10-minute walk after meals help blood sugar\(person.has(.diabetes) ? ". Keep a sugary snack nearby in case of a low" : "").")
        }
        if person.has(.asthma) {
            note("lungs.fill", "Asthma: keep your inhaler nearby, warm up for longer, and ease off in cold or smoky air.")
        }
        if person.has(.arthritis) {
            lowImpact = true
            note("figure.pool.swim", "Arthritis: cycling, swimming and walking over running and jumping, to go easy on your joints.")
        }
        if let bmi = person.bmi, bmi >= 27.5 {
            lowImpact = true
            note("scalemass.fill", "A BMI of \(bmi.formatted(.number.precision(.fractionLength(1)))): low-impact cardio first, so your knees and ankles get used to it.")
        }
        if person.isPregnant {
            pregnant = true
            lowImpact = true
            note("figure.stand.dress", "Pregnancy: no lying flat on your back, no breath-holding, no intervals, and an effort where you can still talk. Check the plan with your doctor.")
        } else if person.isPostpartum {
            suggestedLevel = .new
            note("figure.and.child.holdinghands", "After having a baby: get your doctor's OK first, and build back up from walking and gentle core work.")
        }
        if person.womensHealthEnabled {
            women = true
            let cycle = CycleCache.summary
            switch person.stage ?? .periods {
            case .periods, .trying:
                note("circle.dashed", "Cycle-synced: push harder in the two weeks after your period starts, and ease off with lighter weights or mobility in the days before and during it. Each session shows where you are in your cycle.")
            case .perimenopause:
                note("figure.strengthtraining.traditional", "Perimenopause: strength work keeps bones and muscle strong as hormones change. Each session shows where you are in your cycle.")
            case .menopause:
                note("figure.strengthtraining.traditional", "Around menopause: strength and weight-bearing work keep bones strong.")
            case .pregnant, .postpartum, .notApplicable:
                break
            }
            if cycle.heavyDaysRecent >= 3 {
                note("drop.fill", "Heavy periods can lower iron: if cardio feels unusually hard, or you feel dizzy or breathless, slow down and ask your doctor about an iron test.")
            }
            note("figure.core.training", "Pelvic floor: a short set is added to your mobility days and cool-downs. Squeeze and lift for 5 seconds, then fully let go.")
        }
        if person.mensHealthEnabled {
            men = true
            let summary = MensCache.summary
            let age = person.age ?? 0
            let highBP = person.has(.highBloodPressure) || (summary.average.map { $0.systolic >= 140 || $0.diastolic >= 90 } ?? false)
            if age >= 40 || highBP || person.has(.heartCondition) || person.runs(.heartDisease) {
                note("heart.fill", "Heart first: a longer warm-up, and effort that builds over the first two weeks. Stop and get checked for chest pain, unusual breathlessness or dizziness.")
            }
            if highBP {
                note("heart.text.square.fill", "Blood pressure: breathe out as you push, never hold your breath on a lift, and skip one-rep maxes.")
            }
            if age >= 40 {
                note("figure.strengthtraining.traditional", "From your 40s men lose muscle each year: strength work twice a week holds on to it, and helps blood sugar and testosterone too.")
            }
            if let prostate = summary.prostate, prostate.score >= 8 || prostate.night >= 2 {
                menPelvic = true
                note("figure.core.training", "Pelvic floor: from your prostate check, a short set is added to mobility days and cool-downs. It helps with urgency and dribbling.")
            }
        }
        if person.details.smoking?.smokesNow == true {
            note("smoke.fill", "Smoking makes cardio feel harder: the plan builds gently, and it gets easier quickly once you cut down.")
        }
        if person.details.work == .desk {
            deskJob = true
        }
        if suggestedLevel == nil { suggestedLevel = person.details.activity?.trainingLevel }
        for focus in person.details.focus ?? [] {
            switch focus {
            case .loseWeight: suggestedGoal = .fatLoss
            case .getStronger: suggestedGoal = .bodyRecomposition
            case .moreEnergy: suggestedGoal = .cardio
            default: continue
            }
            break
        }
    }
}

// MARK: - Planner

/// Builds a four-week plan from the answers and the Health Profile: a weekly mix
/// of strength, cardio and mobility for the goal, strength exercises from the gym
/// set (the 23 with a demo) and away from any limits, sets and reps for the goal and level,
/// cardio for what they enjoy, and progression week to week.
enum WorkoutPlanner {
    private enum Pattern { case squat, push, hinge, pull, core, hips, shoulder, arms }

    /// The muscle group a move trains, for the split days (`SplitDay.slots`); `Pattern` is the full-body
    /// session's coarser grouping.
    enum Muscle: Hashable { case chest, back, lowerBack, shoulders, rearShoulders, biceps, triceps, quads, hamstrings, glutes, calves, core }

    private struct Move {
        let name: String
        let pattern: Pattern
        let muscle: Muscle
        var avoid: Set<BodyLimit> = []
        /// Lying on the back or the front, or crunching against a weight: left out in pregnancy.
        var notInPregnancy = false
        var perSide = false
        var easier: String?
    }

    /// The gym set's number in `PlanContent.exerciseSet`.
    static let gymSet = 2

    /// The gym set: the 23 machine, cable and Smith machine exercises that have a demo
    /// (`ExerciseDemos`; the names are its catalogue's). A strength session's Workout list
    /// is made only from these, so every row has its figure. In each group the first goes
    /// to the first session of the week that trains it, the next to the following one.
    private static let moves: [Move] = [
        Move(name: "Leg press", pattern: .squat, muscle: .quads, easier: "Lighter weight, smaller range"),
        Move(name: "Leg extension", pattern: .squat, muscle: .quads, avoid: [.knees], easier: "Lighter weight, slow on the way down"),
        Move(name: "Smith machine bench press", pattern: .push, muscle: .chest, avoid: [.shoulders], notInPregnancy: true, easier: "Lighter bar, stop a little above the chest"),
        Move(name: "Smith machine incline press", pattern: .push, muscle: .chest, avoid: [.shoulders], notInPregnancy: true, easier: "Lighter bar, smaller range"),
        Move(name: "Pec deck", pattern: .push, muscle: .chest, easier: "Lighter weight, smaller range"),
        Move(name: "Smith machine Romanian deadlift", pattern: .hinge, muscle: .hamstrings, avoid: [.back], easier: "Lighter bar, stop at the knees"),
        Move(name: "Lying leg curl", pattern: .hinge, muscle: .hamstrings, notInPregnancy: true, easier: "Lighter weight, slow on the way down"),
        Move(name: "Back extension", pattern: .hinge, muscle: .lowerBack, avoid: [.back], notInPregnancy: true, easier: "Smaller range, hands across the chest"),
        Move(name: "Lat pulldown", pattern: .pull, muscle: .back, easier: "Lighter weight, pull to the chin"),
        Move(name: "Seated cable row", pattern: .pull, muscle: .back, easier: "Lighter weight, sit tall"),
        Move(name: "Cable crunch", pattern: .core, muscle: .core, avoid: [.back, .knees], notInPregnancy: true, easier: "Lighter weight, smaller curl"),
        Move(name: "Captain's chair knee raise", pattern: .core, muscle: .core, avoid: [.shoulders], notInPregnancy: true, easier: "One knee at a time"),
        Move(name: "Hip abduction machine", pattern: .hips, muscle: .glutes, easier: "Lighter weight, smaller range"),
        Move(name: "Cable glute kickback", pattern: .hips, muscle: .glutes, perSide: true, easier: "Lighter weight, hold the machine"),
        Move(name: "Seated calf raise", pattern: .hips, muscle: .calves, avoid: [.ankles], easier: "Lighter weight, pause at the top"),
        Move(name: "Machine shoulder press", pattern: .shoulder, muscle: .shoulders, avoid: [.shoulders, .back], easier: "Lighter weight, stop short of straight arms"),
        Move(name: "Cable lateral raise", pattern: .shoulder, muscle: .shoulders, perSide: true, easier: "Very light, slow"),
        Move(name: "Reverse pec deck", pattern: .shoulder, muscle: .rearShoulders, easier: "Lighter weight, smaller range"),
        Move(name: "Cable biceps curl", pattern: .arms, muscle: .biceps, easier: "Lighter weight, elbows by your sides"),
        Move(name: "Cable triceps pushdown", pattern: .arms, muscle: .triceps, easier: "Lighter weight, elbows by your sides"),
        Move(name: "Rope hammer curl", pattern: .arms, muscle: .biceps, easier: "Lighter weight, slow on the way down"),
        Move(name: "Overhead cable triceps extension", pattern: .arms, muscle: .triceps, avoid: [.shoulders], easier: "Lighter weight, smaller range"),
        Move(name: "Machine preacher curl", pattern: .arms, muscle: .biceps, easier: "Lighter weight, slow on the way down"),
    ]

    /// What a strength session trains, in order: legs, a push, the back of the legs and a
    /// pull every time, then the smaller groups take turns as time allows (A: core,
    /// shoulders, hips and calves, arms; B: arms, hips and calves, core, shoulders).
    private static func patterns(variant: Int, minutes: Int) -> [Pattern] {
        let count = moveCount(minutes)
        let tail: [Pattern] = variant % 2 == 0 ? [.core, .shoulder, .hips, .arms] : [.arms, .hips, .core, .shoulder]
        return Array(([.squat, .push, .hinge, .pull] + tail).prefix(count))
    }

    /// The limits the plan works around: the ones picked, the profile's, and a back problem in the records.
    static func limits(_ answers: WorkoutAnswers, context: PlanContext) -> Set<BodyLimit> {
        var limits = answers.limits.union(context.profileLimits)
        if context.backCare { limits.insert(.back) }
        return limits
    }

    private enum Slot { case strength, cardio, mobility }

    /// The week's mix for a goal; the first n go to the n chosen days.
    private static func mix(for goal: TrainingGoal) -> [Slot] {
        switch goal {
        case .fatLoss: [.strength, .cardio, .strength, .cardio, .cardio, .mobility, .cardio]
        case .bodyRecomposition: [.strength, .cardio, .strength, .strength, .mobility, .cardio, .cardio]
        case .leanBulking, .weightGain: [.strength, .strength, .cardio, .strength, .mobility, .strength, .cardio]
        case .endurance: [.cardio, .strength, .cardio, .cardio, .mobility, .cardio, .strength]
        case .cardio: [.cardio, .cardio, .strength, .cardio, .mobility, .cardio, .cardio]
        }
    }

    /// The week's days as strength, cardio or mobility, before any split: the goal's mix on the chosen days,
    /// Monday first, with a mobility day for a back problem (or a love of yoga).
    private static func baseSlots(_ answers: WorkoutAnswers, context: PlanContext) -> [Slot] {
        var slots = Array(mix(for: answers.goal).prefix(max(answers.days.count, 1)))
        // A back problem (or a love of yoga) gets a mobility day, taken from cardio
        // only when there are at least two cardio days to spare one.
        if context.backCare || answers.likes.contains(.yoga), !slots.contains(.mobility),
           slots.filter({ $0 == .cardio }).count >= 2, let index = slots.lastIndex(of: .cardio) {
            slots[index] = .mobility
        }
        return slots
    }

    /// Cardio days a goal keeps even when a split wants more strength days: fat loss and the cardio goals keep one.
    private static func keptCardio(_ goal: TrainingGoal) -> Int {
        [.fatLoss, .endurance, .cardio].contains(goal) ? 1 : 0
    }

    /// How a split fits the week: the strength days the goal's mix gives, and how many cardio days become strength
    /// days so every day of the split is in the week. Nil when even that isn't enough (Bro split on three days).
    struct SplitFit: Equatable {
        /// Strength days in the week with this split.
        let strengthDays: Int
        /// Cardio days that became strength days for it.
        let fromCardio: Int
        /// Mobility days that became strength days for it (never one a back problem asked for).
        var fromMobility = 0
    }

    static func fit(_ split: WorkoutSplit, answers: WorkoutAnswers, context: PlanContext) -> SplitFit? {
        let slots = baseSlots(answers, context: context)
        let strength = slots.filter { $0 == .strength }.count
        let cardio = slots.filter { $0 == .cardio }.count
        // Full body works with however many strength days the goal gives (none, for a short cardio week).
        let wanted = split == .fullBody ? strength : max(strength, split.strengthDays)
        let needed = max(0, wanted - strength)
        // Spare cardio first; then a mobility day, unless it's there for a back problem.
        let fromCardio = min(needed, max(0, cardio - keptCardio(answers.goal)))
        let mobility = context.backCare ? 0 : slots.filter { $0 == .mobility }.count
        let fromMobility = needed - fromCardio
        guard fromMobility <= mobility else { return nil }
        return SplitFit(strengthDays: wanted, fromCardio: fromCardio, fromMobility: fromMobility)
    }

    /// The split that suits the week best, without taking any cardio days: full body when starting out, when the
    /// goal is mostly cardio, in pregnancy or with two strength days or fewer (each muscle twice a week); Push /
    /// Pull / Legs for three (regular training) or six; Upper / Lower for four; the five-day hybrid for five.
    static func recommendedSplit(_ answers: WorkoutAnswers, context: PlanContext) -> WorkoutSplit {
        let strength = baseSlots(answers, context: context).filter { $0 == .strength }.count
        if answers.level == .new || context.pregnant || [.endurance, .cardio].contains(answers.goal) || strength <= 2 {
            return .fullBody
        }
        switch strength {
        case 3: return answers.level == .regular ? .pushPullLegs : .fullBody
        case 4: return .upperLower
        case 5: return .pplUpperLower
        default: return .pushPullLegs
        }
    }

    /// Why the recommended split suits the week, in a line.
    static func recommendation(_ answers: WorkoutAnswers, context: PlanContext) -> String {
        let strength = baseSlots(answers, context: context).filter { $0 == .strength }.count
        let days = "\(strength) strength day\(strength == 1 ? "" : "s")"
        switch recommendedSplit(answers, context: context) {
        case .fullBody where answers.level == .new: return "Starting out, full body trains every muscle more often with less to learn."
        case .fullBody where context.pregnant: return "In pregnancy, full body sessions keep every workout moderate."
        case .fullBody where [.endurance, .cardio].contains(answers.goal): return "Your plan is mostly cardio: full body gets the most from \(days)."
        case .fullBody: return "With \(days), full body trains each muscle \(strength >= 2 ? "twice" : "once") a week."
        case .upperLower: return "With \(days), upper and lower each come twice a week."
        case .pushPullLegs where strength >= 6: return "With \(days), push, pull and legs each come twice a week."
        case .pushPullLegs: return "With \(days) and regular training, push, pull and legs each get a day."
        case .pplUpperLower: return "With \(days), every muscle is trained twice a week."
        default: return "Suits \(days)."
        }
    }

    static func build(_ answers: WorkoutAnswers, context: PlanContext) -> PlanContent {
        let limits = Self.limits(answers, context: context)
        // Monday first.
        let days = answers.days.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }
        var slots = baseSlots(answers, context: context)
        // The split: a saved one that no longer fits the days (fewer were picked) falls back to full body.
        var split = answers.split ?? .fullBody
        var fitted = fit(split, answers: answers, context: context)
        if fitted == nil {
            split = .fullBody
            fitted = fit(.fullBody, answers: answers, context: context)
        }
        // Cardio (then mobility) days the split needs become strength days, from the end of the week back.
        var toConvert = fitted?.fromCardio ?? 0
        for index in slots.indices.reversed() where toConvert > 0 && slots[index] == .cardio {
            slots[index] = .strength
            toConvert -= 1
        }
        toConvert = fitted?.fromMobility ?? 0
        for index in slots.indices.reversed() where toConvert > 0 && slots[index] == .mobility {
            slots[index] = .strength
            toConvert -= 1
        }

        var strengthCount = 0
        var cardioCount = 0
        var seen: [SplitDay: Int] = [:]
        let lastCardio = slots.lastIndex(of: .cardio)
        var sessions: [PlanSession] = []
        for (index, weekday) in days.enumerated() where index < slots.count {
            let id = "s\(index)-\(weekday)"
            switch slots[index] {
            case .strength:
                if split == .fullBody {
                    sessions.append(strength(id: id, weekday: weekday, variant: strengthCount, answers: answers, limits: limits, context: context))
                } else {
                    let day = split.cycle[strengthCount % split.cycle.count]
                    sessions.append(splitSession(id: id, weekday: weekday, day: day, occurrence: seen[day, default: 0], answers: answers, limits: limits, context: context))
                    seen[day, default: 0] += 1
                }
                strengthCount += 1
            case .cardio:
                sessions.append(cardio(id: id, weekday: weekday, variant: cardioCount, long: index == lastCardio && answers.goal == .endurance, answers: answers, limits: limits, context: context))
                cardioCount += 1
            case .mobility:
                sessions.append(mobility(id: id, weekday: weekday, answers: answers, context: context))
            }
        }

        let cardioMinutes = sessions.filter { $0.kind == .cardio }.flatMap(\.main).compactMap(\.minutes).reduce(0, +)
        var targets = ["\(sessions.count) workouts a week"]
        if strengthCount > 0 { targets.append("\(strengthCount) strength session\(strengthCount == 1 ? "" : "s")") }
        if cardioMinutes > 0 { targets.append("\(cardioMinutes)+ cardio minutes, growing about 10% a week") }
        let stepTarget = max(6000, min(10000, ((context.averageSteps + 1500) / 500) * 500))
        targets.append("\(stepTarget.formatted()) steps a day")
        if context.bloodSugar { targets.append("A 10-minute walk after your biggest meal") }
        if context.deskJob { targets.append("Stand up and move for 2 minutes every hour at your desk") }

        var notes = context.notes
        if strengthCount > 0, split != .fullBody {
            let moved = fitted?.fromCardio ?? 0
            let mobility = fitted?.fromMobility ?? 0
            var text = "\(split.title): " + split.cycle.map(\.title).joined(separator: ", ") + "."
            if moved > 0 { text += " \(moved == 1 ? "One cardio day became a strength day" : "\(moved) cardio days became strength days") so every day of it is in the week." }
            if mobility > 0 { text += " Your mobility day became a strength day for it." }
            text += " The moves on each day still work around everything here."
            notes.insert(PlanNote(symbol: "rectangle.split.3x1", source: "Your split", text: text), at: 0)
        }
        let splitWords = strengthCount > 0 ? ", \(split.title.lowercased()) split" : ""
        return PlanContent(
            title: "\(answers.goal.title) plan",
            summary: "\(sessions.count) days a week, \(answers.minutes) minutes, \(strengthCount > 0 ? gymSummary : answers.equipment.title.lowercased())\(splitWords). Built for \(answers.level == .new ? "starting out" : answers.level == .some ? "some experience" : "regular training"), over 4 weeks.",
            targets: targets,
            sessions: sessions,
            notes: notes,
            exerciseSet: gymSet
        )
    }

    /// In the summary, where the equipment answer used to be: strength days are on gym machines whatever was picked.
    private static let gymSummary = "gym machines"

    /// A plan from before the gym set, moved onto it: every strength session's Workout
    /// list made again from the gym set (and its focus line from the new names). Days,
    /// session ids, warm-ups, cool-downs, cardio and mobility days stay, so the history holds.
    static func withGymSet(_ content: PlanContent, answers: WorkoutAnswers, context: PlanContext) -> PlanContent {
        let limits = Self.limits(answers, context: context)
        var out = content
        var variant = 0
        out.sessions = content.sessions.map { session in
            guard session.kind == .strength else { return session }
            let main = strengthMain(id: session.id, variant: variant, answers: answers, limits: limits, context: context)
            variant += 1
            return PlanSession(id: session.id, weekday: session.weekday, kind: session.kind, title: session.title, focus: main.map(\.name).prefix(3).joined(separator: ", "), minutes: session.minutes, warmup: session.warmup, main: main, cooldown: session.cooldown)
        }
        // The planner's own summary named the equipment picked.
        out.summary = content.summary.replacingOccurrences(of: ", \(answers.equipment.title.lowercased()). Built for", with: ", \(gymSummary). Built for")
        out.exerciseSet = gymSet
        return out
    }

    // MARK: Sessions

    private static func warmup(_ id: String, cardio: Bool) -> [PlanExercise] {
        [
            PlanExercise(id: "\(id)-w1", name: cardio ? "Easy walk or spin" : "March in place", minutes: 3, effort: "easy"),
            PlanExercise(id: "\(id)-w2", name: "Arm circles and leg swings", minutes: 2, effort: "loosen up"),
        ]
    }

    private static func cooldown(_ id: String, back: Bool, pelvic: Bool = false) -> [PlanExercise] {
        var out = [
            PlanExercise(id: "\(id)-c1", name: "Easy walk", minutes: 2, effort: "let your breathing settle"),
            back
                ? PlanExercise(id: "\(id)-c2", name: "Cat–cow and child's pose", seconds: 60, note: "Slow and gentle for your back")
                : PlanExercise(id: "\(id)-c2", name: "Hamstring and hip flexor stretch", seconds: 60, note: "Each side"),
        ]
        if pelvic { out.append(pelvicFloor("\(id)-c3", sets: 1)) }
        return out
    }

    /// Pelvic floor squeezes, for Women-friendly plans and men with prostate symptoms.
    private static func pelvicFloor(_ id: String, sets: Int) -> PlanExercise {
        PlanExercise(id: id, name: "Pelvic floor squeezes", sets: sets, reps: "10 × 5-second holds", note: "Lift and squeeze, then fully let go. Keep breathing.")
    }

    /// A strength session's Workout list, from the gym set only. `variant` is which strength
    /// session of the week it is (0 first). A group with nothing safe for the limits (or in
    /// pregnancy) is left out rather than filled with something else.
    static func strengthMain(id: String, variant: Int, answers: WorkoutAnswers, limits: Set<BodyLimit>, context: PlanContext) -> [PlanExercise] {
        patterns(variant: variant, minutes: answers.minutes).enumerated().compactMap { index, pattern -> PlanExercise? in
            let allowed = moves.filter { $0.pattern == pattern && safe($0, limits: limits, context: context) }
            guard !allowed.isEmpty else { return nil }
            // Each session that trains a group takes the group's next move, for variety.
            let earlier = (0..<variant).filter { patterns(variant: $0, minutes: answers.minutes).contains(pattern) }.count
            return prescribe(allowed[earlier % allowed.count], id: "\(id)-m\(index)", answers: answers, context: context)
        }
    }

    /// Whether a move is safe for the limits (and in pregnancy).
    private static func safe(_ move: Move, limits: Set<BodyLimit>, context: PlanContext) -> Bool {
        move.avoid.isDisjoint(with: limits) && !(context.pregnant && move.notInPregnancy)
    }

    /// Sets, reps and rest for the goal and level, the easier version, and the breathing cue on blood-pressure medicine.
    private static func prescribe(_ move: Move, id: String, answers: WorkoutAnswers, context: PlanContext) -> PlanExercise {
        // Longer sessions (75 minutes and up) do one more set of each move rather than ever more moves.
        let sets = (answers.level == .new ? 2 : 3) + (answers.minutes >= 75 ? 1 : 0)
        let (reps, rest): (String, Int) = switch answers.goal {
        case .leanBulking, .weightGain: ("8–10", 90)
        case .bodyRecomposition: ("10–12", 75)
        default: ("12–15", 45)
        }
        var note = move.easier.map { "Easier: \($0)" }
        if context.bloodPressure, move.pattern != .core { note = (note.map { $0 + ". " } ?? "") + "Breathe out as you push" }
        return PlanExercise(id: id, name: move.name, sets: sets, reps: move.perSide ? "\(reps) each side" : reps, rest: rest, note: note)
    }

    /// Moves a strength session has time for: 4 at 20 minutes, 7 at an hour, 8 from 75 minutes (past that, a
    /// session grows by sets and an easy cardio finish, not by more moves).
    private static func moveCount(_ minutes: Int) -> Int {
        minutes >= 75 ? 8 : minutes >= 60 ? 7 : minutes >= 45 ? 6 : minutes >= 30 ? 5 : 4
    }

    /// From 90 minutes a strength session ends with easy cardio, so its time is filled honestly: 15 minutes at 90,
    /// 30 at 120.
    private static func finisher(_ id: String, minutes: Int) -> [PlanExercise] {
        guard minutes >= 90 else { return [] }
        return [PlanExercise(id: "\(id)-f", name: "Steady bike or incline walk", minutes: minutes >= 120 ? 30 : 15, effort: "easy, you can still talk")]
    }

    /// What a split day trains, most important first: a session takes them in order until it's full. A day only
    /// ever lists its own groups (a Push day has no leg move, a Shoulders day no calves); core is the one group any
    /// day may add.
    static func slots(for day: SplitDay) -> [Muscle] {
        switch day {
        case .fullBody: [.quads, .chest, .hamstrings, .back, .core, .shoulders, .glutes]
        case .upper: [.chest, .back, .shoulders, .back, .chest, .biceps, .triceps, .rearShoulders]
        case .lower: [.quads, .hamstrings, .glutes, .quads, .hamstrings, .calves, .core]
        case .pushLegs: [.chest, .quads, .shoulders, .triceps, .chest, .calves, .quads]
        case .pullLegs: [.back, .hamstrings, .back, .biceps, .glutes, .rearShoulders, .hamstrings]
        case .push: [.chest, .shoulders, .chest, .triceps, .shoulders, .triceps, .chest]
        case .pull: [.back, .back, .rearShoulders, .biceps, .biceps, .lowerBack, .biceps, .core]
        case .legs: [.quads, .hamstrings, .quads, .glutes, .hamstrings, .calves, .glutes, .core]
        case .chestBack: [.chest, .back, .chest, .back, .chest, .rearShoulders, .core]
        case .shouldersArms: [.shoulders, .biceps, .triceps, .shoulders, .biceps, .triceps, .rearShoulders]
        case .chest: [.chest, .chest, .chest, .triceps, .triceps, .core, .core]
        case .back: [.back, .back, .rearShoulders, .lowerBack, .biceps, .biceps, .core]
        case .shoulders: [.shoulders, .shoulders, .rearShoulders, .core]
        case .arms: [.biceps, .triceps, .biceps, .triceps, .biceps, .core, .core]
        }
    }

    /// A split day's Workout list from the gym set: its muscle groups in order, each taking the group's next safe
    /// move not already in the session (the next of the same day in the week starts one further along, for variety).
    /// A group with nothing safe left is skipped. A day is never padded with another day's muscles: a day short of
    /// moves (Shoulders day, or Push day with a shoulder problem) adds core at most, then does one more set of each
    /// move to fill its time.
    static func splitMain(id: String, day: SplitDay, occurrence: Int, answers: WorkoutAnswers, limits: Set<BodyLimit>, context: PlanContext) -> [PlanExercise] {
        let count = moveCount(answers.minutes)
        var used: Set<String> = []
        var picks: [Move] = []
        var taken: [Muscle: Int] = [:]
        for muscle in slots(for: day) + [.core] where picks.count < count {
            let allowed = moves.filter { $0.muscle == muscle && safe($0, limits: limits, context: context) }
            guard !allowed.isEmpty else { continue }
            let start = (occurrence + taken[muscle, default: 0]) % allowed.count
            let rotated = Array(allowed[start...] + allowed[..<start])
            guard let move = rotated.first(where: { !used.contains($0.name) }) else { continue }
            used.insert(move.name)
            picks.append(move)
            taken[muscle, default: 0] += 1
        }
        let extraSet = picks.count < count - 1
        return picks.enumerated().map { index, move in
            var exercise = prescribe(move, id: "\(id)-m\(index)", answers: answers, context: context)
            if extraSet, let sets = exercise.sets { exercise.sets = min(sets + 1, 4) }
            return exercise
        }
    }

    private static func splitSession(id: String, weekday: Int, day: SplitDay, occurrence: Int, answers: WorkoutAnswers, limits: Set<BodyLimit>, context: PlanContext) -> PlanSession {
        let main = splitMain(id: id, day: day, occurrence: occurrence, answers: answers, limits: limits, context: context) + finisher(id, minutes: answers.minutes)
        return PlanSession(id: id, weekday: weekday, kind: .strength, title: day.title, focus: day.focus, minutes: answers.minutes, warmup: warmup(id, cardio: false), main: main, cooldown: cooldown(id, back: limits.contains(.back), pelvic: context.pelvic))
    }

    private static func strength(id: String, weekday: Int, variant: Int, answers: WorkoutAnswers, limits: Set<BodyLimit>, context: PlanContext) -> PlanSession {
        let main = strengthMain(id: id, variant: variant, answers: answers, limits: limits, context: context) + finisher(id, minutes: answers.minutes)
        let focus = variant % 2 == 0 ? "Full body A" : "Full body B"
        return PlanSession(id: id, weekday: weekday, kind: .strength, title: "\(focus) strength", focus: main.map(\.name).prefix(3).joined(separator: ", "), minutes: answers.minutes, warmup: warmup(id, cardio: false), main: main, cooldown: cooldown(id, back: limits.contains(.back), pelvic: context.pelvic))
    }

    private static func cardio(id: String, weekday: Int, variant: Int, long: Bool, answers: WorkoutAnswers, limits: Set<BodyLimit>, context: PlanContext) -> PlanSession {
        let liked = [Activity.running, .cycling, .swimming, .walking].filter { answers.likes.contains($0) }
        var activity = liked.isEmpty ? Activity.walking : liked[variant % liked.count]
        var swapNote: String?
        if activity == .running, context.pregnant {
            activity = .walking
            swapNote = "Brisk walking instead of running while you're pregnant"
        } else if activity == .running, limits.contains(.knees) || limits.contains(.ankles) || context.lowImpact {
            activity = .cycling
            swapNote = limits.contains(.knees) || limits.contains(.ankles) ? "Cycling instead of running, to spare your joints" : "Cycling instead of running, low-impact to start"
        } else if activity == .running, answers.level == .new {
            activity = .walking
            swapNote = "Brisk walking for now; running joins once this feels easy"
        }
        let name: String = switch activity {
        case .running: "Run"
        case .cycling: "Cycle"
        case .swimming: "Swim"
        default: "Brisk walk"
        }
        let mainMinutes = max(10, answers.minutes - 7) + (long ? 15 : 0)
        // Intervals only for those used to training, liking HIIT or chasing fitness, and never on blood-pressure medicine.
        let intervals = !long && variant % 2 == 1 && answers.level != .new && !context.bloodPressure && !context.dizziness && !context.pregnant
            && (answers.likes.contains(.hiit) || answers.goal == .cardio || answers.goal == .endurance || answers.goal == .fatLoss)
        let main: [PlanExercise] = intervals
            ? [
                PlanExercise(id: "\(id)-m0", name: "\(name) intervals", minutes: mainMinutes, effort: "1 min hard, 2 min easy", note: swapNote),
            ]
            : [
                PlanExercise(id: "\(id)-m0", name: long ? "Long steady \(name.lowercased())" : "Steady \(name.lowercased())", minutes: mainMinutes, effort: long ? "easy, you can still talk" : "brisk, a little out of breath", note: swapNote),
            ]
        let title = long ? "Long \(name.lowercased())" : (intervals ? "\(name) intervals" : "Steady \(name.lowercased())")
        return PlanSession(id: id, weekday: weekday, kind: .cardio, title: title, focus: main[0].effort ?? "", minutes: mainMinutes + 7, warmup: warmup(id, cardio: true), main: main, cooldown: cooldown(id, back: limits.contains(.back), pelvic: context.pelvic))
    }

    private static func mobility(id: String, weekday: Int, answers: WorkoutAnswers, context: PlanContext) -> PlanSession {
        let main: [PlanExercise] = [
            PlanExercise(id: "\(id)-m0", name: "Cat–cow", sets: 2, reps: "8 slow"),
            PlanExercise(id: "\(id)-m1", name: "Thoracic rotation", sets: 2, reps: "6 each side"),
            PlanExercise(id: "\(id)-m2", name: "Hip flexor stretch", sets: 2, seconds: 30, note: "Each side"),
            context.pregnant
                ? PlanExercise(id: "\(id)-m3", name: "Side-lying clam", sets: 2, reps: "10 each side")
                : PlanExercise(id: "\(id)-m3", name: "Glute bridge, slow", sets: 2, reps: "10"),
            PlanExercise(id: "\(id)-m4", name: "Bird dog", sets: 2, reps: "6 each side"),
            PlanExercise(id: "\(id)-m5", name: "Child's pose", seconds: 60),
        ] + (context.pelvic ? [pelvicFloor("\(id)-m6", sets: 3)] : [])
        return PlanSession(id: id, weekday: weekday, kind: .mobility, title: answers.likes.contains(.yoga) ? "Yoga and mobility" : "Mobility", focus: context.backCare ? "Gentle work for your back and hips" : "Hips, spine and shoulders", minutes: min(answers.minutes, 25), warmup: [PlanExercise(id: "\(id)-w1", name: "Easy walk", minutes: 3, effort: "easy")], main: main, cooldown: [PlanExercise(id: "\(id)-c1", name: context.pregnant ? "Slow breathing, seated" : "Slow breathing, lying down", minutes: 2, effort: "in through the nose")])
    }
}

// MARK: - Women-friendly

extension CyclePhase {
    /// How to pitch today's session for where she is in her cycle (Women-friendly).
    func workoutTip(for kind: PlanSession.Kind) -> String {
        switch (self, kind) {
        case (.menstrual, .strength): "Your period: lift lighter or drop a set if you feel low. Moving often eases cramps, so something is better than nothing."
        case (.menstrual, .cardio): "Your period: keep it easy and conversational today. A walk counts. Drink a little more water."
        case (.menstrual, .mobility): "Your period: slow stretches and child's pose can ease cramps and lower back ache."
        case (.follicular, .strength): "Energy usually climbs after your period: a good week to add a little weight or a rep."
        case (.follicular, .cardio): "Energy usually climbs after your period: a good day to push the pace a little."
        case (.follicular, .mobility): "A good week to work on range: go a little deeper where it feels good."
        case (.ovulation, _): "Around ovulation you may feel strong. Warm up well and keep good form on jumps and quick turns."
        case (.luteal, .strength): "The days before your period can feel heavier: keep the weights steady rather than chasing new bests."
        case (.luteal, .cardio): "The days before your period can feel harder: steady effort over intervals, and a snack beforehand helps."
        case (.luteal, .mobility): "Gentle mobility helps with bloating and tension before your period."
        }
    }
}
