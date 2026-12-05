import CryptoKit
import Foundation
import SwiftData

/// How each SwiftData model travels to the server: one record per item, keyed by
/// (`kind`, `syncID`), with the model's stored properties as a JSON payload. The
/// server never reads payloads (see server/README.md › How sync works), so the
/// names here are the property names, and logs point at their parent's `syncID`.
enum SyncKind: String, CaseIterable {
    // Parents before the logs that point at them, so a pull can link them up.
    case symptomNote = "symptom_note"
    case medicalDocument = "medical_document"
    case medication
    case personalGoal = "personal_goal"
    case personalChallenge = "personal_challenge"
    case workoutPlan = "workout_plan"
    case scoreSnapshot = "score_snapshot"
    case cycleEntry = "cycle_entry"
    case mensLog = "mens_log"
    case mindLog = "mind_log"
    case foodEntry = "food_entry"
    case weightEntry = "weight_entry"
    case foodRecipe = "food_recipe"
    case doseLog = "dose_log"
    case goalLog = "goal_log"
    case challengeLog = "challenge_log"
    case workoutLog = "workout_log"
    /// Not SwiftData: the profile and settings in UserDefaults, one record each (id "me").
    case profile
    case setting
}

/// ISO 8601 with milliseconds, so a date read back encodes to the same text.
enum WireDate {
    private nonisolated(unsafe) static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private nonisolated(unsafe) static let plain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func string(_ date: Date) -> String { formatter.string(from: date) }
    static func optional(_ date: Date?) -> Any { date.map(string) ?? NSNull() }

    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return formatter.date(from: text) ?? plain.date(from: text)
    }
}

/// Reads payload fields with the model's own value as the fallback, so a field the
/// server copy lacks (an older app wrote it) keeps what's there.
struct Payload {
    let raw: JSON

    func string(_ key: String, _ fallback: String) -> String { raw[key] as? String ?? fallback }
    func optionalString(_ key: String, _ fallback: String?) -> String? {
        raw.keys.contains(key) ? raw[key] as? String : fallback
    }
    func int(_ key: String, _ fallback: Int) -> Int { (raw[key] as? NSNumber)?.intValue ?? fallback }
    func double(_ key: String, _ fallback: Double) -> Double { (raw[key] as? NSNumber)?.doubleValue ?? fallback }
    func optionalDouble(_ key: String, _ fallback: Double?) -> Double? {
        raw.keys.contains(key) ? (raw[key] as? NSNumber)?.doubleValue : fallback
    }
    func bool(_ key: String, _ fallback: Bool) -> Bool { raw[key] as? Bool ?? fallback }
    func date(_ key: String, _ fallback: Date) -> Date { WireDate.date(raw[key]) ?? fallback }
    func optionalDate(_ key: String, _ fallback: Date?) -> Date? {
        raw.keys.contains(key) ? WireDate.date(raw[key]) : fallback
    }
    func ints(_ key: String, _ fallback: [Int]) -> [Int] { (raw[key] as? [NSNumber])?.map(\.intValue) ?? fallback }
    func doubles(_ key: String, _ fallback: [Double]) -> [Double] { (raw[key] as? [NSNumber])?.map(\.doubleValue) ?? fallback }
    func strings(_ key: String, _ fallback: [String]) -> [String] { raw[key] as? [String] ?? fallback }
    func parent(_ key: String) -> String? { raw[key] as? String }
}

/// Every SwiftData item as (kind, id, payload), and back. Reading (`all`, `payload`, `fingerprint`) works in any
/// context, so the launch check can run off the main thread (SyncScanner); writing is the main context's.
enum SyncRecords {
    struct Item {
        let kind: SyncKind
        let id: String
        let payload: JSON
    }

    // MARK: Out

    /// Everything stored on this device, keyed "kind/id".
    static func all(in context: ModelContext) -> [String: Item] {
        var out: [String: Item] = [:]
        func put(_ kind: SyncKind, _ id: String, _ payload: JSON) { out["\(kind.rawValue)/\(id)"] = Item(kind: kind, id: id, payload: payload) }
        for item in fetch(SymptomNote.self, in: context) { put(.symptomNote, item.syncID, payload(item)) }
        for item in fetch(MedicalDocument.self, in: context) { put(.medicalDocument, item.syncID, payload(item)) }
        for item in fetch(Medication.self, in: context) { put(.medication, item.syncID, payload(item)) }
        for item in fetch(DoseLog.self, in: context) { put(.doseLog, item.syncID, payload(item)) }
        for item in fetch(PersonalGoal.self, in: context) { put(.personalGoal, item.syncID, payload(item)) }
        for item in fetch(GoalLog.self, in: context) { put(.goalLog, item.syncID, payload(item)) }
        for item in fetch(PersonalChallenge.self, in: context) { put(.personalChallenge, item.syncID, payload(item)) }
        for item in fetch(ChallengeLog.self, in: context) { put(.challengeLog, item.syncID, payload(item)) }
        for item in fetch(WorkoutPlan.self, in: context) { put(.workoutPlan, item.syncID, payload(item)) }
        for item in fetch(WorkoutLog.self, in: context) { put(.workoutLog, item.syncID, payload(item)) }
        for item in fetch(ScoreSnapshot.self, in: context) { put(.scoreSnapshot, item.syncID, payload(item)) }
        for item in fetch(CycleEntry.self, in: context) { put(.cycleEntry, item.syncID, payload(item)) }
        for item in fetch(MensLog.self, in: context) { put(.mensLog, item.syncID, payload(item)) }
        for item in fetch(MindLog.self, in: context) { put(.mindLog, item.syncID, payload(item)) }
        for item in fetch(FoodEntry.self, in: context) { put(.foodEntry, item.syncID, payload(item)) }
        for item in fetch(WeightEntry.self, in: context) { put(.weightEntry, item.syncID, payload(item)) }
        for item in fetch(FoodRecipe.self, in: context) { put(.foodRecipe, item.syncID, payload(item)) }
        return out
    }

    static func payload(_ m: SymptomNote) -> JSON {
        ["text": m.text, "styleID": m.styleID, "fontID": m.fontID, "categoryID": m.categoryID, "createdAt": WireDate.string(m.createdAt),
         "careResponse": m.careResponse ?? NSNull(), "temperature": m.temperature ?? NSNull()]
    }

    static func payload(_ m: MedicalDocument) -> JSON {
        ["fileID": m.fileID.uuidString, "kindID": m.kindID, "sourceID": m.sourceID, "categoryID": m.categoryID, "title": m.title,
         "summary": m.summary, "extractedText": m.extractedText, "createdAt": WireDate.string(m.createdAt), "pageCount": m.pageCount,
         "isProcessing": m.isProcessing, "isAISummary": m.isAISummary, "resultsJSON": m.resultsJSON, "itemsJSON": m.itemsJSON]
            // The document's newer fields (report date, whose it is, copies, edited values).
            .merging(m.syncFields) { $1 }
    }

    static func payload(_ m: Medication) -> JSON {
        ["reminderID": m.reminderID.uuidString, "name": m.name, "formID": m.formID, "amount": m.amount, "unit": m.unit,
         "scheduleID": m.scheduleID, "weekdays": m.weekdays, "times": m.times, "foodID": m.foodID, "durationDays": m.durationDays,
         "remindersOn": m.remindersOn, "startDate": WireDate.string(m.startDate), "createdAt": WireDate.string(m.createdAt)]
            // Reminder slots, the daily limit, every-N-hours and archiving (MedicationSlots).
            .merging(m.syncExtras) { $1 }
    }

    static func payload(_ m: DoseLog) -> JSON {
        ["medication": m.medication?.syncID ?? NSNull(), "day": WireDate.string(m.day), "minute": m.minute,
         "takenAt": WireDate.optional(m.takenAt), "skipped": m.skipped]
            .merging(m.syncExtras) { $1 }
    }

    static func payload(_ m: PersonalGoal) -> JSON {
        ["areaID": m.areaID, "kindID": m.kindID, "text": m.text, "createdAt": WireDate.string(m.createdAt),
         "isFromCare": m.isFromCare, "reason": m.reason]
    }

    static func payload(_ m: GoalLog) -> JSON {
        ["goal": m.goal?.syncID ?? NSNull(), "day": WireDate.string(m.day), "value": m.value, "loggedAt": WireDate.string(m.loggedAt)]
    }

    static func payload(_ m: PersonalChallenge) -> JSON {
        ["reminderID": m.reminderID.uuidString, "kindID": m.kindID, "customTitle": m.customTitle, "goalDays": m.goalDays,
         "startDate": WireDate.string(m.startDate), "createdAt": WireDate.string(m.createdAt), "baseline": m.baseline, "target": m.target,
         "approachID": m.approachID, "reasons": m.reasons, "reminderMinute": m.reminderMinute, "goalReduction": m.goalReduction,
         "bonusDays": m.bonusDays, "streakBonus": m.streakBonus, "bonusRunStart": WireDate.optional(m.bonusRunStart),
         "usedRewardIDs": m.usedRewardIDs, "resultSeen": m.resultSeen, "abandoned": m.abandoned]
    }

    static func payload(_ m: ChallengeLog) -> JSON {
        ["challenge": m.challenge?.syncID ?? NSNull(), "date": WireDate.string(m.date), "kept": m.kept, "restored": m.restored]
    }

    static func payload(_ m: WorkoutPlan) -> JSON {
        ["createdAt": WireDate.string(m.createdAt), "startDate": WireDate.string(m.startDate), "answersJSON": m.answersJSON,
         "contentJSON": m.contentJSON]
    }

    static func payload(_ m: WorkoutLog) -> JSON {
        ["plan": m.plan?.syncID ?? NSNull(), "day": WireDate.string(m.day), "sessionID": m.sessionID, "ticked": m.ticked, "done": m.done]
    }

    static func payload(_ m: ScoreSnapshot) -> JSON {
        ["day": WireDate.string(m.day), "score": m.score, "helping": m.helping, "watch": m.watch, "connections": m.connections,
         "metrics": m.metrics, "labs": m.labs, "prescriptions": m.prescriptions, "symptoms": m.symptoms]
    }

    static func payload(_ m: CycleEntry) -> JSON {
        ["day": WireDate.string(m.day), "flowRaw": m.flowRaw, "symptomsRaw": m.symptomsRaw, "note": m.note]
    }

    static func payload(_ m: MensLog) -> JSON {
        ["day": WireDate.string(m.day), "kindRaw": m.kindRaw, "values": m.values, "note": m.note]
    }

    static func payload(_ m: MindLog) -> JSON {
        ["day": WireDate.string(m.day), "kindRaw": m.kindRaw, "values": m.values, "tags": m.tags, "note": m.note]
    }

    static func payload(_ m: FoodEntry) -> JSON {
        ["day": WireDate.string(m.day), "mealRaw": m.mealRaw, "name": m.name, "foodID": m.foodID, "grams": m.grams, "portion": m.portion,
         "calories": m.calories, "protein": m.protein, "carbs": m.carbs, "fat": m.fat, "fibre": m.fibre, "sugar": m.sugar,
         "sodium": m.sodium, "satFat": m.satFat, "sourceRaw": m.sourceRaw, "loggedAt": WireDate.string(m.loggedAt)]
    }

    static func payload(_ m: FoodRecipe) -> JSON {
        ["name": m.name, "ingredientsJSON": m.ingredientsJSON, "cookedGrams": m.cookedGrams, "servings": m.servings, "createdAt": WireDate.string(m.createdAt)]
    }

    static func payload(_ m: WeightEntry) -> JSON {
        ["day": WireDate.string(m.day), "kg": m.kg, "bodyFat": m.bodyFat ?? NSNull(), "waistCm": m.waistCm ?? NSNull(),
         "sourceRaw": m.sourceRaw, "externalID": m.externalID]
    }

    /// A short, stable digest of a payload: what the server has, compared with what's here.
    static func fingerprint(_ payload: JSON) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// One model as (kind, id, payload); nil for anything that doesn't sync.
    static func item(for model: any PersistentModel) -> Item? {
        func make(_ kind: SyncKind, _ id: String, _ payload: JSON) -> Item { Item(kind: kind, id: id, payload: payload) }
        switch model {
        case let m as SymptomNote: return make(.symptomNote, m.syncID, payload(m))
        case let m as MedicalDocument: return make(.medicalDocument, m.syncID, payload(m))
        case let m as Medication: return make(.medication, m.syncID, payload(m))
        case let m as DoseLog: return make(.doseLog, m.syncID, payload(m))
        case let m as PersonalGoal: return make(.personalGoal, m.syncID, payload(m))
        case let m as GoalLog: return make(.goalLog, m.syncID, payload(m))
        case let m as PersonalChallenge: return make(.personalChallenge, m.syncID, payload(m))
        case let m as ChallengeLog: return make(.challengeLog, m.syncID, payload(m))
        case let m as WorkoutPlan: return make(.workoutPlan, m.syncID, payload(m))
        case let m as WorkoutLog: return make(.workoutLog, m.syncID, payload(m))
        case let m as ScoreSnapshot: return make(.scoreSnapshot, m.syncID, payload(m))
        case let m as CycleEntry: return make(.cycleEntry, m.syncID, payload(m))
        case let m as MensLog: return make(.mensLog, m.syncID, payload(m))
        case let m as MindLog: return make(.mindLog, m.syncID, payload(m))
        case let m as FoodEntry: return make(.foodEntry, m.syncID, payload(m))
        case let m as WeightEntry: return make(.weightEntry, m.syncID, payload(m))
        case let m as FoodRecipe: return make(.foodRecipe, m.syncID, payload(m))
        default: return nil
        }
    }

    /// The "kind/id" keys of what deleting `model` takes with it (its logs, by the cascade rule).
    static func cascade(of model: any PersistentModel) -> [String] {
        switch model {
        case let m as Medication: return m.logs.map { "\(SyncKind.doseLog.rawValue)/\($0.syncID)" }
        case let m as PersonalGoal: return m.logs.map { "\(SyncKind.goalLog.rawValue)/\($0.syncID)" }
        case let m as PersonalChallenge: return m.logs.map { "\(SyncKind.challengeLog.rawValue)/\($0.syncID)" }
        case let m as WorkoutPlan: return m.logs.map { "\(SyncKind.workoutLog.rawValue)/\($0.syncID)" }
        default: return []
        }
    }

    /// The record stored here as "kind/id", read fresh (nil when it isn't here).
    static func item(_ kind: SyncKind, _ id: String, in context: ModelContext) -> Item? {
        let model: (any PersistentModel)? = switch kind {
        case .symptomNote: find(SymptomNote.self, id, in: context)
        case .medicalDocument: find(MedicalDocument.self, id, in: context)
        case .medication: find(Medication.self, id, in: context)
        case .doseLog: find(DoseLog.self, id, in: context)
        case .personalGoal: find(PersonalGoal.self, id, in: context)
        case .goalLog: find(GoalLog.self, id, in: context)
        case .personalChallenge: find(PersonalChallenge.self, id, in: context)
        case .challengeLog: find(ChallengeLog.self, id, in: context)
        case .workoutPlan: find(WorkoutPlan.self, id, in: context)
        case .workoutLog: find(WorkoutLog.self, id, in: context)
        case .scoreSnapshot: find(ScoreSnapshot.self, id, in: context)
        case .cycleEntry: find(CycleEntry.self, id, in: context)
        case .mensLog: find(MensLog.self, id, in: context)
        case .mindLog: find(MindLog.self, id, in: context)
        case .foodEntry: find(FoodEntry.self, id, in: context)
        case .weightEntry: find(WeightEntry.self, id, in: context)
        case .foodRecipe: find(FoodRecipe.self, id, in: context)
        case .profile, .setting: nil
        }
        return model.flatMap(item(for:))
    }

    // MARK: In

    /// Creates, updates or deletes the local copy of one server record. Returns the
    /// payload as this device now encodes it (nil when it's gone), so the caller
    /// knows what the server has without sending it back.
    @MainActor
    @discardableResult
    static func apply(kind: SyncKind, id: String, payload raw: JSON?, in context: ModelContext) -> JSON? {
        guard let raw else {
            delete(kind: kind, id: id, in: context)
            return nil
        }
        // Day stamps from an older app (local midnight) become day keys on arrival (see `Day`).
        let p = Payload(raw: Day.normalize(record: raw, kind: kind.rawValue))
        switch kind {
        case .symptomNote:
            let m = find(SymptomNote.self, id, in: context) ?? insert(SymptomNote(text: "", styleID: 0, font: .handwritten, category: .general), id, context)
            m.text = p.string("text", m.text)
            m.styleID = p.int("styleID", m.styleID)
            m.fontID = p.string("fontID", m.fontID)
            m.categoryID = p.string("categoryID", m.categoryID)
            m.createdAt = p.date("createdAt", m.createdAt)
            m.careResponse = p.optionalString("careResponse", m.careResponse)
            m.temperature = p.optionalDouble("temperature", m.temperature)
            return payload(m)
        case .medicalDocument:
            let m = find(MedicalDocument.self, id, in: context) ?? insert(MedicalDocument(kind: .labReport, source: .scan, pageCount: 0), id, context)
            m.fileID = UUID(uuidString: p.string("fileID", "")) ?? m.fileID
            m.kindID = p.string("kindID", m.kindID)
            m.sourceID = p.string("sourceID", m.sourceID)
            m.categoryID = p.string("categoryID", m.categoryID)
            m.title = p.string("title", m.title)
            m.summary = p.string("summary", m.summary)
            m.extractedText = p.string("extractedText", m.extractedText)
            m.createdAt = p.date("createdAt", m.createdAt)
            m.pageCount = p.int("pageCount", m.pageCount)
            m.isProcessing = p.bool("isProcessing", m.isProcessing)
            m.isAISummary = p.bool("isAISummary", m.isAISummary)
            m.resultsJSON = p.string("resultsJSON", m.resultsJSON)
            m.itemsJSON = p.string("itemsJSON", m.itemsJSON)
            m.applySyncFields(p.raw)
            return payload(m)
        case .medication:
            let m = find(Medication.self, id, in: context) ?? insert(Medication(draft: MedicationDraft()), id, context)
            m.reminderID = UUID(uuidString: p.string("reminderID", "")) ?? m.reminderID
            m.name = p.string("name", m.name)
            m.formID = p.string("formID", m.formID)
            m.amount = p.double("amount", m.amount)
            m.unit = p.string("unit", m.unit)
            m.scheduleID = p.string("scheduleID", m.scheduleID)
            m.weekdays = p.ints("weekdays", m.weekdays)
            m.times = p.ints("times", m.times)
            m.foodID = p.string("foodID", m.foodID)
            m.durationDays = p.int("durationDays", m.durationDays)
            m.remindersOn = p.bool("remindersOn", m.remindersOn)
            m.startDate = p.date("startDate", m.startDate)
            m.createdAt = p.date("createdAt", m.createdAt)
            m.applySyncExtras(p)
            return payload(m)
        case .doseLog:
            let m = find(DoseLog.self, id, in: context) ?? insert(DoseLog(day: .now, minute: 0, takenAt: nil, skipped: false), id, context)
            m.day = p.date("day", m.day)
            m.minute = p.int("minute", m.minute)
            m.takenAt = p.optionalDate("takenAt", m.takenAt)
            m.skipped = p.bool("skipped", m.skipped)
            m.medication = p.parent("medication").flatMap { find(Medication.self, $0, in: context) }
            m.applySyncExtras(p)
            return payload(m)
        case .personalGoal:
            let m = find(PersonalGoal.self, id, in: context) ?? insert(PersonalGoal(area: .sleep, kind: .goal, text: "", isFromCare: false), id, context)
            m.areaID = p.string("areaID", m.areaID)
            m.kindID = p.string("kindID", m.kindID)
            m.text = p.string("text", m.text)
            m.createdAt = p.date("createdAt", m.createdAt)
            m.isFromCare = p.bool("isFromCare", m.isFromCare)
            m.reason = p.string("reason", m.reason)
            return payload(m)
        case .goalLog:
            let m = find(GoalLog.self, id, in: context) ?? insert(GoalLog(day: .now, value: 0), id, context)
            m.day = p.date("day", m.day)
            m.value = p.double("value", m.value)
            m.loggedAt = p.date("loggedAt", m.loggedAt)
            m.goal = p.parent("goal").flatMap { find(PersonalGoal.self, $0, in: context) }
            return payload(m)
        case .personalChallenge:
            let m = find(PersonalChallenge.self, id, in: context) ?? insert(PersonalChallenge(draft: ChallengeDraft(kind: .custom)), id, context)
            m.reminderID = UUID(uuidString: p.string("reminderID", "")) ?? m.reminderID
            m.kindID = p.string("kindID", m.kindID)
            m.customTitle = p.string("customTitle", m.customTitle)
            m.goalDays = p.int("goalDays", m.goalDays)
            m.startDate = p.date("startDate", m.startDate)
            m.createdAt = p.date("createdAt", m.createdAt)
            m.baseline = p.double("baseline", m.baseline)
            m.target = p.double("target", m.target)
            m.approachID = p.string("approachID", m.approachID)
            m.reasons = p.strings("reasons", m.reasons)
            m.reminderMinute = p.int("reminderMinute", m.reminderMinute)
            m.goalReduction = p.int("goalReduction", m.goalReduction)
            m.bonusDays = p.int("bonusDays", m.bonusDays)
            m.streakBonus = p.int("streakBonus", m.streakBonus)
            m.bonusRunStart = p.optionalDate("bonusRunStart", m.bonusRunStart)
            m.usedRewardIDs = p.strings("usedRewardIDs", m.usedRewardIDs)
            m.resultSeen = p.bool("resultSeen", m.resultSeen)
            m.abandoned = p.bool("abandoned", m.abandoned)
            return payload(m)
        case .challengeLog:
            let m = find(ChallengeLog.self, id, in: context) ?? insert(ChallengeLog(date: .now, kept: false), id, context)
            m.date = p.date("date", m.date)
            m.kept = p.bool("kept", m.kept)
            m.restored = p.bool("restored", m.restored)
            m.challenge = p.parent("challenge").flatMap { find(PersonalChallenge.self, $0, in: context) }
            return payload(m)
        case .workoutPlan:
            let m = find(WorkoutPlan.self, id, in: context) ?? insert(WorkoutPlan(answers: WorkoutAnswers(), content: PlanContent()), id, context)
            m.createdAt = p.date("createdAt", m.createdAt)
            m.startDate = p.date("startDate", m.startDate)
            m.answersJSON = p.string("answersJSON", m.answersJSON)
            m.contentJSON = p.string("contentJSON", m.contentJSON)
            return payload(m)
        case .workoutLog:
            let m = find(WorkoutLog.self, id, in: context) ?? insert(WorkoutLog(day: .now, sessionID: ""), id, context)
            m.day = p.date("day", m.day)
            m.sessionID = p.string("sessionID", m.sessionID)
            m.ticked = p.strings("ticked", m.ticked)
            m.done = p.bool("done", m.done)
            m.plan = p.parent("plan").flatMap { find(WorkoutPlan.self, $0, in: context) }
            return payload(m)
        case .scoreSnapshot:
            let m = find(ScoreSnapshot.self, id, in: context) ?? insert(ScoreSnapshot(day: .now), id, context)
            m.day = p.date("day", m.day)
            m.score = p.int("score", m.score)
            m.helping = p.int("helping", m.helping)
            m.watch = p.int("watch", m.watch)
            m.connections = p.int("connections", m.connections)
            m.metrics = p.double("metrics", m.metrics)
            m.labs = p.double("labs", m.labs)
            m.prescriptions = p.double("prescriptions", m.prescriptions)
            m.symptoms = p.double("symptoms", m.symptoms)
            return payload(m)
        case .cycleEntry:
            let m = find(CycleEntry.self, id, in: context) ?? insert(CycleEntry(day: .now, flow: .dry, symptoms: []), id, context)
            m.day = p.date("day", m.day)
            m.flowRaw = p.string("flowRaw", m.flowRaw)
            m.symptomsRaw = p.strings("symptomsRaw", m.symptomsRaw)
            m.note = p.string("note", m.note)
            return payload(m)
        case .mensLog:
            let m = find(MensLog.self, id, in: context) ?? insert(MensLog(kind: .bloodPressure, values: []), id, context)
            m.day = p.date("day", m.day)
            m.kindRaw = p.string("kindRaw", m.kindRaw)
            m.values = p.doubles("values", m.values)
            m.note = p.string("note", m.note)
            return payload(m)
        case .mindLog:
            let m = find(MindLog.self, id, in: context) ?? insert(MindLog(kind: .mood), id, context)
            m.day = p.date("day", m.day)
            m.kindRaw = p.string("kindRaw", m.kindRaw)
            m.values = p.doubles("values", m.values)
            m.tags = p.strings("tags", m.tags)
            m.note = p.string("note", m.note)
            return payload(m)
        case .foodEntry:
            let m = find(FoodEntry.self, id, in: context) ?? insert(FoodEntry(day: .now, meal: .snacks, name: "", nutrients: .zero, source: .quick), id, context)
            m.day = p.date("day", m.day)
            m.mealRaw = p.string("mealRaw", m.mealRaw)
            m.name = p.string("name", m.name)
            m.foodID = p.string("foodID", m.foodID)
            m.grams = p.double("grams", m.grams)
            m.portion = p.string("portion", m.portion)
            m.calories = p.double("calories", m.calories)
            m.protein = p.double("protein", m.protein)
            m.carbs = p.double("carbs", m.carbs)
            m.fat = p.double("fat", m.fat)
            m.fibre = p.double("fibre", m.fibre)
            m.sugar = p.double("sugar", m.sugar)
            m.sodium = p.double("sodium", m.sodium)
            m.satFat = p.double("satFat", m.satFat)
            m.sourceRaw = p.string("sourceRaw", m.sourceRaw)
            m.loggedAt = p.date("loggedAt", m.loggedAt)
            return payload(m)
        case .weightEntry:
            let m = find(WeightEntry.self, id, in: context) ?? insert(WeightEntry(day: .now, kg: 0), id, context)
            m.day = p.date("day", m.day)
            m.kg = p.double("kg", m.kg)
            m.bodyFat = p.optionalDouble("bodyFat", m.bodyFat)
            m.waistCm = p.optionalDouble("waistCm", m.waistCm)
            m.sourceRaw = p.string("sourceRaw", m.sourceRaw)
            m.externalID = p.string("externalID", m.externalID)
            return payload(m)
        case .foodRecipe:
            let m = find(FoodRecipe.self, id, in: context) ?? insert(FoodRecipe(name: "", ingredients: [], cookedGrams: 0, servings: 1), id, context)
            m.name = p.string("name", m.name)
            m.ingredientsJSON = p.string("ingredientsJSON", m.ingredientsJSON)
            m.cookedGrams = p.double("cookedGrams", m.cookedGrams)
            m.servings = p.int("servings", m.servings)
            m.createdAt = p.date("createdAt", m.createdAt)
            return payload(m)
        case .profile, .setting:
            return nil
        }
    }

    /// Removes every synced item (signing out, or a first pull into a fresh account).
    @MainActor
    static func deleteAll(in context: ModelContext) {
        for item in fetch(DoseLog.self, in: context) { context.delete(item) }
        for item in fetch(GoalLog.self, in: context) { context.delete(item) }
        for item in fetch(ChallengeLog.self, in: context) { context.delete(item) }
        for item in fetch(WorkoutLog.self, in: context) { context.delete(item) }
        for item in fetch(SymptomNote.self, in: context) { context.delete(item) }
        for item in fetch(MedicalDocument.self, in: context) {
            DocumentStore.delete(item.fileID)
            context.delete(item)
        }
        for item in fetch(Medication.self, in: context) { context.delete(item) }
        for item in fetch(PersonalGoal.self, in: context) { context.delete(item) }
        for item in fetch(PersonalChallenge.self, in: context) { context.delete(item) }
        for item in fetch(WorkoutPlan.self, in: context) { context.delete(item) }
        for item in fetch(ScoreSnapshot.self, in: context) { context.delete(item) }
        for item in fetch(CycleEntry.self, in: context) { context.delete(item) }
        for item in fetch(MensLog.self, in: context) { context.delete(item) }
        for item in fetch(MindLog.self, in: context) { context.delete(item) }
        for item in fetch(FoodEntry.self, in: context) { context.delete(item) }
        for item in fetch(WeightEntry.self, in: context) { context.delete(item) }
        for item in fetch(FoodRecipe.self, in: context) { context.delete(item) }
        try? context.save()
    }

    @MainActor
    private static func delete(kind: SyncKind, id: String, in context: ModelContext) {
        switch kind {
        case .symptomNote: find(SymptomNote.self, id, in: context).map(context.delete)
        case .medicalDocument:
            if let document = find(MedicalDocument.self, id, in: context) {
                DocumentStore.delete(document.fileID)
                context.delete(document)
            }
        case .medication: find(Medication.self, id, in: context).map(context.delete)
        case .doseLog: find(DoseLog.self, id, in: context).map(context.delete)
        case .personalGoal: find(PersonalGoal.self, id, in: context).map(context.delete)
        case .goalLog: find(GoalLog.self, id, in: context).map(context.delete)
        case .personalChallenge: find(PersonalChallenge.self, id, in: context).map(context.delete)
        case .challengeLog: find(ChallengeLog.self, id, in: context).map(context.delete)
        case .workoutPlan: find(WorkoutPlan.self, id, in: context).map(context.delete)
        case .workoutLog: find(WorkoutLog.self, id, in: context).map(context.delete)
        case .scoreSnapshot: find(ScoreSnapshot.self, id, in: context).map(context.delete)
        case .cycleEntry: find(CycleEntry.self, id, in: context).map(context.delete)
        case .mensLog: find(MensLog.self, id, in: context).map(context.delete)
        case .mindLog: find(MindLog.self, id, in: context).map(context.delete)
        case .foodEntry: find(FoodEntry.self, id, in: context).map(context.delete)
        case .weightEntry: find(WeightEntry.self, id, in: context).map(context.delete)
        case .foodRecipe: find(FoodRecipe.self, id, in: context).map(context.delete)
        case .profile, .setting: break
        }
    }

    // MARK: Helpers

    private static func fetch<T: PersistentModel>(_ type: T.Type, in context: ModelContext) -> [T] {
        (try? context.fetch(FetchDescriptor<T>())) ?? []
    }

    private static func insert<T: PersistentModel>(_ model: T, _ id: String, _ context: ModelContext) -> T where T: SyncIdentified {
        model.syncID = id
        context.insert(model)
        return model
    }

    private static func find<T: PersistentModel & SyncIdentified>(_ type: T.Type, _ id: String, in context: ModelContext) -> T? {
        var descriptor = FetchDescriptor<T>(predicate: T.matching(id))
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first
    }
}

/// A model with a `syncID`, and a predicate to look one up by it.
protocol SyncIdentified: AnyObject {
    var syncID: String { get set }
    static func matching(_ id: String) -> Predicate<Self>
}

extension SymptomNote: SyncIdentified { static func matching(_ id: String) -> Predicate<SymptomNote> { #Predicate { $0.syncID == id } } }
extension MedicalDocument: SyncIdentified { static func matching(_ id: String) -> Predicate<MedicalDocument> { #Predicate { $0.syncID == id } } }
extension Medication: SyncIdentified { static func matching(_ id: String) -> Predicate<Medication> { #Predicate { $0.syncID == id } } }
extension DoseLog: SyncIdentified { static func matching(_ id: String) -> Predicate<DoseLog> { #Predicate { $0.syncID == id } } }
extension PersonalGoal: SyncIdentified { static func matching(_ id: String) -> Predicate<PersonalGoal> { #Predicate { $0.syncID == id } } }
extension GoalLog: SyncIdentified { static func matching(_ id: String) -> Predicate<GoalLog> { #Predicate { $0.syncID == id } } }
extension PersonalChallenge: SyncIdentified { static func matching(_ id: String) -> Predicate<PersonalChallenge> { #Predicate { $0.syncID == id } } }
extension ChallengeLog: SyncIdentified { static func matching(_ id: String) -> Predicate<ChallengeLog> { #Predicate { $0.syncID == id } } }
extension WorkoutPlan: SyncIdentified { static func matching(_ id: String) -> Predicate<WorkoutPlan> { #Predicate { $0.syncID == id } } }
extension WorkoutLog: SyncIdentified { static func matching(_ id: String) -> Predicate<WorkoutLog> { #Predicate { $0.syncID == id } } }
extension ScoreSnapshot: SyncIdentified { static func matching(_ id: String) -> Predicate<ScoreSnapshot> { #Predicate { $0.syncID == id } } }
extension CycleEntry: SyncIdentified { static func matching(_ id: String) -> Predicate<CycleEntry> { #Predicate { $0.syncID == id } } }
extension MensLog: SyncIdentified { static func matching(_ id: String) -> Predicate<MensLog> { #Predicate { $0.syncID == id } } }
extension MindLog: SyncIdentified { static func matching(_ id: String) -> Predicate<MindLog> { #Predicate { $0.syncID == id } } }
extension FoodEntry: SyncIdentified { static func matching(_ id: String) -> Predicate<FoodEntry> { #Predicate { $0.syncID == id } } }
extension WeightEntry: SyncIdentified { static func matching(_ id: String) -> Predicate<WeightEntry> { #Predicate { $0.syncID == id } } }
extension FoodRecipe: SyncIdentified { static func matching(_ id: String) -> Predicate<FoodRecipe> { #Predicate { $0.syncID == id } } }
