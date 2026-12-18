import Foundation
import SwiftData
import SwiftUI

// Women's health: life stage, cycle tracking, pregnancy, postpartum,
// perimenopause and menopause, screenings and female lab ranges. On by default
// for Female, and anyone can turn it on in Edit profile. All of it stays on the
// iPhone. See DESIGN.md › Women's health.

// MARK: - Answers

enum LifeStage: String, Codable, CaseIterable, Identifiable, Sendable {
    case periods, trying, pregnant, postpartum, perimenopause, menopause, notApplicable
    var id: Self { self }

    var title: String {
        switch self {
        case .periods: "Having periods"
        case .trying: "Trying to conceive"
        case .pregnant: "Pregnant"
        case .postpartum: "Had a baby recently"
        case .perimenopause: "Perimenopause"
        case .menopause: "Menopause"
        case .notApplicable: "None of these"
        }
    }

    var symbol: String {
        switch self {
        case .periods: "drop.fill"
        case .trying: "heart.circle.fill"
        case .pregnant: "figure.and.child.holdinghands"
        case .postpartum: "figure.2.and.child.holdinghands"
        case .perimenopause: "thermometer.sun.fill"
        case .menopause: "leaf.fill"
        case .notApplicable: "circle.dashed"
        }
    }

    /// Periods are tracked (the cycle wheel, predictions).
    var tracksCycle: Bool { self == .periods || self == .trying || self == .perimenopause }
}

enum Contraception: String, Codable, CaseIterable, Identifiable, Sendable {
    case nothing, pill, iud, implant, injection, condoms, other
    var id: Self { self }
    var title: String {
        switch self {
        case .nothing: "None"
        case .pill: "The pill"
        case .iud: "IUD / coil"
        case .implant: "Implant"
        case .injection: "Injection"
        case .condoms: "Condoms"
        case .other: "Something else"
        }
    }

    /// Stops ovulation for most people, so bleeds aren't a natural cycle.
    var isHormonal: Bool { self == .pill || self == .implant || self == .injection }
}

/// How far the cycle maths can be trusted for this person. Averages assume a natural
/// cycle: hormonal contraception, PCOS and perimenopause all break that, so predictions
/// are softened (shown as approximate) and the fertile window and ovulation phase are
/// left out where they'd be a guess.
enum CycleOutlook: Equatable, Sendable {
    /// A natural cycle: predictions and the fertile window from the averages.
    case standard
    /// An IUD: copper ones leave the cycle alone, hormonal ones can change bleeding.
    case maybeHormonal
    /// The pill, an implant or an injection.
    case hormonal(Contraception)
    case pcos
    case perimenopause

    /// Hormonal contraception first (it decides what a bleed is), then PCOS, then perimenopause.
    static func of(contraception: Contraception?, pcos: Bool, stage: LifeStage?) -> CycleOutlook {
        if let contraception, contraception.isHormonal { return .hormonal(contraception) }
        if pcos { return .pcos }
        if stage == .perimenopause { return .perimenopause }
        if contraception == .iud { return .maybeHormonal }
        return .standard
    }

    static func of(_ person: UserProfile) -> CycleOutlook {
        of(contraception: person.details.contraception, pcos: person.has(.pcos), stage: person.stage)
    }

    /// A fertile window and an ovulation day are worth showing.
    var showsFertileWindow: Bool { self == .standard || self == .maybeHormonal }

    /// Follicular, ovulation and luteal phases mean something; otherwise only period days do.
    var showsPhases: Bool { showsFertileWindow }

    /// The next period is a rough guess rather than a prediction.
    var approximate: Bool { self != .standard }

    /// What to call a bleed: on hormonal contraception it isn't a period.
    var bleedWord: String {
        if case .hormonal = self { return "Bleed" }
        return "Period"
    }

    /// One plain line on why predictions are softened; nil for a natural cycle.
    var note: String? {
        switch self {
        case .standard:
            nil
        case .maybeHormonal:
            "A hormonal IUD can make bleeding lighter, irregular or stop altogether, so dates here are a rough guide."
        case let .hormonal(method):
            method == .pill
                ? "On the pill, bleeds come from the break in your pack, not from ovulating, so there's no fertile window to show. Expected dates are approximate."
                : "With the \(method.title.lowercased()), bleeding is often irregular or stops, and you don't usually ovulate, so there's no fertile window to show. Dates are approximate."
        case .pcos:
            "With PCOS, cycles and ovulation vary a lot, so expected dates are approximate and no fertile window is shown. Long or skipped cycles are common, not a failure."
        case .perimenopause:
            "Around perimenopause, cycles get shorter, longer or skip months, so expected dates are approximate and no fertile window is shown."
        }
    }

    /// Kind words for an irregular cycle, when the reason is already known.
    var irregularAdvice: String {
        switch self {
        case .pcos: "Irregular cycles are part of PCOS for many people. If something changes or worries you, your doctor can help."
        case .perimenopause: "Changing cycles are expected around perimenopause. Very heavy bleeding, bleeding between periods or after sex is worth a check."
        case .hormonal: "Irregular bleeding is common on hormonal contraception, especially in the first months. If it bothers you, your doctor can suggest options."
        default: "Cycles change with stress, travel, weight and illness. If it keeps happening, it's worth mentioning to your doctor: thyroid and PCOS can both cause it."
        }
    }

    /// For Care+ and the summary line.
    var careText: String? {
        switch self {
        case .standard: nil
        case .maybeHormonal: "has an IUD (predictions are a rough guide)"
        case let .hormonal(method): "on hormonal contraception (\(method.title.lowercased())): bleeds aren't a natural cycle, no fertile window"
        case .pcos: "has PCOS: predictions approximate, no fertile window"
        case .perimenopause: "perimenopause: predictions approximate, no fertile window"
        }
    }
}

/// The fertile window is worked out from averages, so it's never safe to rely on for
/// avoiding pregnancy. Shown wherever the window is.
enum FertileWindowText {
    static let caution = "An estimate from your logged cycles, not a method of contraception."
}

enum Flow: String, Codable, CaseIterable, Identifiable, Sendable {
    case dry, spotting, light, medium, heavy
    var id: Self { self }
    var title: String {
        switch self {
        case .dry: "No bleeding"
        case .spotting: "Spotting"
        case .light: "Light"
        case .medium: "Medium"
        case .heavy: "Heavy"
        }
    }
    /// Counts as a period day.
    var isPeriod: Bool { self == .light || self == .medium || self == .heavy }
    var drops: Int {
        switch self {
        case .dry: 0
        case .spotting: 1
        case .light: 1
        case .medium: 2
        case .heavy: 3
        }
    }
}

/// What a body log can note, by when it tends to matter.
enum BodySymptom: String, Codable, CaseIterable, Identifiable, Sendable {
    case cramps, bloating, tenderBreasts, headache, moodSwings, lowMood, tired, cravings, acne, backache
    case nausea, swelling, hotFlush, nightSweats, poorSleep
    var id: Self { self }

    var title: String {
        switch self {
        case .cramps: "Cramps"
        case .bloating: "Bloating"
        case .tenderBreasts: "Tender breasts"
        case .headache: "Headache"
        case .moodSwings: "Mood swings"
        case .lowMood: "Low mood"
        case .tired: "Tired"
        case .cravings: "Cravings"
        case .acne: "Spots"
        case .backache: "Backache"
        case .nausea: "Nausea"
        case .swelling: "Swelling"
        case .hotFlush: "Hot flush"
        case .nightSweats: "Night sweats"
        case .poorSleep: "Poor sleep"
        }
    }

    var symbol: String {
        switch self {
        case .cramps: "bolt.heart.fill"
        case .bloating: "circle.circle.fill"
        case .tenderBreasts: "heart.fill"
        case .headache: "brain.head.profile"
        case .moodSwings: "theatermasks.fill"
        case .lowMood: "cloud.rain.fill"
        case .tired: "battery.25percent"
        case .cravings: "fork.knife"
        case .acne: "face.smiling"
        case .backache: "figure.stand"
        case .nausea: "wind"
        case .swelling: "drop.triangle.fill"
        case .hotFlush: "thermometer.sun.fill"
        case .nightSweats: "moon.haze.fill"
        case .poorSleep: "bed.double.fill"
        }
    }

    /// The ones shown first for a life stage.
    static func common(for stage: LifeStage?) -> [BodySymptom] {
        switch stage ?? .periods {
        case .pregnant: [.nausea, .tired, .swelling, .backache, .headache, .lowMood, .poorSleep, .cravings]
        case .postpartum: [.tired, .lowMood, .poorSleep, .backache, .headache, .moodSwings]
        case .perimenopause, .menopause: [.hotFlush, .nightSweats, .poorSleep, .moodSwings, .lowMood, .headache, .tired]
        default: [.cramps, .bloating, .tenderBreasts, .headache, .moodSwings, .lowMood, .tired, .cravings, .acne, .backache]
        }
    }
}

// MARK: - Log

/// One day's body log: flow and symptoms.
@Model
final class CycleEntry {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var day: Date
    var flowRaw: String
    var symptomsRaw: [String]
    var note: String = ""

    /// On the day the instant `day` falls on (local midnight from a calendar, or now).
    init(day: Date, flow: Flow, symptoms: [BodySymptom], note: String = "") {
        self.day = Day.key(of: day)
        flowRaw = flow.rawValue
        symptomsRaw = symptoms.map(\.rawValue)
        self.note = note
    }

    var flow: Flow {
        get { Flow(rawValue: flowRaw) ?? .dry }
        set { flowRaw = newValue.rawValue }
    }

    var symptoms: [BodySymptom] {
        get { symptomsRaw.compactMap(BodySymptom.init(rawValue:)) }
        set { symptomsRaw = newValue.map(\.rawValue) }
    }

    /// With the day as local midnight in the person's calendar now, for the cycle maths and the screens.
    var snapshot: CycleDay { CycleDay(day: Day.local(day), flow: flow, symptoms: symptoms) }
}

/// A body log as a plain value, for the engines.
struct CycleDay: Hashable, Sendable {
    let day: Date
    let flow: Flow
    let symptoms: [BodySymptom]
}

// MARK: - Cycle

enum CyclePhase: String, Sendable {
    case menstrual, follicular, ovulation, luteal

    var title: String {
        switch self {
        case .menstrual: "Period"
        case .follicular: "Follicular"
        case .ovulation: "Ovulation"
        case .luteal: "Luteal"
        }
    }

    var color: Color {
        switch self {
        case .menstrual: Color(hex: 0xE76F8A)
        case .follicular: Color(hex: 0x6FB98F)
        case .ovulation: Color(hex: 0xEDAE49)
        case .luteal: Color(hex: 0x9B8AE6)
        }
    }

    /// A warm word for the day.
    var message: String {
        switch self {
        case .menstrual: "Go easy on yourself today. Warmth, rest and iron-rich food help."
        case .follicular: "Energy usually builds now: a good week for harder workouts."
        case .ovulation: "Energy and mood are often at their best around now."
        case .luteal: "Feeling slower or hungrier is normal this week. Be kind to yourself."
        }
    }
}

/// What the logs say about the cycle: periods, average lengths, today's day
/// and phase, the next period and fertile window, and anything irregular.
struct CycleSummary: Sendable {
    let starts: [Date]
    let periodLengths: [Int]
    let cycleLengths: [Int]
    let averageCycle: Int
    let averagePeriod: Int
    /// 1-based; nil before the first logged period.
    let cycleDay: Int?
    let phase: CyclePhase?
    let nextStart: Date?
    /// Days past the expected start, when a period is late.
    let lateBy: Int
    let fertile: ClosedRange<Date>?
    let ovulation: Date?
    let irregular: String?
    let heavyDaysRecent: Int
    /// How far the predictions can be trusted (see `softened(_:)`).
    var outlook: CycleOutlook = .standard

    var hasData: Bool { !starts.isEmpty }

    /// The same summary for someone whose cycle isn't a natural one: no fertile window or
    /// ovulation, and no follicular, ovulation or luteal phase where those would be a guess
    /// (only period days keep a phase). The expected dates stay, marked approximate by `outlook`.
    func softened(_ outlook: CycleOutlook) -> CycleSummary {
        let keepsPhases = outlook.showsPhases
        let phase: CyclePhase? = keepsPhases ? phase : (phase == .menstrual && lateBy == 0 ? .menstrual : nil)
        return CycleSummary(starts: starts, periodLengths: periodLengths, cycleLengths: cycleLengths, averageCycle: averageCycle,
                            averagePeriod: averagePeriod, cycleDay: cycleDay, phase: phase, nextStart: nextStart, lateBy: lateBy,
                            fertile: outlook.showsFertileWindow ? fertile : nil, ovulation: outlook.showsFertileWindow ? ovulation : nil,
                            irregular: irregular, heavyDaysRecent: heavyDaysRecent, outlook: outlook)
    }

    /// `days` hold local midnights (`CycleEntry.snapshot`), so the maths runs in the person's calendar. Days
    /// further ahead than tomorrow (logged while the phone's date was moved forward) are left out.
    static func build(_ days: [CycleDay], now: Date = Day.now) -> CycleSummary {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let days = days.filter { calendar.startOfDay(for: $0.day) <= tomorrow }
        let periodDays = days.filter { $0.flow.isPeriod }.map(\.day).sorted()
        // Group period days that are no more than a day apart.
        var groups: [[Date]] = []
        for day in periodDays {
            if let last = groups.last?.last, (calendar.dateComponents([.day], from: last, to: day).day ?? 0) <= 2 {
                groups[groups.count - 1].append(day)
            } else {
                groups.append([day])
            }
        }
        let starts = groups.compactMap(\.first)
        let periodLengths = groups.map { group in (calendar.dateComponents([.day], from: group.first!, to: group.last!).day ?? 0) + 1 }
        let cycleLengths = zip(starts, starts.dropFirst()).map { calendar.dateComponents([.day], from: $0, to: $1).day ?? 0 }.filter { (15...60).contains($0) }
        let recent = Array(cycleLengths.suffix(6))
        let averageCycle = recent.isEmpty ? 28 : Int((Double(recent.reduce(0, +)) / Double(recent.count)).rounded())
        // A period logged as one day (just its start) says nothing about length.
        let fullPeriods = periodLengths.filter { $0 >= 2 }.suffix(6)
        let averagePeriod = fullPeriods.isEmpty ? 5 : Int((Double(fullPeriods.reduce(0, +)) / Double(fullPeriods.count)).rounded())

        var cycleDay: Int?
        var phase: CyclePhase?
        var nextStart: Date?
        var lateBy = 0
        var fertile: ClosedRange<Date>?
        var ovulation: Date?
        if let last = starts.last {
            let day = (calendar.dateComponents([.day], from: last, to: today).day ?? 0) + 1
            cycleDay = day
            let expected = calendar.date(byAdding: .day, value: averageCycle, to: last) ?? last
            if today > expected {
                lateBy = calendar.dateComponents([.day], from: expected, to: today).day ?? 0
                nextStart = today
            } else {
                nextStart = expected
            }
            let ovulationDay = max(averageCycle - 14, averagePeriod + 2)
            ovulation = calendar.date(byAdding: .day, value: ovulationDay - 1, to: last)
            if let ovulation, let start = calendar.date(byAdding: .day, value: -5, to: ovulation), let end = calendar.date(byAdding: .day, value: 1, to: ovulation) {
                fertile = start...end
            }
            let periodNow = days.contains { calendar.isDate($0.day, inSameDayAs: today) && $0.flow.isPeriod }
            if periodNow || day <= averagePeriod { phase = .menstrual }
            else if day < ovulationDay - 1 { phase = .follicular }
            else if day <= ovulationDay + 1 { phase = .ovulation }
            else { phase = .luteal }
            if lateBy > 0 { phase = .luteal }
        }

        var irregular: String?
        if let short = cycleLengths.first(where: { $0 < 21 }) {
            irregular = "A \(short)-day cycle, shorter than the usual 21 to 35"
        } else if let long = cycleLengths.first(where: { $0 > 35 }) {
            irregular = "A \(long)-day cycle, longer than the usual 21 to 35"
        } else if recent.count >= 3, let low = recent.min(), let high = recent.max(), high - low > 7 {
            irregular = "Cycles vary from \(low) to \(high) days"
        } else if lateBy > 7 {
            irregular = "Your period is \(lateBy) days late"
        }
        let since = calendar.date(byAdding: .day, value: -90, to: today) ?? today
        let heavy = days.filter { $0.flow == .heavy && $0.day >= since }.count

        return CycleSummary(starts: starts, periodLengths: periodLengths, cycleLengths: cycleLengths, averageCycle: averageCycle, averagePeriod: averagePeriod, cycleDay: cycleDay, phase: phase, nextStart: nextStart, lateBy: lateBy, fertile: fertile, ovulation: ovulation, irregular: irregular, heavyDaysRecent: heavy)
    }

    /// Predicted period days in the next two cycles.
    func predictedPeriodDays(now: Date = .now) -> Set<Date> {
        guard let next = nextStart, lateBy == 0 else { return [] }
        let calendar = Day.calendar
        var out: Set<Date> = []
        for cycle in 0..<2 {
            guard let start = calendar.date(byAdding: .day, value: cycle * averageCycle, to: next) else { continue }
            for offset in 0..<averagePeriod {
                if let day = calendar.date(byAdding: .day, value: offset, to: start) { out.insert(calendar.startOfDay(for: day)) }
            }
        }
        return out
    }

    /// One line for Care+ and the summary cache.
    var careText: String {
        guard let cycleDay else { return "" }
        var parts = ["Cycle day \(cycleDay)", phase.map { "\($0.title.lowercased()) phase" }, "cycles average \(averageCycle) days, periods \(averagePeriod) days"].compactMap { $0 }
        if let nextStart, lateBy == 0 { parts.append("next period expected \(nextStart.formatted(.dateTime.day().month(.abbreviated)))") }
        if lateBy > 0 { parts.append("period \(lateBy) days late") }
        if let irregular { parts.append(irregular.lowercased()) }
        if heavyDaysRecent > 0 { parts.append("\(heavyDaysRecent) heavy-flow days in 90 days") }
        if let note = outlook.careText { parts.append(note) }
        return parts.joined(separator: ", ")
    }
}

/// The latest body logs, kept for code that has no model context (the Health
/// Profile, Care+). Refreshed by `ContentView` whenever the logs change.
@MainActor
enum CycleCache {
    static private(set) var days: [CycleDay] = []
    static let versionKey = "cycle.version"
    static let summaryKey = "cycle.summary"

    /// The outlook the summary line was last written with, so a change in contraception, PCOS
    /// or life stage rewrites it too.
    static private var lastOutlook: CycleOutlook?

    static func update(_ entries: [CycleEntry]) {
        let next = entries.map(\.snapshot).sorted { $0.day < $1.day }
        let outlook = CycleOutlook.of(UserProfile.current)
        guard next != days || outlook != lastOutlook else { return }
        days = next
        lastOutlook = outlook
        let summary = CycleSummary.build(next).softened(outlook)
        UserDefaults.standard.set(summary.careText, forKey: summaryKey)
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: versionKey) + 1, forKey: versionKey)
    }

    /// Softened for the person's contraception, PCOS or perimenopause, so every screen,
    /// check and reminder that reads it leaves out a fertile window that would be a guess.
    static var summary: CycleSummary { CycleSummary.build(days).softened(CycleOutlook.of(UserProfile.current)) }

    /// "Cycle day 14" for a date, while Women-friendly is on and a period
    /// started within the 45 days before it. Shown on symptom notes.
    static func label(on date: Date) -> String? {
        guard UserProfile.current.womensHealthEnabled else { return nil }
        let calendar = Day.calendar
        let day = calendar.startOfDay(for: date)
        guard let start = summary.starts.last(where: { $0 <= day }),
              let offset = calendar.dateComponents([.day], from: start, to: day).day, offset < 45 else { return nil }
        return "Cycle day \(offset + 1)"
    }

    /// The date with its cycle day, when there is one: "12 Nov · Cycle day 3".
    static func dated(_ text: String, _ date: Date) -> String {
        label(on: date).map { "\(text) · \($0)" } ?? text
    }

    /// Reads every log again (after a save, and when the app opens).
    static func refresh(in context: ModelContext) {
        update((try? context.fetch(FetchDescriptor<CycleEntry>())) ?? [])
    }
}

// MARK: - Pregnancy

enum PregnancyGuide {
    /// Weeks and days pregnant from the due date (40 weeks).
    static func progress(due: Date, now: Date = .now) -> (week: Int, day: Int, trimester: Int)? {
        let calendar = Day.calendar
        let left = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        let along = 280 - left
        guard along >= 0, along <= 300 else { return nil }
        let week = along / 7
        return (week, along % 7, week < 14 ? 1 : week < 28 ? 2 : 3)
    }

    /// The due date is far enough behind that `progress` has stopped (about three weeks):
    /// time to ask, gently, what's changed rather than ask for a due date again.
    static func isPastDue(due: Date, now: Date = .now) -> Bool {
        progress(due: due, now: now) == nil && due < now
    }

    private static let sizes: [Int: String] = [
        4: "a poppy seed", 5: "a sesame seed", 6: "a lentil", 7: "a blueberry", 8: "a raspberry", 9: "a cherry",
        10: "a strawberry", 11: "a lime", 12: "a plum", 13: "a lemon", 14: "a peach", 15: "an apple", 16: "an avocado",
        17: "a pear", 18: "a bell pepper", 19: "a mango", 20: "a banana", 21: "a carrot", 22: "a papaya",
        23: "a grapefruit", 24: "an ear of corn", 25: "a cauliflower", 26: "a lettuce", 27: "a cabbage",
        28: "an aubergine", 29: "a butternut squash", 30: "a cucumber", 31: "a coconut", 32: "a squash",
        33: "a pineapple", 34: "a cantaloupe", 35: "a honeydew melon", 36: "a papaya", 37: "a winter melon",
        38: "a pumpkin", 39: "a watermelon", 40: "a small pumpkin",
    ]

    static func size(week: Int) -> String? { sizes[min(max(week, 4), 40)].map { week < 4 ? "smaller than \($0)" : $0 } }

    struct Visit: Identifiable, Hashable {
        let id: String
        let title: String
        let weeks: ClosedRange<Int>
        let detail: String
    }

    static let visits: [Visit] = [
        Visit(id: "booking", title: "First antenatal visit", weeks: 6...10, detail: "History, blood tests and your due date."),
        Visit(id: "dating", title: "Dating scan", weeks: 8...14, detail: "Confirms how far along you are."),
        Visit(id: "nt", title: "First-trimester screening (NT scan)", weeks: 11...14, detail: "A scan and blood test, if your doctor offers it."),
        Visit(id: "anomaly", title: "Anomaly scan", weeks: 18...22, detail: "A detailed look at your baby's growth and organs."),
        Visit(id: "glucose", title: "Glucose test", weeks: 24...28, detail: "Checks for diabetes in pregnancy."),
        Visit(id: "tdap", title: "Whooping cough (Tdap) vaccine", weeks: 27...36, detail: "Protects your baby in the first months."),
        Visit(id: "growth", title: "Growth scan", weeks: 28...34, detail: "If your doctor suggests one."),
        Visit(id: "birthplan", title: "Talk through your birth plan", weeks: 34...37, detail: "Where, who, and what you'd like."),
        Visit(id: "weekly", title: "Weekly check-ups", weeks: 36...40, detail: "Blood pressure, baby's position and movements."),
    ]

    static let dangerSigns: [String] = [
        "Bleeding from the vagina",
        "A severe headache, blurred vision or swelling of the face and hands",
        "Severe or constant pain in your belly",
        "Fluid leaking from the vagina",
        "Your baby moving less than usual (from 24 weeks)",
        "A fever, or burning when you pee",
        "Thoughts of harming yourself or feeling unable to cope",
    ]
}

// MARK: - Screenings

struct Screening: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let minAge: Int
    let maxAge: Int
    /// Days between them.
    let every: Int
    var onlyAfterMenopause = false

    static let all: [Screening] = [
        Screening(id: "selfExam", title: "Breast self-check", detail: "Get to know what's normal for you; a few minutes once a month.", minAge: 20, maxAge: 120, every: 30),
        Screening(id: "cervical", title: "Cervical screening (Pap or HPV test)", detail: "Every 3 years, or 5 with an HPV test, as your doctor advises.", minAge: 25, maxAge: 65, every: 1095),
        Screening(id: "bloodCount", title: "Blood count and iron", detail: "Yearly, to catch anaemia early: common with heavy periods and in pregnancy.", minAge: 16, maxAge: 120, every: 365),
        Screening(id: "thyroid", title: "Thyroid test (TSH)", detail: "Every few years, sooner with irregular periods or tiredness.", minAge: 35, maxAge: 120, every: 1095),
        Screening(id: "mammogram", title: "Mammogram", detail: "Every 1 to 2 years from 40, as your doctor advises.", minAge: 40, maxAge: 74, every: 730),
        Screening(id: "bone", title: "Bone density scan", detail: "After menopause or from 65, to check for thinning bones.", minAge: 50, maxAge: 120, every: 730, onlyAfterMenopause: true),
    ]

    /// Which apply to this person, with when each was last done.
    static func applying(to person: UserProfile) -> [(screening: Screening, last: Date?, due: Bool)] {
        let age = person.age ?? 30
        let stage = person.stage
        return all.filter { screening in
            guard age >= screening.minAge && age <= screening.maxAge else { return false }
            if screening.onlyAfterMenopause { return stage == .menopause || age >= 65 }
            return true
        }.map { screening in
            let last = person.details.screenings?[screening.id]
            let due = last.map { (Day.calendar.dateComponents([.day], from: $0, to: .now).day ?? 0) >= screening.every } ?? true
            return (screening, last, due)
        }
    }
}

// MARK: - Female lab ranges

enum FemaleLabs {
    struct Range { let low: Double?; let high: Double?; let unit: String; let why: String }

    /// Ranges for women, for tests where they differ or matter more.
    static func range(for key: String, pregnant: Bool) -> Range? {
        switch key {
        case "haemoglobin", "hemoglobin": Range(low: pregnant ? 11 : 12, high: 15.5, unit: "g/dL", why: "Low with heavy periods, in pregnancy and with low iron")
        case "ferritin": Range(low: 15, high: 150, unit: "ng/mL", why: "Iron stores: often low before haemoglobin drops")
        case "iron": Range(low: 50, high: 170, unit: "µg/dL", why: "Low with heavy periods")
        case "hdl": Range(low: 50, high: nil, unit: "mg/dL", why: "Women's healthy HDL is higher: 50 or more")
        case "creatinine": Range(low: 0.5, high: 1.1, unit: "mg/dL", why: "Women's kidney range is lower")
        case "tsh": Range(low: 0.4, high: pregnant ? 3.0 : 4.0, unit: "mIU/L", why: "Thyroid affects periods, mood and fertility")
        case "vitamin d": Range(low: 30, high: 100, unit: "ng/mL", why: "Bones, especially after menopause")
        case "vitamin b12": Range(low: 200, high: 900, unit: "pg/mL", why: "Low with tiredness and on metformin")
        default: nil
        }
    }

    static let keys = ["haemoglobin", "ferritin", "iron", "tsh", "vitamin d", "vitamin b12", "hdl", "creatinine"]

    /// Women-friendly: the women's range shown alongside the report's own, never
    /// in place of it: "Women's range 12–15.5 g/dL", plus "your result is below
    /// it" when the result is in the report's range but not the women's.
    @MainActor
    static func alongside(_ value: LabValue) -> String? {
        let person = UserProfile.current
        guard person.womensHealthEnabled, let range = range(for: value.key, pregnant: person.isPregnant),
              range.unit.lowercased() == value.unit.lowercased() else { return nil }
        var text = "Women's range \(range.text) \(range.unit)"
        if value.flag == .normal {
            if let low = range.low, value.value < low { text += " · your result is below it" }
            if let high = range.high, value.value > high { text += " · your result is above it" }
        }
        return text
    }
}

extension FemaleLabs.Range {
    /// "12–15.5", "50 or more", "under 4".
    var text: String {
        switch (low, high) {
        case let (low?, high?): "\(low.formatted())–\(high.formatted())"
        case let (low?, nil): "\(low.formatted()) or more"
        case let (nil, high?): "under \(high.formatted())"
        default: ""
        }
    }
}
