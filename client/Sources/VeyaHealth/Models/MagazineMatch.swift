import Foundation
import SwiftUI

/// What a magazine story is about, from the fixed list the server tags stories with (server/app/services/magazine.py
/// › TOPICS, kept in step). Stories written before the tags (7 Dec), and Care+'s answers, are put on topics by the
/// words in them (`HealthTopic.in(_:)`). See DESIGN.md › Health magazine.
enum HealthTopic: String, CaseIterable, Sendable {
    case heart
    case bloodPressure = "blood-pressure"
    case bloodSugar = "blood-sugar"
    case weight, sleep
    case mentalHealth = "mental-health"
    case thyroid, kidney, liver, anaemia, vitamins
    case bonesJoints = "bones-joints"
    case lungs, allergies, infections, digestion, skin, eyes, food, fitness
    case womensHealth = "womens-health"
    case pregnancy
    case mensHealth = "mens-health"
    case children, ageing, cancer
    case tobaccoAlcohol = "tobacco-alcohol"
    case airHeat = "air-heat"

    /// Words and phrases that put a text on this topic. A phrase (with a space or an apostrophe) is found anywhere;
    /// a word must start a word of the text, and a word of three letters or fewer must be the whole word.
    var words: [String] {
        switch self {
        case .heart: ["heart", "cardiac", "cholesterol", "ldl", "hdl", "triglyceride", "stroke"]
        case .bloodPressure: ["blood pressure", "hypertension", "bp"]
        case .bloodSugar: ["diabet", "blood sugar", "glucose", "hba1c", "insulin", "prediabet"]
        case .weight: ["obesity", "obese", "overweight", "bmi", "waist", "weight"]
        case .sleep: ["sleep", "insomnia", "snoring"]
        case .mentalHealth: ["mental health", "depression", "anxiety", "stress", "mood"]
        case .thyroid: ["thyroid", "tsh"]
        case .kidney: ["kidney", "creatinine", "renal"]
        case .liver: ["liver", "hepat", "fatty liver"]
        case .anaemia: ["anaemi", "anemi", "haemoglobin", "hemoglobin", "ferritin", "iron"]
        case .vitamins: ["vitamin", "b12"]
        case .bonesJoints: ["bones", "bone", "joint", "arthritis", "osteoporo", "calcium"]
        case .lungs: ["lung", "asthma", "copd", "tuberculosis", "tb", "breathing"]
        case .allergies: ["allerg", "hay fever"]
        case .infections: ["infection", "virus", "viral", "dengue", "malaria", "influenza", "flu", "covid", "typhoid", "vaccin", "chikungunya"]
        case .digestion: ["gut", "stomach", "digestion", "digestive", "acidity", "bowel", "constipation"]
        case .skin: ["skin", "eczema", "acne", "psoriasis"]
        case .eyes: ["eye", "eyes", "vision", "eyesight", "cataract", "glaucoma", "myopia"]
        case .food: ["food", "diet", "nutrition", "salt", "meal", "eating"]
        case .fitness: ["exercise", "fitness", "workout", "physical activity", "walking", "steps"]
        case .womensHealth: ["women's health", "menstrua", "period", "pcos", "menopaus", "breast"]
        case .pregnancy: ["pregnan", "prenatal", "antenatal", "newborn", "maternal"]
        case .mensHealth: ["prostate", "testosterone", "men's health"]
        case .children: ["children", "child", "kids", "infant", "adolescent"]
        case .ageing: ["ageing", "aging", "elderly", "older adults", "dementia"]
        case .cancer: ["cancer", "tumour", "tumor", "oncolog"]
        case .tobaccoAlcohol: ["tobacco", "smoking", "smokers", "alcohol", "cigarette", "gutka", "vaping"]
        case .airHeat: ["air pollution", "pollution", "aqi", "heatwave", "heat wave", "heatstroke", "smog"]
        }
    }

    /// The topics a text is about, in this list's order.
    static func `in`(_ text: String) -> [HealthTopic] {
        let lower = text.lowercased()
        let tokens = lower.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return allCases.filter { topic in
            topic.words.contains { word in
                if word.contains(" ") || word.contains("'") { return lower.contains(word) }
                return word.count <= 3 ? tokens.contains(word) : tokens.contains { $0.hasPrefix(word) }
            }
        }
    }

    /// Topics only shown as "For you" while their section is on (Women-friendly, Men-friendly).
    var needsSection: Bool { self == .womensHealth || self == .pregnancy || self == .mensHealth }
}

extension MagazineIssue.Story {
    /// The server's tags; for a story without them, its topics from its kicker, headline and standfirst.
    var healthTopics: [HealthTopic] {
        let tagged = (topics ?? []).compactMap(HealthTopic.init(rawValue:))
        return tagged.isEmpty ? HealthTopic.in("\(kicker). \(headline). \(dek)") : tagged
    }

    /// A story about self-harm, suicide or eating disorders: never marked "For you", never offered from Care+ or the
    /// Health Profile, whatever the person's records say. It's still in the issue for anyone who reads it.
    var isSensitive: Bool {
        let text = "\(kicker) \(headline) \(dek) \(body.joined(separator: " "))".lowercased()
        return ["suicid", "self-harm", "self harm", "eating disorder", "anorexi", "bulimi", "overdose"].contains { text.contains($0) }
    }

    /// The story as Care+ reads it on this iPhone, with its source (the server reads its own copy).
    var careText: String {
        let published = source.published.map { ", \($0)" } ?? ""
        return ([headline, dek] + body + ["Try this: \(takeaway)", "Source: \(source.name)\(published), \(source.url)"])
            .joined(separator: "\n\n")
    }
}

/// "For you": which of this week's stories touch the person's own records, and why, worked out on this iPhone from
/// what's there (out-of-range lab results, ongoing prescriptions, conditions in Edit profile, this month's symptom
/// notes, a pregnancy or menopause in Women's health). Nothing is guessed: a story with no matching record isn't
/// marked, and nothing about the person is sent anywhere for this. See DESIGN.md › Health magazine.
struct MagazineMatch {
    struct Reason: Hashable {
        let topic: HealthTopic
        /// "Your LDL on 12 Aug", "Your Amlodipine", "High blood pressure in your profile".
        let text: String
    }

    /// The strongest reason for each topic: lab results first, then prescriptions, the profile, notes, the stage.
    let reasons: [HealthTopic: Reason]

    init(reasons: [HealthTopic: Reason]) {
        self.reasons = reasons
    }

    @MainActor
    init(notes: [SymptomNote], documents: [MedicalDocument], now: Date = .now) {
        var found: [HealthTopic: Reason] = [:]
        let person = UserProfile.current
        func add(_ topic: HealthTopic?, _ text: String) {
            guard let topic, found[topic] == nil else { return }
            if topic.needsSection {
                let on = topic == .mensHealth ? person.mensHealthEnabled : person.womensHealthEnabled
                guard on else { return }
            }
            found[topic] = Reason(topic: topic, text: text)
        }
        let day: (Date) -> String = { $0.formatted(.dateTime.day().month(.abbreviated)) }

        // Lab results outside their range, newest result per test.
        let labs = RecordTrends.labs(in: documents)
        for test in (labs.trends + labs.singles) where test.latest.flag != .normal {
            add(Self.topic(forTest: test.key) ?? Self.topic(for: test.category), "Your \(test.test) on \(day(test.last.date))")
        }
        // Medicines being taken now, from prescriptions.
        for course in RecordTrends.prescriptions(in: documents, now: now).active {
            add(Self.topic(for: course.category), "Your \(course.medicine)")
        }
        // Conditions in Edit profile. Mood conditions aren't named on screen.
        for condition in HealthCondition.allCases where person.has(condition) {
            let named = condition == .anxiety || condition == .depression ? "From your profile" : "\(condition.title) in your profile"
            add(Self.topic(for: condition), named)
        }
        // This month's symptom notes.
        let month = Day.calendar.date(byAdding: .day, value: -30, to: now) ?? now
        for note in notes where note.createdAt >= month {
            if let topic = Self.topic(for: note.category) {
                add(topic, "Your \(note.category.title.lowercased()) notes this month")
            }
        }
        // Women's health stage.
        switch person.stage {
        case .pregnant?: add(.pregnancy, "You're pregnant, from your profile")
        case .perimenopause?, .menopause?: add(.womensHealth, "Around menopause, from your profile")
        default: break
        }
        reasons = found
    }

    /// Why a story is for this person, or nil (no matching record, or a sensitive story).
    func reason(for story: MagazineIssue.Story) -> Reason? {
        guard !story.isSensitive else { return nil }
        return story.healthTopics.lazy.compactMap { reasons[$0] }.first
    }

    /// The order to read the issue in: the cover story first, then the stories for this person (in the issue's
    /// order), then the rest. Positions in the server's issue (story numbers stay the server's).
    func order(_ issue: MagazineIssue) -> [Int] {
        guard !issue.stories.isEmpty else { return [] }
        let rest = Array(issue.stories.indices.dropFirst())
        let mine = rest.filter { reason(for: issue.stories[$0]) != nil }
        return [0] + mine + rest.filter { !mine.contains($0) }
    }

    /// A story on one of `topics` (a Care+ answer's), skipping `except` and sensitive stories: one for this person
    /// first. Its position in the issue.
    func story(on topics: [HealthTopic], in issue: MagazineIssue, except: Int? = nil) -> Int? {
        guard !topics.isEmpty else { return nil }
        let covered = issue.stories.indices.filter { index in
            let story = issue.stories[index]
            return index != except && !story.isSensitive && !Set(story.healthTopics).isDisjoint(with: topics)
        }
        return covered.first { reason(for: issue.stories[$0]) != nil } ?? covered.first
    }

    // MARK: Records to topics

    static func topic(forTest key: String) -> HealthTopic? {
        let key = key.lowercased()
        if ["vitamin d", "vitamin b12", "b12", "folate"].contains(where: { key.contains($0) }) { return .vitamins }
        if ["haemoglobin", "hemoglobin", "ferritin", "iron"].contains(where: { key.contains($0) }) { return .anaemia }
        if ["ldl", "hdl", "cholesterol", "triglyceride"].contains(where: { key.contains($0) }) { return .heart }
        if ["hba1c", "glucose", "sugar"].contains(where: { key.contains($0) }) { return .bloodSugar }
        if ["tsh", "t3", "t4"].contains(where: { key.contains($0) }) { return .thyroid }
        if ["creatinine", "urea", "egfr"].contains(where: { key.contains($0) }) { return .kidney }
        if ["alt", "ast", "sgpt", "sgot", "bilirubin"].contains(key) { return .liver }
        return nil
    }

    static func topic(for category: DocumentCategory) -> HealthTopic? {
        switch category {
        case .bloodCount: .anaemia
        case .heart: .heart
        case .diabetes: .bloodSugar
        case .thyroid: .thyroid
        case .liver: .liver
        case .kidney, .urine: .kidney
        case .vitamins: .vitamins
        case .infection: .infections
        case .bloodPressure: .bloodPressure
        case .eyes: .eyes
        case .skin: .skin
        case .bones: .bonesJoints
        case .stomach: .digestion
        case .mind: .mentalHealth
        case .womensHealth: .womensHealth
        case .allergy: .allergies
        case .hormones, .imaging, .general, .ent, .dental, .other: nil
        }
    }

    static func topic(for condition: HealthCondition) -> HealthTopic? {
        switch condition {
        case .diabetes, .prediabetes: .bloodSugar
        case .highBloodPressure: .bloodPressure
        case .highCholesterol, .heartCondition: .heart
        case .thyroid: .thyroid
        case .asthma: .lungs
        case .kidneyDisease: .kidney
        case .pcos: .womensHealth
        case .arthritis: .bonesJoints
        case .anxiety, .depression: .mentalHealth
        case .migraine: nil
        }
    }

    static func topic(for category: SymptomCategory) -> HealthTopic? {
        switch category {
        case .sleep: .sleep
        case .mood: .mentalHealth
        case .stomach: .digestion
        case .skin: .skin
        case .eyes: .eyes
        case .cold: .infections
        case .ortho: .bonesJoints
        case .period: .womensHealth
        case .allergy: .allergies
        case .urinary: .mensHealth
        case .head, .ent, .chest, .fatigue, .general: nil
        }
    }
}

// MARK: - Opening the magazine

/// Opens the magazine at one story, from anywhere (Care+'s "Read more" chip, the Health Profile's card). Set in
/// `ContentView`.
struct OpenMagazine {
    let perform: @MainActor (Int) -> Void

    @MainActor func callAsFunction(_ story: Int) { perform(story) }
}

private struct OpenMagazineKey: EnvironmentKey {
    static let defaultValue = OpenMagazine { _ in }
}

extension EnvironmentValues {
    var openMagazine: OpenMagazine {
        get { self[OpenMagazineKey.self] }
        set { self[OpenMagazineKey.self] = newValue }
    }
}

extension CareTopic {
    /// Care+ about one magazine story: "magazine:<week>:<index>", which the server reads from its own copy.
    static func magazine(_ story: MagazineIssue.Story, index: Int, week: String) -> CareTopic {
        CareTopic(
            id: "magazine:\(week.prefix(10)):\(index)",
            source: .labs,
            title: story.headline,
            summary: story.careText,
            take: "",
            questions: ["What does this mean for me?", "Does anything in my records relate to this?", "What's one thing I could do this week?", "When should I see a doctor about this?"]
        )
    }

    /// A chat about a magazine story.
    var isMagazine: Bool { id.hasPrefix("magazine:") }
}
