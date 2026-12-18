import SwiftData
import SwiftUI

// Men's Health and the app-wide Men-friendly switch: the logs (blood pressure,
// waist, mood check-ins, prostate symptom scores), what they add up to, the
// screenings for men by age, and men's lab ranges. See DESIGN.md › Men-friendly.

/// The men's colour: a deep, calm blue, with a lighter partner for gradients.
enum MenStyle {
    static let accent = Color(hex: 0x3A6FC4)
    static let light = Color(hex: 0x8DB2EC)
    static let deep = Color(hex: 0x2B4F8F)
}

// MARK: - Log

enum MensLogKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case bloodPressure, waist, mood, prostate

    var id: Self { self }

    var title: String {
        switch self {
        case .bloodPressure: "Blood pressure"
        case .waist: "Waist"
        case .mood: "Mood check-in"
        case .prostate: "Prostate check"
        }
    }

    var symbol: String {
        switch self {
        case .bloodPressure: "heart.text.square.fill"
        case .waist: "ruler.fill"
        case .mood: "face.smiling"
        case .prostate: "drop.triangle.fill"
        }
    }
}

/// One men's log. `values` depends on the kind: blood pressure is [systolic,
/// diastolic]; waist is [cm]; mood is the two PHQ-2 answers (0–3 each); the
/// prostate check is the seven IPSS answers (0–5 each, the last being how many
/// times you get up at night to pee).
@Model
final class MensLog {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var day: Date
    var kindRaw: String
    var values: [Double]
    var note: String = ""

    init(day: Date = .now, kind: MensLogKind, values: [Double], note: String = "") {
        self.day = day
        kindRaw = kind.rawValue
        self.values = values
        self.note = note
    }

    var kind: MensLogKind { MensLogKind(rawValue: kindRaw) ?? .bloodPressure }
    var snapshot: MensEntry { MensEntry(day: day, kind: kind, values: values) }
}

/// A men's log as a plain value, for the engines.
struct MensEntry: Hashable, Sendable {
    let day: Date
    let kind: MensLogKind
    let values: [Double]
}

// MARK: - Questions

enum MensQuestions {
    /// PHQ-2: the two-question mood screen doctors use. 3 or more is worth a talk.
    static let mood = ["Little interest or pleasure in doing things", "Feeling down, low or hopeless"]
    static let moodAnswers = ["Not at all", "Several days", "More than half the days", "Nearly every day"]

    /// IPSS: the seven-question prostate symptom score, over the last month.
    static let prostate = [
        "Not emptying your bladder fully",
        "Needing to pee again within 2 hours",
        "Stopping and starting while you pee",
        "Finding it hard to wait",
        "A weak stream",
        "Pushing or straining to start",
    ]
    static let prostateAnswers = ["Never", "Less than 1 in 5 times", "Less than half the time", "About half the time", "More than half the time", "Almost always"]
    static let night = "How many times do you get up at night to pee?"
    static let nightAnswers = ["None", "1", "2", "3", "4", "5 or more"]

    /// The IPSS bands.
    static func prostateBand(_ score: Int) -> (title: String, color: Color, advice: String) {
        switch score {
        case ..<8: ("Mild", Theme.good, "Mild symptoms are common as men get older. Less fluid in the evening, and less caffeine and alcohol, often help.")
        case ..<20: ("Moderate", Theme.Metric.orange, "Moderate symptoms are worth a chat with your doctor. Treatments work well, and a check rules out other causes.")
        default: ("Severe", Theme.Metric.red, "Severe symptoms: please see your doctor soon. If you can't pee at all, or see blood, get help today.")
        }
    }
}

// MARK: - Summary

/// What the men's logs and profile add up to.
struct MensSummary: Sendable {
    struct Reading: Hashable, Sendable { let systolic: Int; let diastolic: Int; let day: Date }

    let readings: [Reading]
    let waistCm: Double?
    let waistDay: Date?
    let mood: (score: Int, day: Date)?
    let prostate: (score: Int, night: Int, day: Date)?

    var latest: Reading? { readings.last }
    var hasData: Bool { !readings.isEmpty || waistCm != nil || mood != nil || prostate != nil }

    /// Average of the readings in the last 14 days.
    var average: (systolic: Int, diastolic: Int)? {
        let since = Day.calendar.date(byAdding: .day, value: -14, to: .now) ?? .now
        let recent = readings.filter { $0.day >= since }
        guard !recent.isEmpty else { return nil }
        let s = Double(recent.map(\.systolic).reduce(0, +)) / Double(recent.count)
        let d = Double(recent.map(\.diastolic).reduce(0, +)) / Double(recent.count)
        return (Int(s.rounded()), Int(d.rounded()))
    }

    /// Readings at 140/90 or above in the last 30 days.
    var highReadings: Int {
        let since = Day.calendar.date(byAdding: .day, value: -30, to: .now) ?? .now
        return readings.filter { $0.day >= since && ($0.systolic >= 140 || $0.diastolic >= 90) }.count
    }

    /// "Normal", "Raised", "High" for a reading.
    static func band(_ systolic: Int, _ diastolic: Int) -> (title: String, color: Color) {
        if systolic >= 180 || diastolic >= 120 { return ("Very high", Theme.Metric.red) }
        if systolic >= 140 || diastolic >= 90 { return ("High", Theme.Metric.red) }
        if systolic >= 130 || diastolic >= 80 { return ("Raised", Theme.Metric.orange) }
        if systolic < 90 || diastolic < 60 { return ("Low", Theme.Metric.blue) }
        return ("Healthy", Theme.good)
    }

    /// Men's waist bands: under 94 cm, 94–101 raised, 102 and over high (90 cm is
    /// used as the line for South Asian men, so 90 is "raised" too).
    static func waistBand(_ cm: Double) -> (title: String, color: Color) {
        if cm >= 102 { return ("High", Theme.Metric.red) }
        if cm >= 90 { return ("Raised", Theme.Metric.orange) }
        return ("Healthy", Theme.good)
    }

    static func build(_ entries: [MensEntry], details: HealthDetails) -> MensSummary {
        let sorted = entries.sorted { $0.day < $1.day }
        let readings = sorted.filter { $0.kind == .bloodPressure && $0.values.count >= 2 }
            .map { Reading(systolic: Int($0.values[0]), diastolic: Int($0.values[1]), day: $0.day) }
        let waist = sorted.last(where: { $0.kind == .waist && !$0.values.isEmpty })
        let mood = sorted.last(where: { $0.kind == .mood && $0.values.count >= 2 })
        let prostate = sorted.last(where: { $0.kind == .prostate && $0.values.count >= 7 })
        return MensSummary(
            readings: readings,
            waistCm: waist?.values.first ?? details.waistCm.map(Double.init),
            waistDay: waist?.day,
            mood: mood.map { (Int($0.values.prefix(2).reduce(0, +)), $0.day) },
            prostate: prostate.map { (Int($0.values.prefix(7).reduce(0, +)), Int($0.values[6]), $0.day) }
        )
    }

    /// One line for Care+.
    var careText: String {
        var parts: [String] = []
        if let latest { parts.append("blood pressure \(latest.systolic)/\(latest.diastolic) on \(latest.day.formatted(.dateTime.day().month(.abbreviated)))") }
        if let average, readings.count > 1 { parts.append("14-day average \(average.systolic)/\(average.diastolic)") }
        if let waistCm { parts.append("waist \(Int(waistCm)) cm") }
        if let mood { parts.append("mood check-in score \(mood.score) of 6") }
        if let prostate { parts.append("prostate symptom score \(prostate.score) of 35 (\(MensQuestions.prostateBand(prostate.score).title.lowercased())), up \(prostate.night) times a night") }
        return parts.joined(separator: ", ")
    }
}

/// The latest men's logs, kept for code without a model context (Today, Care+,
/// Daily Metrics, checks). Refreshed by `ContentView` and on every save.
@MainActor
enum MensCache {
    static private(set) var entries: [MensEntry] = []
    static let versionKey = "mens.version"
    static let summaryKey = "mens.summary"

    static func update(_ logs: [MensLog]) {
        let next = logs.map(\.snapshot).sorted { $0.day < $1.day }
        guard next != entries else { return }
        entries = next
        UserDefaults.standard.set(summary.careText, forKey: summaryKey)
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: versionKey) + 1, forKey: versionKey)
    }

    static var summary: MensSummary { MensSummary.build(entries, details: UserProfile.current.details) }

    static func refresh(in context: ModelContext) {
        update((try? context.fetch(FetchDescriptor<MensLog>())) ?? [])
    }
}

// MARK: - Screenings

/// Screenings for men by age, stored with the women's under
/// `HealthDetails.screenings`, ids starting "men-".
struct MenScreening: Identifiable, Hashable {
    let id: String
    let title: String
    let detail: String
    let minAge: Int
    let maxAge: Int
    /// Days between them.
    let every: Int

    static let all: [MenScreening] = [
        MenScreening(id: "men-selfCheck", title: "Testicular self-check", detail: "Once a month, in or after a warm shower. Look for a lump, swelling or a change in feel.", minAge: 15, maxAge: 60, every: 30),
        MenScreening(id: "men-bp", title: "Blood pressure check", detail: "At least once a year; men's blood pressure tends to rise earlier.", minAge: 18, maxAge: 120, every: 365),
        MenScreening(id: "men-cholesterol", title: "Cholesterol (lipid profile)", detail: "Every 4 to 6 years from 35, or every year with heart risks.", minAge: 35, maxAge: 120, every: 1825),
        MenScreening(id: "men-diabetes", title: "Blood sugar (HbA1c)", detail: "Every 3 years from 35, sooner with weight, family history or high blood pressure.", minAge: 35, maxAge: 120, every: 1095),
        MenScreening(id: "men-bowel", title: "Bowel screening", detail: "A stool test every 1 to 2 years from 45, or a colonoscopy as your doctor advises.", minAge: 45, maxAge: 75, every: 730),
        MenScreening(id: "men-prostate", title: "Prostate (PSA) talk", detail: "Talk with your doctor about the pros and cons of a PSA test, from 50, or 45 with a family history.", minAge: 50, maxAge: 70, every: 730),
        MenScreening(id: "men-aaa", title: "Aortic aneurysm scan", detail: "A one-off ultrasound for men 65 to 75 who have ever smoked.", minAge: 65, maxAge: 75, every: 36500),
        MenScreening(id: "men-skin", title: "Skin check", detail: "A yearly look at moles and spots, more often if you work outdoors.", minAge: 40, maxAge: 120, every: 365),
    ]

    /// Which apply to this person, with when each was last done.
    static func applying(to person: UserProfile) -> [(screening: MenScreening, last: Date?, due: Bool)] {
        let age = person.age ?? 30
        let family = person.details.prostateFamily == true
        let smoked = person.details.smoking?.smokesNow == true || person.details.smoking == .quit
        return all.filter { screening in
            switch screening.id {
            case "men-prostate": return age >= (family ? 45 : screening.minAge) && age <= screening.maxAge
            case "men-aaa": return smoked && age >= screening.minAge && age <= screening.maxAge
            case "men-cholesterol", "men-diabetes":
                let risk = person.has(.highBloodPressure) || person.has(.diabetes) || person.has(.prediabetes) || person.runs(.heartDisease) || person.runs(.diabetes)
                return age >= (risk ? 25 : screening.minAge)
            default: return age >= screening.minAge && age <= screening.maxAge
            }
        }.map { screening in
            let last = person.details.screenings?[screening.id]
            let gap = screening.id == "men-cholesterol" && (person.has(.highCholesterol) || person.runs(.heartDisease)) ? 365 : screening.every
            let due = last.map { (Day.calendar.dateComponents([.day], from: $0, to: .now).day ?? 0) >= gap } ?? true
            return (screening, last, due)
        }
    }
}

// MARK: - Male lab ranges

enum MaleLabs {
    struct Range { let low: Double?; let high: Double?; let unit: String; let why: String }

    /// Ranges for men, for tests where they differ or matter more. PSA's upper
    /// line rises with age.
    static func range(for key: String, age: Int?) -> Range? {
        switch key {
        case "haemoglobin", "hemoglobin": Range(low: 13.5, high: 17.5, unit: "g/dL", why: "Men's range is higher; low can mean blood loss, worth a check")
        case "ferritin": Range(low: 30, high: 400, unit: "ng/mL", why: "Iron stores; high can mean inflammation or iron overload")
        case "creatinine": Range(low: 0.7, high: 1.3, unit: "mg/dL", why: "Men's kidney range is higher, with more muscle")
        case "hdl": Range(low: 40, high: nil, unit: "mg/dL", why: "The 'good' cholesterol: 40 or more for men")
        case "testosterone": Range(low: 300, high: 1000, unit: "ng/dL", why: "Best tested in the morning; falls slowly with age")
        case "psa", "prostate specific antigen":
            Range(low: nil, high: psaLimit(age: age), unit: "ng/mL", why: "Rises with age and a bigger prostate; a talk with your doctor, not a diagnosis")
        case "uric acid": Range(low: 3.4, high: 7.0, unit: "mg/dL", why: "High raises the risk of gout, more common in men")
        default: nil
        }
    }

    static func psaLimit(age: Int?) -> Double {
        switch age ?? 50 {
        case ..<50: 2.5
        case ..<60: 3.5
        case ..<70: 4.5
        default: 6.5
        }
    }

    static let keys = ["haemoglobin", "ferritin", "creatinine", "hdl", "testosterone", "psa", "uric acid"]

    /// Men-friendly: the men's range shown alongside the report's own, never in
    /// place of it.
    @MainActor
    static func alongside(_ value: LabValue) -> String? {
        let person = UserProfile.current
        guard person.mensHealthEnabled, let range = range(for: value.key, age: person.age),
              range.unit.lowercased() == value.unit.lowercased() else { return nil }
        var text = "Men's range \(range.text) \(range.unit)"
        if value.flag == .normal {
            if let low = range.low, value.value < low { text += " · your result is below it" }
            if let high = range.high, value.value > high { text += " · your result is above it" }
        }
        return text
    }
}

extension MaleLabs.Range {
    var text: String {
        switch (low, high) {
        case let (low?, high?): "\(low.formatted())–\(high.formatted())"
        case let (low?, nil): "\(low.formatted()) or more"
        case let (nil, high?): "under \(high.formatted())"
        default: ""
        }
    }
}

/// Both lab notes for a result: women's and men's ranges, when either switch is on.
@MainActor
enum SexLabs {
    static func notes(_ value: LabValue) -> [(text: String, color: Color)] {
        var out: [(text: String, color: Color)] = []
        if let women = FemaleLabs.alongside(value) { out.append((women, CyclePhase.menstrual.color)) }
        if let men = MaleLabs.alongside(value) { out.append((men, MenStyle.accent)) }
        return out
    }
}
