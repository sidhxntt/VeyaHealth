import Foundation

/// A place on the digital twin: the skin (the whole body), an organ, or a joint. The numbers are the ones in the
/// figure's file (`TwinCloud`, `client/scripts/twin/organs.py`). See DESIGN.md › Digital twin.
enum TwinPart: Int, CaseIterable, Identifiable, Hashable, Sendable {
    case body = 0
    case brain, eyes, noseThroat, thyroid, lungs, heart, liver, stomach, pancreas, kidneys, gut, bladder, womb, prostate
    case neck, shoulders, lowerBack, wrists, knees, ankles

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .body: "Whole body"
        case .brain: "Brain"
        case .eyes: "Eyes"
        case .noseThroat: "Nose & throat"
        case .thyroid: "Thyroid"
        case .lungs: "Lungs"
        case .heart: "Heart"
        case .liver: "Liver"
        case .stomach: "Stomach"
        case .pancreas: "Pancreas"
        case .kidneys: "Kidneys"
        case .gut: "Gut"
        case .bladder: "Bladder"
        case .womb: "Womb & ovaries"
        case .prostate: "Prostate"
        case .neck: "Neck"
        case .shoulders: "Shoulders"
        case .lowerBack: "Lower back"
        case .wrists: "Wrists"
        case .knees: "Knees"
        case .ankles: "Ankles"
        }
    }

    static let joints: Set<TwinPart> = [.neck, .shoulders, .lowerBack, .wrists, .knees, .ankles]

    /// The parts this figure has: the womb on hers, the prostate on his.
    static func shown(on figure: Gender) -> [TwinPart] {
        allCases.filter { $0 != (figure == .female ? .prostate : .womb) }
    }
}

/// What the Health Profile has connected to one part of the body. The twin says nothing of its own about an organ:
/// it only shows where the profile's connections are.
struct TwinReading: Identifiable, Hashable {
    enum Tone: Hashable { case watch, helping, context, none }

    let part: TwinPart
    /// Strongest first, as the profile orders them.
    let insights: [CrossInsight]

    var id: Int { part.rawValue }
    var watching: Int { insights.filter { $0.effect == .watch }.count }
    var helping: Int { insights.filter { $0.effect == .helping }.count }
    var context: Int { insights.filter { $0.effect == .neutral }.count }

    /// Anything to watch colours the part as to watch, as a pair's line on the map does.
    var tone: Tone {
        if watching > 0 { return .watch }
        if helping > 0 { return .helping }
        return insights.isEmpty ? .none : .context
    }

    /// "1 to watch · 2 helping", or "Nothing connected yet".
    var summary: String {
        var parts: [String] = []
        if watching > 0 { parts.append("\(watching) to watch") }
        if helping > 0 { parts.append("\(helping) helping") }
        if context > 0 { parts.append("\(context) for context") }
        return parts.isEmpty ? "Nothing connected yet" : parts.joined(separator: " · ")
    }

    /// Every connection here leans on sample sleep, steps or heart rate (they show, labelled, and count for nothing).
    @MainActor var sampleOnly: Bool { !insights.isEmpty && insights.allSatisfy(\.showsSampleLabel) }
}

/// Places the Health Profile's connections on the body, from what each one is already tagged as being about
/// (`CrossInsight.entities`: a test, a symptom area, a metric, mood, a document) and, for the ones that come from
/// Edit profile with no tag, the condition or injury in its id. A connection about nothing with a place of its own
/// (vitamins, a blood count, skin, energy, steps) belongs to the whole body.
enum TwinMap {
    /// Lab tests by a word in their key (`LabValue.key`).
    private static let tests: [(words: [String], part: TwinPart)] = [
        (["ldl", "hdl", "triglyceride", "triglycerides", "cholesterol", "lipoprotein", "troponin"], .heart),
        (["hba1c", "glucose", "insulin", "sugar"], .pancreas),
        (["tsh", "t3", "t4", "thyroid"], .thyroid),
        (["alt", "ast", "sgpt", "sgot", "bilirubin", "alp", "ggt", "albumin", "alkaline"], .liver),
        (["creatinine", "urea", "bun", "egfr", "uric"], .kidneys),
        (["psa"], .prostate),
    ]

    private static let symptoms: [SymptomCategory: Set<TwinPart>] = [
        .cold: [.noseThroat, .lungs], .head: [.brain], .ent: [.noseThroat], .eyes: [.eyes], .chest: [.heart, .lungs],
        .stomach: [.stomach, .gut], .ortho: TwinPart.joints, .skin: [.body], .fatigue: [.body], .sleep: [.brain],
        .mood: [.brain], .allergy: [.noseThroat], .period: [.womb], .urinary: [.bladder, .prostate], .general: [.body],
    ]

    private static let documents: [DocumentCategory: Set<TwinPart>] = [
        .heart: [.heart], .bloodPressure: [.heart], .diabetes: [.pancreas], .thyroid: [.thyroid], .liver: [.liver],
        .kidney: [.kidneys], .urine: [.kidneys, .bladder], .stomach: [.stomach, .gut], .mind: [.brain],
        .bones: TwinPart.joints, .ent: [.noseThroat], .eyes: [.eyes], .womensHealth: [.womb], .allergy: [.noseThroat],
    ]

    /// Edit profile's conditions and injuries, by the word in a profile connection's id ("you-untested-diabetes").
    private static let profile: [(word: String, parts: Set<TwinPart>)] = [
        (HealthCondition.prediabetes.rawValue, [.pancreas]), (HealthCondition.diabetes.rawValue, [.pancreas]),
        (HealthCondition.highBloodPressure.rawValue, [.heart]), (HealthCondition.highCholesterol.rawValue, [.heart]),
        (HealthCondition.heartCondition.rawValue, [.heart]), (HealthCondition.thyroid.rawValue, [.thyroid]),
        (HealthCondition.asthma.rawValue, [.lungs]), (HealthCondition.kidneyDisease.rawValue, [.kidneys]),
        (HealthCondition.pcos.rawValue, [.womb]), (HealthCondition.migraine.rawValue, [.brain]),
        (HealthCondition.arthritis.rawValue, TwinPart.joints), (HealthCondition.anxiety.rawValue, [.brain]),
        (HealthCondition.depression.rawValue, [.brain]),
        ("injury-\(Injury.lowerBack.rawValue)", [.lowerBack]), ("injury-\(Injury.knees.rawValue)", [.knees]),
        ("injury-\(Injury.shoulders.rawValue)", [.shoulders]), ("injury-\(Injury.wrists.rawValue)", [.wrists]),
        ("injury-\(Injury.ankles.rawValue)", [.ankles]), ("injury-\(Injury.neck.rawValue)", [.neck]),
    ]

    /// The joint a muscles-and-joints connection names, from its own words ("2 notes about your knees").
    private static let jointWords: [(word: String, part: TwinPart)] = [
        ("lower back", .lowerBack), ("knee", .knees), ("shoulder", .shoulders), ("wrist", .wrists), ("ankle", .ankles), ("neck", .neck),
    ]

    static func part(forTest key: String) -> TwinPart? {
        // "Total cholesterol" is keyed as "total" (`LabValue.key` drops the word cholesterol).
        if key.lowercased() == "total" { return .heart }
        let words = key.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return tests.first { entry in entry.words.contains { words.contains($0) } }?.part
    }

    /// Where on this figure a connection belongs. Never empty: with no place of its own it's the whole body.
    static func parts(for insight: CrossInsight, documents: [MedicalDocument], figure: Gender) -> Set<TwinPart> {
        var found: Set<TwinPart> = []
        var fromDocuments: Set<TwinPart> = []
        for entity in insight.entities {
            let pieces = entity.split(separator: ":", maxSplits: 1).map(String.init)
            guard pieces.count == 2 else { continue }
            switch pieces[0] {
            case "test":
                found.insert(part(forTest: pieces[1]) ?? .body)
            case "cat":
                if let category = SymptomCategory(rawValue: pieces[1]) { found.formUnion(symptoms[category] ?? [.body]) }
            case "metric":
                found.insert(pieces[1] == "sleep" ? .brain : pieces[1] == "heart" ? .heart : .body)
            case "mind":
                found.insert(.brain)
            case "doc":
                if let document = documents.first(where: { $0.fileID.uuidString == pieces[1] }) {
                    fromDocuments.formUnion(Self.documents[document.category] ?? [])
                }
            default:
                break
            }
        }
        // A document says less than a test or a symptom area: it only places a connection that has nothing closer.
        if found.subtracting([.body]).isEmpty { found.formUnion(fromDocuments) }
        if insight.fromProfile || found.subtracting([.body]).isEmpty {
            for entry in profile where insight.id.localizedCaseInsensitiveContains(entry.word) { found.formUnion(entry.parts) }
        }
        // A named joint narrows "muscles and joints" to that joint.
        if found.isSuperset(of: TwinPart.joints) {
            let text = insight.title.lowercased()
            var named = Set(jointWords.filter { text.contains($0.word) }.map(\.part))
            for entry in profile where entry.word.hasPrefix("injury-") && insight.id.localizedCaseInsensitiveContains(entry.word) {
                named.formUnion(entry.parts)
            }
            if !named.isEmpty { found.subtract(TwinPart.joints); found.formUnion(named) }
        }
        // His figure has no womb, hers no prostate: what's left, or the whole body.
        found.remove(figure == .female ? .prostate : .womb)
        if found.count > 1 { found.remove(.body) }
        return found.isEmpty ? [.body] : found
    }

    /// Every part of this figure with the connections placed on it, in the body's order (the whole body first).
    static func readings(insights: [CrossInsight], documents: [MedicalDocument], figure: Gender) -> [TwinReading] {
        var placed: [TwinPart: [CrossInsight]] = [:]
        for insight in insights {
            for part in parts(for: insight, documents: documents, figure: figure) { placed[part, default: []].append(insight) }
        }
        return TwinPart.shown(on: figure).map { TwinReading(part: $0, insights: placed[$0] ?? []) }
    }
}
