import SwiftData
import SwiftUI

// Mindfulness: mood logs, the standard check-ins (PHQ-9, GAD-7, the Edinburgh
// Postnatal Depression Scale, a men's reflection), journal entries, what they
// add up to, and where to get help. Tailored by Women-friendly and Men-friendly.
// See DESIGN.md › Mind.

/// Mindfulness's colours: a calm teal, with a lighter partner for gradients.
enum MindStyle {
    static let accent = Color(hex: 0x2E9C8F)
    static let light = Color(hex: 0x8ED3C7)
    static let deep = Color(hex: 0x1F6E66)

    /// The five moods, worst to best.
    static let faces = ["😞", "🙁", "😐", "🙂", "😄"]
    static let words = ["Very low", "Low", "Okay", "Good", "Great"]
    static let colors: [Color] = [Color(hex: 0x8A7BD1), Color(hex: 0x6E9FD9), Color(hex: 0xB7B7B7), Color(hex: 0x6CC3A8), Color(hex: 0xF2B94B)]

    static func color(_ mood: Double) -> Color { colors[min(max(Int(mood.rounded()) - 1, 0), 4)] }

    static let tags = ["Stressed", "Anxious", "Low", "Irritable", "Lonely", "Tired", "Calm", "Grateful", "Hopeful", "Overwhelmed"]
}

// MARK: - Log

enum MindLogKind: String, Codable, CaseIterable, Identifiable, Sendable {
    /// values: [1...5]; tags; note.
    case mood
    /// values: the answers' scores.
    case phq9, gad7, epds, menSigns
    /// note: "situation\nthought\nkinder thought".
    case journal
    /// note: three good things, one per line.
    case gratitude
    /// note: the mood booster done.
    case booster

    var id: Self { self }
}

@Model
final class MindLog {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var day: Date
    var kindRaw: String
    var values: [Double]
    var tags: [String] = []
    var note: String = ""

    init(day: Date = .now, kind: MindLogKind, values: [Double] = [], tags: [String] = [], note: String = "") {
        self.day = day
        kindRaw = kind.rawValue
        self.values = values
        self.tags = tags
        self.note = note
    }

    var kind: MindLogKind { MindLogKind(rawValue: kindRaw) ?? .mood }
    var snapshot: MindEntry { MindEntry(day: day, kind: kind, values: values, tags: tags, note: note) }
}

struct MindEntry: Hashable, Sendable {
    let day: Date
    let kind: MindLogKind
    let values: [Double]
    let tags: [String]
    var note: String = ""
    var score: Int { Int(values.reduce(0, +)) }
    /// The note's lines (three good things, a thought check).
    var lines: [String] { note.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
}

// MARK: - Check-ins

/// A questionnaire: its questions, each with answers worth a score, the bands,
/// and which question (if any) asks about self-harm.
struct MindCheck: Identifiable, Hashable {
    struct Question: Hashable {
        let text: String
        /// Answer text and its score, in the order shown.
        let answers: [(String, Int)]

        static func == (a: Question, b: Question) -> Bool { a.text == b.text }
        func hash(into hasher: inout Hasher) { hasher.combine(text) }
    }

    let kind: MindLogKind
    let title: String
    let short: String
    let intro: String
    let source: String
    let questions: [Question]
    /// Index of the self-harm question.
    let safetyIndex: Int?
    let maxScore: Int
    var id: MindLogKind { kind }

    static func == (a: MindCheck, b: MindCheck) -> Bool { a.kind == b.kind }
    func hash(into hasher: inout Hasher) { hasher.combine(kind) }

    private static let often = [("Not at all", 0), ("Several days", 1), ("More than half the days", 2), ("Nearly every day", 3)]

    static let phq9 = MindCheck(
        kind: .phq9, title: "Mood check (PHQ-9)", short: "Mood",
        intro: "Over the last 2 weeks, how often have you been bothered by…",
        source: "The Patient Health Questionnaire (PHQ-9), used by doctors worldwide. A score, not a diagnosis.",
        questions: [
            "Little interest or pleasure in doing things",
            "Feeling down, depressed or hopeless",
            "Trouble falling or staying asleep, or sleeping too much",
            "Feeling tired or having little energy",
            "Poor appetite or overeating",
            "Feeling bad about yourself, or that you're a failure or have let yourself or your family down",
            "Trouble concentrating on things, like reading or watching TV",
            "Moving or speaking so slowly that others could notice, or being so fidgety or restless that you move around a lot more than usual",
            "Thoughts that you would be better off dead, or of hurting yourself in some way",
        ].map { Question(text: $0, answers: often) },
        safetyIndex: 8, maxScore: 27
    )

    static let gad7 = MindCheck(
        kind: .gad7, title: "Anxiety check (GAD-7)", short: "Anxiety",
        intro: "Over the last 2 weeks, how often have you been bothered by…",
        source: "The Generalized Anxiety Disorder scale (GAD-7), used by doctors worldwide. A score, not a diagnosis.",
        questions: [
            "Feeling nervous, anxious or on edge",
            "Not being able to stop or control worrying",
            "Worrying too much about different things",
            "Trouble relaxing",
            "Being so restless that it's hard to sit still",
            "Becoming easily annoyed or irritable",
            "Feeling afraid, as if something awful might happen",
        ].map { Question(text: $0, answers: often) },
        safetyIndex: nil, maxScore: 21
    )

    /// Edinburgh Postnatal Depression Scale (Cox, Holden & Sagovsky, 1987),
    /// validated in pregnancy and after birth. Some items score in reverse.
    static let epds = MindCheck(
        kind: .epds, title: "Pregnancy & new-parent check (EPDS)", short: "New-parent",
        intro: "In the past 7 days…",
        source: "The Edinburgh Postnatal Depression Scale (Cox, Holden & Sagovsky, 1987), used in pregnancy and after birth. A score, not a diagnosis.",
        questions: [
            Question(text: "I have been able to laugh and see the funny side of things", answers: [("As much as I always could", 0), ("Not quite so much now", 1), ("Definitely not so much now", 2), ("Not at all", 3)]),
            Question(text: "I have looked forward with enjoyment to things", answers: [("As much as I ever did", 0), ("Rather less than I used to", 1), ("Definitely less than I used to", 2), ("Hardly at all", 3)]),
            Question(text: "I have blamed myself unnecessarily when things went wrong", answers: [("Yes, most of the time", 3), ("Yes, some of the time", 2), ("Not very often", 1), ("No, never", 0)]),
            Question(text: "I have been anxious or worried for no good reason", answers: [("No, not at all", 0), ("Hardly ever", 1), ("Yes, sometimes", 2), ("Yes, very often", 3)]),
            Question(text: "I have felt scared or panicky for no very good reason", answers: [("Yes, quite a lot", 3), ("Yes, sometimes", 2), ("No, not much", 1), ("No, not at all", 0)]),
            Question(text: "Things have been getting on top of me", answers: [("Yes, most of the time I haven't been able to cope at all", 3), ("Yes, sometimes I haven't been coping as well as usual", 2), ("No, most of the time I have coped quite well", 1), ("No, I have been coping as well as ever", 0)]),
            Question(text: "I have been so unhappy that I have had difficulty sleeping", answers: [("Yes, most of the time", 3), ("Yes, sometimes", 2), ("Not very often", 1), ("No, not at all", 0)]),
            Question(text: "I have felt sad or miserable", answers: [("Yes, most of the time", 3), ("Yes, quite often", 2), ("Not very often", 1), ("No, not at all", 0)]),
            Question(text: "I have been so unhappy that I have been crying", answers: [("Yes, most of the time", 3), ("Yes, quite often", 2), ("Only occasionally", 1), ("No, never", 0)]),
            Question(text: "The thought of harming myself has occurred to me", answers: [("Yes, quite often", 3), ("Sometimes", 2), ("Hardly ever", 1), ("Never", 0)]),
        ],
        safetyIndex: 9, maxScore: 30
    )

    /// How low mood can show up in men. A reflection, not a validated scale.
    static let menSigns = MindCheck(
        kind: .menSigns, title: "How it can show up in men", short: "Signs",
        intro: "Over the last 2 weeks, have you noticed…",
        source: "Signs that low mood in men often shows up as, beyond sadness. A reflection to talk about: the number counts your answers, it isn't a clinical scale.",
        questions: [
            "Being more irritable or short-tempered",
            "Anger that comes out of nowhere",
            "Drinking more than usual",
            "Taking more risks: driving, spending, gambling",
            "Working all hours, or staying busy to avoid things",
            "Pulling away from friends and family",
            "Aches, headaches or stomach trouble with no clear cause",
        ].map { Question(text: $0, answers: [("No", 0), ("Sometimes", 1), ("Often", 2)]) },
        safetyIndex: nil, maxScore: 14
    )

    static func check(_ kind: MindLogKind) -> MindCheck? {
        switch kind {
        case .phq9: phq9
        case .gad7: gad7
        case .epds: epds
        case .menSigns: menSigns
        case .mood, .journal, .gratitude, .booster: nil
        }
    }

    /// The band for a score, with its colour and what to do.
    func band(_ score: Int) -> (title: String, color: Color, advice: String) {
        switch kind {
        case .phq9:
            switch score {
            case ..<5: ("Minimal", Theme.good, "Little sign of low mood. Keep doing what helps.")
            case ..<10: ("Mild", Theme.Metric.yellow, "Some low mood. Sleep, movement and time with people help; check again in 2 weeks.")
            case ..<15: ("Moderate", Theme.Metric.orange, "Worth talking to your doctor. Low mood like this is common and treatable.")
            case ..<20: ("Moderately severe", Theme.Metric.red, "Please talk to your doctor soon. Treatment and talking therapies work.")
            default: ("Severe", Theme.Metric.red, "Please see your doctor as soon as you can, and lean on someone you trust today.")
            }
        case .gad7:
            switch score {
            case ..<5: ("Minimal", Theme.good, "Little sign of anxiety.")
            case ..<10: ("Mild", Theme.Metric.yellow, "Some anxiety. Breathing, movement and less caffeine help; check again in 2 weeks.")
            case ..<15: ("Moderate", Theme.Metric.orange, "Worth talking to your doctor. Anxiety like this is very treatable.")
            default: ("Severe", Theme.Metric.red, "Please talk to your doctor soon.")
            }
        case .epds:
            switch score {
            case ..<10: ("Unlikely", Theme.good, "No sign of depression right now. Check again in a few weeks; it's normal for this to change.")
            case ..<13: ("Possible", Theme.Metric.orange, "Some signs. Talk to your doctor or midwife; support is there for exactly this.")
            default: ("Likely", Theme.Metric.red, "Please talk to your doctor or midwife soon. It's common, it isn't your fault, and it gets better with help.")
            }
        case .menSigns:
            switch score {
            case ..<3: ("Few signs", Theme.good, "Not much showing up. Keep checking in with yourself.")
            case ..<7: ("Some signs", Theme.Metric.orange, "These can be low mood in disguise. Talk to a mate, or your doctor.")
            default: ("Many signs", Theme.Metric.red, "A lot is going on. Your doctor can help; it's a strong move, not a weak one.")
            }
        case .mood, .journal, .gratitude, .booster:
            ("", Theme.subtle, "")
        }
    }
}

// MARK: - Summary

struct MindSummary: Sendable {
    let entries: [MindEntry]

    var moods: [MindEntry] { entries.filter { $0.kind == .mood && !$0.values.isEmpty } }

    /// The latest mood per day, for the last `days` days (nil where none).
    func days(_ count: Int, now: Date = .now) -> [(day: Date, mood: Double?)] {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: now)
        return (0..<count).reversed().compactMap { offset -> (day: Date, mood: Double?)? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let mood = moods.last(where: { calendar.isDate($0.day, inSameDayAs: day) })?.values.first
            return (day, mood)
        }
    }

    var today: MindEntry? { moods.last(where: { Day.calendar.isDateInToday($0.day) }) }

    /// Days in a row with a mood logged, up to today (or yesterday if today isn't logged yet).
    var streak: Int {
        let calendar = Day.calendar
        let logged = Set(moods.map { calendar.startOfDay(for: $0.day) })
        var day = calendar.startOfDay(for: .now)
        if !logged.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        var count = 0
        while logged.contains(day) {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return count
    }

    /// Average mood over 30 days.
    var average: Double? {
        let values = days(30).compactMap { $0.mood }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    /// Low (1–2) mood days in a row, ending today.
    var lowRun: Int {
        var count = 0
        for item in days(14).reversed() {
            guard let mood = item.mood, mood <= 2 else { break }
            count += 1
        }
        return count
    }

    func latest(_ kind: MindLogKind) -> MindEntry? { entries.last(where: { $0.kind == kind }) }
    func history(_ kind: MindLogKind) -> [MindEntry] { entries.filter { $0.kind == kind } }

    /// The most-chosen tags over 30 days.
    var topTags: [(String, Int)] {
        let since = Day.calendar.date(byAdding: .day, value: -30, to: .now) ?? .now
        var counts: [String: Int] = [:]
        for entry in moods where entry.day >= since { for tag in entry.tags { counts[tag, default: 0] += 1 } }
        return counts.sorted { $0.value > $1.value }.prefix(4).map { ($0.key, $0.value) }
    }

    /// A check-in in the last 14 days said yes to the self-harm question.
    var safetyFlag: Bool {
        let since = Day.calendar.date(byAdding: .day, value: -14, to: .now) ?? .now
        return entries.contains { entry in
            guard entry.day >= since, let check = MindCheck.check(entry.kind), let index = check.safetyIndex, entry.values.count > index else { return false }
            return entry.values[index] > 0
        }
    }

    var careText: String {
        var parts: [String] = []
        if let average { parts.append("mood averages \(String(format: "%.1f", average)) of 5 over 30 days") }
        if lowRun >= 2 { parts.append("\(lowRun) low-mood days in a row") }
        let tags = topTags.map { $0.0 }
        if !tags.isEmpty { parts.append("often tagged " + tags.joined(separator: ", ").lowercased()) }
        for kind in [MindLogKind.phq9, .gad7, .epds, .menSigns] {
            if let entry = latest(kind), let check = MindCheck.check(kind) {
                parts.append("\(check.short) check \(entry.score) of \(check.maxScore) (\(check.band(entry.score).title.lowercased())) on \(entry.day.formatted(.dateTime.day().month(.abbreviated)))")
            }
        }
        return parts.joined(separator: ", ")
    }
}

/// The latest mind logs, for code without a model context. Refreshed by
/// `ContentView` and on every save.
@MainActor
enum MindCache {
    static private(set) var entries: [MindEntry] = []
    static let versionKey = "mind.version"
    static let summaryKey = "mind.summary"

    static func update(_ logs: [MindLog]) {
        let next = logs.map(\.snapshot).sorted { $0.day < $1.day }
        guard next != entries else { return }
        entries = next
        UserDefaults.standard.set(summary.careText, forKey: summaryKey)
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: versionKey) + 1, forKey: versionKey)
    }

    static var summary: MindSummary { MindSummary(entries: entries) }

    static func refresh(in context: ModelContext) {
        update((try? context.fetch(FetchDescriptor<MindLog>())) ?? [])
    }
}

// MARK: - Gratitude, boosters and affirmations

extension MindSummary {
    /// Today's three good things, if written.
    var gratitudeToday: MindEntry? { entries.last(where: { $0.kind == .gratitude && Day.calendar.isDateInToday($0.day) }) }

    /// Days in a row with three good things, up to today (or yesterday).
    var gratitudeStreak: Int {
        let calendar = Day.calendar
        let written = Set(entries.filter { $0.kind == .gratitude }.map { calendar.startOfDay(for: $0.day) })
        var day = calendar.startOfDay(for: .now)
        if !written.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        var count = 0
        while written.contains(day) {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return count
    }

    /// A low day: today's mood is 1–2, or 2+ low days running.
    var lowToday: Bool { (today?.values.first ?? 3) <= 2 || lowRun >= 2 }
}

/// Mood boosters: small things that help you, kept as your own list.
enum MoodBoosters {
    static let key = "mind.boosters"
    static let ideas = [
        "A 10-minute walk outside", "Call or message someone I like", "Put on a favourite song", "A warm shower",
        "A cup of tea, slowly", "Stretch for 5 minutes", "Sit in the sunlight", "Tidy one small thing",
        "Write down what's on my mind", "Step away from screens for 20 minutes", "Cook something simple", "Pet an animal",
    ]

    static func decode(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8), let list = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return list
    }

    static func encode(_ list: [String]) -> String {
        guard let data = try? JSONEncoder().encode(list) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// A calm, kind thought each day, picked to fit how the last week has felt
/// (from mood tags and low days). The same one all day; "Another" moves on.
/// Written for Veya Health.
enum Affirmations {
    private static let calm = [
        "This feeling is a wave. It rises, and it passes.",
        "You don't have to solve everything today. Just the next small thing.",
        "Breathe out slowly. Your body knows how to settle.",
        "Worry is a guess about tomorrow. Today, you're here.",
        "You've got through hard moments before. You will again.",
    ]
    private static let kind = [
        "Be as gentle with yourself as you'd be with a friend.",
        "A low day isn't a failure. It's a day.",
        "Rest is not something you have to earn.",
        "You're allowed to go slowly.",
        "Small steps still move you forward.",
    ]
    private static let connected = [
        "Someone would be glad to hear from you today.",
        "Reaching out is a strength, not a burden.",
        "You matter to more people than you think.",
        "One honest message can change a whole day.",
    ]
    private static let general = [
        "Notice one good thing today, however small.",
        "You're doing better than you think.",
        "Today is a fresh page. Write one kind line on it.",
        "What you do every day matters more than what you do once in a while.",
        "Your feelings are real, and they're not the whole of you.",
        "Drink some water, get some light, take a breath.",
    ]

    /// The list that fits the last 7 days, and today's pick from it.
    static func today(_ summary: MindSummary, offset: Int = 0) -> String {
        let since = Day.calendar.date(byAdding: .day, value: -7, to: .now) ?? .now
        let tags = summary.moods.filter { $0.day >= since }.flatMap(\.tags)
        let list: [String]
        if tags.contains(where: { ["Anxious", "Stressed", "Overwhelmed"].contains($0) }) {
            list = calm
        } else if tags.contains("Lonely") {
            list = connected
        } else if summary.lowRun >= 1 || tags.contains(where: { ["Low", "Tired"].contains($0) }) {
            list = kind
        } else {
            list = general
        }
        let day = Day.calendar.ordinality(of: .day, in: .era, for: .now) ?? 0
        return list[(day + offset) % list.count]
    }
}

// MARK: - Help

/// Crisis lines for the device's region. India first (Tele-MANAS, the free 24/7
/// national mental health line), then a few others, then the local emergency number.
enum MindHelp {
    struct Line: Hashable { let name: String; let detail: String; let number: String }

    static var lines: [Line] { lines(for: region) }

    /// Where the person most likely is. A phone on India time is in India whatever its Region setting says (an
    /// iPhone set to United States and used in India would otherwise show 988 and 911, which don't work there);
    /// otherwise the Region setting.
    static var region: String? {
        let zone = TimeZone.current.identifier
        if zone == "Asia/Kolkata" || zone == "Asia/Calcutta" { return "IN" }
        return Locale.current.region?.identifier
    }

    /// Find A Helpline: free, checked crisis lines for every country, for anyone whose
    /// region has no line of its own here.
    static let directory = URL(string: "https://findahelpline.com")!

    /// The device's region has its own crisis line here; elsewhere the screens add the directory.
    static var hasLocalLine: Bool { hasLocalLine(for: region) }

    static func hasLocalLine(for region: String?) -> Bool { lines(for: region).contains { $0.name != "Emergency" } }

    /// The lines for a region. No region set means we can't tell where the person is, so
    /// they get the emergency number and the directory rather than India's lines.
    static func lines(for region: String?) -> [Line] {
        switch region ?? "" {
        case "IN": [
            Line(name: "Tele-MANAS", detail: "Free, 24/7, in 20 languages", number: "14416"),
            Line(name: "Emergency", detail: "Police, ambulance, fire", number: "112"),
        ]
        case "US", "CA": [
            Line(name: "988 Lifeline", detail: "Call or text, 24/7", number: "988"),
            Line(name: "Emergency", detail: "", number: "911"),
        ]
        case "GB", "IE": [
            Line(name: "Samaritans", detail: "Free, 24/7", number: "116123"),
            Line(name: "Emergency", detail: "", number: "999"),
        ]
        case "AU": [
            Line(name: "Lifeline", detail: "24/7", number: "131114"),
            Line(name: "Emergency", detail: "", number: "000"),
        ]
        default: [
            Line(name: "Emergency", detail: "Or your local emergency number: 112 works from most mobiles", number: "112"),
        ]
        }
    }

    static func url(_ number: String) -> URL? { URL(string: "tel://\(number.filter(\.isNumber))") }
}

// MARK: - Opening Mindfulness

/// Opens Mindfulness from anywhere (the Care+ chat, Today, Men's Health). Set in `ContentView`.
struct OpenMind {
    let perform: @MainActor () -> Void
    @MainActor func callAsFunction() { perform() }
}

private struct OpenMindKey: EnvironmentKey {
    static var defaultValue: OpenMind { OpenMind {} }
}

extension EnvironmentValues {
    var openMind: OpenMind {
        get { self[OpenMindKey.self] }
        set { self[OpenMindKey.self] = newValue }
    }
}
