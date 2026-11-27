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
    var createdAt: Date
    var startDate: Date
    var answersJSON: String
    var contentJSON: String
    @Relationship(deleteRule: .cascade, inverse: \WorkoutLog.plan) var logs: [WorkoutLog] = []

    init(answers: WorkoutAnswers, content: PlanContent, startDate: Date = .now) {
        self.createdAt = .now
        self.startDate = Calendar.current.startOfDay(for: startDate)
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
        let days = Calendar.current.dateComponents([.day], from: startDate, to: Calendar.current.startOfDay(for: .now)).day ?? 0
        return min(4, max(1, days / 7 + 1))
    }

    func session(on date: Date) -> PlanSession? {
        let weekday = Calendar.current.component(.weekday, from: date)
        return content.sessions.first { $0.weekday == weekday }
    }

    func log(for session: PlanSession, on date: Date) -> WorkoutLog? {
        logs.first { $0.sessionID == session.id && Calendar.current.isDate($0.day, inSameDayAs: date) }
    }

    /// Workouts marked done in the current week (Monday to Sunday).
    var doneThisWeek: Int {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let mondayOffset = (calendar.component(.weekday, from: today) + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -mondayOffset, to: today) ?? today
        return logs.filter { $0.done && $0.day >= monday }.count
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
    var day: Date
    var sessionID: String
    var ticked: [String]
    var done: Bool
    var plan: WorkoutPlan?

    init(day: Date, sessionID: String) {
        self.day = Calendar.current.startOfDay(for: day)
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
        let calendar = Calendar.current
        var context = PlanContext()
        func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.abbreviated)) }
        let recent = notes.filter { $0.createdAt >= (calendar.date(byAdding: .day, value: -60, to: now) ?? now) }
        let prescriptions = documents.filter { $0.kind == .prescription && !$0.isProcessing && ($0.endDate ?? .distantFuture) > now }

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
                text: "Your \(from): no heavy deadlifts or loaded bending. Bridges, bird dogs and dead bugs instead, plus a mobility day."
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
        let sugar = documents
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
                note("bandage.fill", "Your \(ListFormatter.localizedString(byJoining: named)): moves that load \(named.count == 1 ? "it" : "them") are swapped for gentler ones.")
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
/// of strength, cardio and mobility for the goal, exercises chosen for the
/// equipment and away from any limits, sets and reps for the goal and level,
/// cardio for what they enjoy, and progression week to week.
enum WorkoutPlanner {
    private enum Pattern { case squat, hinge, push, pull, single, core, shoulder }

    private struct Move {
        let name: String
        let pattern: Pattern
        let equipment: Set<Equipment>
        var avoid: Set<BodyLimit> = []
        /// Lying on the back: left out in pregnancy.
        var supine = false
        var timed = false
        var perSide = false
        var easier: String?
    }

    private static let any: Set<Equipment> = [.none, .basic, .gym]

    /// General moves first, equipment-specific ones later: the planner prefers the later ones.
    private static let moves: [Move] = [
        Move(name: "Bodyweight squat", pattern: .squat, equipment: any, avoid: [.knees], easier: "Squat to a chair"),
        Move(name: "Box squat to a bench", pattern: .squat, equipment: any, easier: "Use a higher seat"),
        Move(name: "Goblet squat", pattern: .squat, equipment: [.basic, .gym], avoid: [.knees], easier: "Lighter weight, sit back to a bench"),
        Move(name: "Leg press", pattern: .squat, equipment: [.gym], easier: "Lighter weight, smaller range"),
        Move(name: "Glute bridge", pattern: .hinge, equipment: any, supine: true, easier: "Smaller lift, pause at the top"),
        Move(name: "Romanian deadlift", pattern: .hinge, equipment: [.basic, .gym], avoid: [.back], easier: "Light dumbbells, stop at the knees"),
        Move(name: "Hip thrust", pattern: .hinge, equipment: [.basic, .gym], easier: "Bodyweight only"),
        Move(name: "Incline push-up", pattern: .push, equipment: any, easier: "Hands higher on a wall"),
        Move(name: "Push-up", pattern: .push, equipment: any, avoid: [.shoulders, .wrists], easier: "Knees down, or hands on a bench"),
        Move(name: "Dumbbell floor press", pattern: .push, equipment: [.basic, .gym], supine: true),
        Move(name: "Chest press machine", pattern: .push, equipment: [.gym]),
        Move(name: "Prone Y-T raise", pattern: .pull, equipment: any, easier: "Smaller range"),
        Move(name: "Band pull-apart", pattern: .pull, equipment: [.basic]),
        Move(name: "One-arm dumbbell row", pattern: .pull, equipment: [.basic, .gym], perSide: true),
        Move(name: "Seated cable row", pattern: .pull, equipment: [.gym]),
        Move(name: "Lat pulldown", pattern: .pull, equipment: [.gym]),
        Move(name: "Reverse lunge", pattern: .single, equipment: any, avoid: [.knees, .ankles], perSide: true, easier: "Hold a wall"),
        Move(name: "Step-up onto a low step", pattern: .single, equipment: any, avoid: [.ankles], perSide: true, easier: "Lower step"),
        Move(name: "Standing side bend", pattern: .core, equipment: any, perSide: true),
        Move(name: "Plank", pattern: .core, equipment: any, avoid: [.shoulders, .wrists], timed: true, easier: "Knees down"),
        Move(name: "Bird dog", pattern: .core, equipment: any, avoid: [.wrists], perSide: true),
        Move(name: "Dead bug", pattern: .core, equipment: any, supine: true, perSide: true, easier: "Feet on the floor"),
        Move(name: "Pallof press", pattern: .core, equipment: [.basic, .gym], perSide: true),
        Move(name: "Wall angel", pattern: .shoulder, equipment: any),
        Move(name: "Lateral raise", pattern: .shoulder, equipment: [.basic, .gym], easier: "Very light, slow"),
        Move(name: "Dumbbell shoulder press", pattern: .shoulder, equipment: [.basic, .gym], avoid: [.shoulders, .back]),
    ]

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

    static func build(_ answers: WorkoutAnswers, context: PlanContext) -> PlanContent {
        var limits = answers.limits.union(context.profileLimits)
        if context.backCare { limits.insert(.back) }
        // Monday first.
        let days = answers.days.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }
        var slots = Array(mix(for: answers.goal).prefix(max(days.count, 1)))
        // A back problem (or a love of yoga) gets a mobility day, taken from cardio
        // only when there are at least two cardio days to spare one.
        if context.backCare || answers.likes.contains(.yoga), !slots.contains(.mobility),
           slots.filter({ $0 == .cardio }).count >= 2, let index = slots.lastIndex(of: .cardio) {
            slots[index] = .mobility
        }

        var strengthCount = 0
        var cardioCount = 0
        let lastCardio = slots.lastIndex(of: .cardio)
        var sessions: [PlanSession] = []
        for (index, weekday) in days.enumerated() where index < slots.count {
            let id = "s\(index)-\(weekday)"
            switch slots[index] {
            case .strength:
                sessions.append(strength(id: id, weekday: weekday, variant: strengthCount, answers: answers, limits: limits, context: context))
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

        return PlanContent(
            title: "\(answers.goal.title) plan",
            summary: "\(sessions.count) days a week, \(answers.minutes) minutes, \(answers.equipment.title.lowercased()). Built for \(answers.level == .new ? "starting out" : answers.level == .some ? "some experience" : "regular training"), over 4 weeks.",
            targets: targets,
            sessions: sessions,
            notes: context.notes
        )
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

    private static func strength(id: String, weekday: Int, variant: Int, answers: WorkoutAnswers, limits: Set<BodyLimit>, context: PlanContext) -> PlanSession {
        let patterns: [Pattern] = Array([.squat, .push, .hinge, .pull, .core, .single, .shoulder].prefix(answers.minutes >= 60 ? 7 : answers.minutes >= 45 ? 6 : answers.minutes >= 30 ? 5 : 4))
        let sets = answers.level == .new ? 2 : 3
        let (reps, rest): (String, Int) = switch answers.goal {
        case .leanBulking, .weightGain: ("8–10", 90)
        case .bodyRecomposition: ("10–12", 75)
        default: ("12–15", 45)
        }
        let main = patterns.enumerated().compactMap { index, pattern -> PlanExercise? in
            let allowed = moves.filter { $0.pattern == pattern && $0.equipment.contains(answers.equipment) && $0.avoid.isDisjoint(with: limits) && !(context.pregnant && $0.supine) }
            guard !allowed.isEmpty else { return nil }
            // Session A takes the most specific move, B the next, for variety.
            let move = allowed[max(0, allowed.count - 1 - (variant % 2))]
            var note = move.easier.map { "Easier: \($0)" }
            if context.bloodPressure, pattern != .core { note = (note.map { $0 + ". " } ?? "") + "Breathe out as you push" }
            return PlanExercise(
                id: "\(id)-m\(index)",
                name: move.name,
                sets: sets,
                reps: move.timed ? nil : (move.perSide ? "\(reps) each side" : reps),
                seconds: move.timed ? 30 : nil,
                rest: rest,
                note: note
            )
        }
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
