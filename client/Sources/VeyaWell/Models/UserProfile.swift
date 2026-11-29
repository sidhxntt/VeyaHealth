import Foundation

// The health details in Edit profile. Every answer is optional: nil means "not
// answered yet", and an empty set means "none of these". They feed the workout
// planner, goal, check and challenge suggestions, and Care+.
// See DESIGN.md › Profile & Settings.

enum BiologicalSex: String, Codable, CaseIterable, Identifiable, Sendable {
    case male, female, unsaid
    var id: Self { self }
    var title: String {
        switch self {
        case .male: "Male"
        case .female: "Female"
        case .unsaid: "Prefer not to say"
        }
    }
}

enum HealthCondition: String, Codable, CaseIterable, Identifiable, Sendable {
    case diabetes, prediabetes, highBloodPressure, highCholesterol, thyroid, asthma, heartCondition, pcos, migraine, arthritis, anxiety, depression
    var id: Self { self }
    var title: String {
        switch self {
        case .diabetes: "Diabetes"
        case .prediabetes: "Prediabetes"
        case .highBloodPressure: "High blood pressure"
        case .highCholesterol: "High cholesterol"
        case .thyroid: "Thyroid"
        case .asthma: "Asthma"
        case .heartCondition: "Heart condition"
        case .pcos: "PCOS"
        case .migraine: "Migraine"
        case .arthritis: "Arthritis"
        case .anxiety: "Anxiety"
        case .depression: "Depression"
        }
    }
}

enum Injury: String, Codable, CaseIterable, Identifiable, Sendable {
    case lowerBack, knees, shoulders, wrists, ankles, neck, recentSurgery
    var id: Self { self }
    var title: String {
        switch self {
        case .lowerBack: "Lower back"
        case .knees: "Knees"
        case .shoulders: "Shoulders"
        case .wrists: "Wrists"
        case .ankles: "Ankles"
        case .neck: "Neck"
        case .recentSurgery: "Recent surgery"
        }
    }

    /// What the workout planner steers around.
    var limit: BodyLimit? {
        switch self {
        case .lowerBack: .back
        case .knees: .knees
        case .shoulders, .neck: .shoulders
        case .wrists: .wrists
        case .ankles: .ankles
        case .recentSurgery: nil
        }
    }
}

enum WomensHealth: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, pregnant, trying, postpartum
    var id: Self { self }
    var title: String {
        switch self {
        case .none: "None of these"
        case .pregnant: "Pregnant"
        case .trying: "Trying to conceive"
        case .postpartum: "Had a baby this year"
        }
    }
}

enum ActivityLevel: String, Codable, CaseIterable, Identifiable, Sendable {
    case sitting, light, active, veryActive
    var id: Self { self }
    var title: String {
        switch self {
        case .sitting: "Mostly sitting"
        case .light: "Lightly active"
        case .active: "Active"
        case .veryActive: "Very active"
        }
    }
    var detail: String {
        switch self {
        case .sitting: "Little exercise, most of the day seated"
        case .light: "Walks or light exercise now and then"
        case .active: "Exercise 2 to 3 times a week"
        case .veryActive: "Exercise 4 or more times a week"
        }
    }
    /// Where the workout form starts.
    var trainingLevel: TrainingLevel {
        switch self {
        case .sitting: .new
        case .light, .active: .some
        case .veryActive: .regular
        }
    }
}

enum WorkType: String, Codable, CaseIterable, Identifiable, Sendable {
    case desk, onFeet, physical
    var id: Self { self }
    var title: String {
        switch self {
        case .desk: "Desk job"
        case .onFeet: "On my feet"
        case .physical: "Physical work"
        }
    }
}

enum Diet: String, Codable, CaseIterable, Identifiable, Sendable {
    case vegetarian, eggetarian, nonVeg, vegan, jain
    var id: Self { self }
    var title: String {
        switch self {
        case .vegetarian: "Vegetarian"
        case .eggetarian: "Eggetarian"
        case .nonVeg: "Non-veg"
        case .vegan: "Vegan"
        case .jain: "Jain"
        }
    }
}

enum Smoking: String, Codable, CaseIterable, Identifiable, Sendable {
    case never, quit, sometimes, yes
    var id: Self { self }
    var title: String {
        switch self {
        case .never: "Never"
        case .quit: "Quit"
        case .sometimes: "Sometimes"
        case .yes: "I smoke"
        }
    }
    /// Smokes now, even if only sometimes: what the risk checks go by.
    var smokesNow: Bool { self == .yes || self == .sometimes }
}

enum Alcohol: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, sometimes, often
    var id: Self { self }
    var title: String {
        switch self {
        case .none: "None"
        case .sometimes: "Sometimes"
        case .often: "Most weeks"
        }
    }
}

enum FamilyCondition: String, Codable, CaseIterable, Identifiable, Sendable {
    case diabetes, heartDisease, highBloodPressure, stroke, cancer
    var id: Self { self }
    var title: String {
        switch self {
        case .diabetes: "Diabetes"
        case .heartDisease: "Heart disease"
        case .highBloodPressure: "High blood pressure"
        case .stroke: "Stroke"
        case .cancer: "Cancer"
        }
    }
}

enum HealthFocus: String, Codable, CaseIterable, Identifiable, Sendable {
    case loseWeight, getStronger, manageCondition, sleepBetter, lessStress, moreEnergy
    var id: Self { self }
    var title: String {
        switch self {
        case .loseWeight: "Lose weight"
        case .getStronger: "Get stronger"
        case .manageCondition: "Manage a condition"
        case .sleepBetter: "Sleep better"
        case .lessStress: "Less stress"
        case .moreEnergy: "More energy"
        }
    }
    var symbol: String {
        switch self {
        case .loseWeight: "scalemass.fill"
        case .getStronger: "dumbbell.fill"
        case .manageCondition: "cross.case.fill"
        case .sleepBetter: "moon.zzz.fill"
        case .lessStress: "wind"
        case .moreEnergy: "bolt.fill"
        }
    }
}

/// The answers in Edit profile beyond name, memoji, birthday, height, weight and
/// blood group (those keep their own `ProfileKeys`). Saved as JSON under `key`.
struct HealthDetails: Codable, Equatable, Sendable {
    var sex: BiologicalSex?
    var waistCm: Int?
    var conditions: Set<HealthCondition>?
    var otherConditions: [String]?
    var injuries: Set<Injury>?
    /// Your own words for anything not in a list ("Tennis elbow", "Keto").
    var otherInjuries: [String]?
    var medicineAllergies: [String]?
    var otherAllergies: [String]?
    var womensHealth: WomensHealth?
    var activity: ActivityLevel?
    var work: WorkType?
    var otherWork: String?
    var diet: Diet?
    var otherDiet: String?
    var smoking: Smoking?
    var alcohol: Alcohol?
    /// Minutes after midnight.
    var bedtime: Int?
    var wakeTime: Int?
    var family: Set<FamilyCondition>?
    var otherFamily: [String]?
    /// Up to two, in the order picked (with `otherFocus`).
    var focus: [HealthFocus]?
    var otherFocus: [String]?
    // Women's health (see WomensHealth.swift).
    /// Women's health on or off; nil follows sex at birth (on for Female).
    var womensHealthOn: Bool?
    var lifeStage: LifeStage?
    var dueDate: Date?
    var babyBorn: Date?
    var contraception: Contraception?
    /// Screening id → when it was last done.
    var screenings: [String: Date]?
    /// Pregnancy visits ticked off.
    var visitsDone: [String]?
    /// Cycle details go into the doctor PDF only when this is on.
    var cycleInReports: Bool?
    // Men's health (see MensHealth.swift).
    /// Men-friendly on or off; nil follows sex at birth (on for Male).
    var mensHealthOn: Bool?
    /// A father or brother had prostate cancer: the PSA talk starts at 45.
    var prostateFamily: Bool?
    /// Men's logs (blood pressure, waist, mood, prostate) go into doctor PDFs.
    var mensInReports: Bool?
    /// Mindfulness check-in scores go into doctor PDFs.
    var mindInReports: Bool?
    // My Fitness (see Fitness.swift).
    /// My Fitness on or off; off unless turned on (onboarding, Profile).
    var fitnessOn: Bool?
    var fitnessGoal: FitnessGoal?
    var goalWeightKg: Double?
    /// Kilos a week to change (negative to lose); nil follows the goal.
    var weeklyPaceKg: Double?
    /// Your own daily targets instead of the worked-out ones.
    var calorieTarget: Int?
    var proteinTarget: Int?
    /// Food shows without calorie numbers.
    var hideCalories: Bool?

    var doctorName: String?
    var doctorPhone: String?
    var emergencyName: String?
    var emergencyPhone: String?

    static let key = "profile.details"

    static func decode(_ json: String) -> HealthDetails {
        guard let data = json.data(using: .utf8), let details = try? JSONDecoder().decode(HealthDetails.self, from: data) else { return HealthDetails() }
        return details
    }

    var json: String {
        guard let data = try? JSONEncoder().encode(self) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Everything in the profile, read from `UserDefaults`, with what's worked out
/// from it (age, BMI) and a short summary for Care+.
struct UserProfile: Sendable {
    var name: String
    var birthday: Date?
    var heightCm: Int?
    var weightKg: Double?
    var bloodGroup: String?
    var details: HealthDetails

    static var current: UserProfile {
        let defaults = UserDefaults.standard
        let birthday = defaults.double(forKey: ProfileKeys.birthday)
        let height = defaults.integer(forKey: ProfileKeys.heightCm)
        let weight = defaults.double(forKey: ProfileKeys.weightKg)
        let blood = defaults.string(forKey: ProfileKeys.bloodGroup) ?? ""
        return UserProfile(
            name: defaults.string(forKey: ProfileKeys.name) ?? "",
            birthday: birthday > 0 ? Date(timeIntervalSince1970: birthday) : nil,
            heightCm: height > 0 ? height : nil,
            weightKg: weight > 0 ? weight : nil,
            bloodGroup: blood.isEmpty ? nil : blood,
            details: resolvedDetails(defaults.string(forKey: HealthDetails.key) ?? "", gender: defaults.string(forKey: ProfileKeys.gender) ?? "male")
        )
    }

    /// The saved details, with sex at birth taken from the memoji until it's set:
    /// they're one choice in Edit profile.
    static func resolvedDetails(_ json: String, gender: String) -> HealthDetails {
        var details = HealthDetails.decode(json)
        if details.sex == nil { details.sex = BiologicalSex(rawValue: gender) ?? .male }
        return details
    }

    var age: Int? {
        guard let birthday else { return nil }
        return Calendar.current.dateComponents([.year], from: birthday, to: .now).year
    }

    var bmi: Double? {
        guard let heightCm, let weightKg else { return nil }
        let metres = Double(heightCm) / 100
        return weightKg / (metres * metres)
    }

    /// Asian-Indian cut-offs (healthy 18.5 to 22.9), which the app uses because
    /// risk starts lower than the WHO's general 25.
    static func band(bmi: Double) -> String {
        switch bmi {
        case ..<18.5: "underweight"
        case ..<23: "healthy"
        case ..<25: "overweight"
        default: "obese range"
        }
    }

    /// Waist at or above 90 cm (men) or 80 cm (women) is a heart-risk sign.
    var waistHigh: Bool {
        guard let waist = details.waistCm else { return false }
        return waist >= (details.sex == .female ? 80 : 90)
    }

    func has(_ condition: HealthCondition) -> Bool { details.conditions?.contains(condition) ?? false }
    func runs(_ condition: FamilyCondition) -> Bool { details.family?.contains(condition) ?? false }
    func focuses(_ focus: HealthFocus) -> Bool { details.focus?.contains(focus) ?? false }

    /// Women's health is on: by default for Female, or turned on by anyone.
    var womensHealthEnabled: Bool { details.womensHealthOn ?? (details.sex == .female) }

    /// Men's health is on: by default for Male, or turned on by anyone.
    var mensHealthEnabled: Bool { details.mensHealthOn ?? (details.sex == .male) }

    /// My Fitness is on: only when turned on.
    var fitnessEnabled: Bool { details.fitnessOn ?? false }

    /// The life stage, from the new answer or the older pregnancy question.
    var stage: LifeStage? {
        guard womensHealthEnabled else { return nil }
        if let stage = details.lifeStage { return stage }
        switch details.womensHealth ?? WomensHealth.none {
        case .pregnant: return .pregnant
        case .trying: return .trying
        case .postpartum: return .postpartum
        default: return nil
        }
    }

    var isPregnant: Bool { stage == .pregnant }
    var isPostpartum: Bool { stage == .postpartum }

    /// Weeks since the baby was born.
    var weeksPostpartum: Int? {
        guard isPostpartum, let born = details.babyBorn else { return nil }
        return (Calendar.current.dateComponents([.day], from: born, to: .now).day ?? 0) / 7
    }

    static func clock(_ minutes: Int) -> String {
        let date = Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    /// Hours between bedtime and waking.
    var sleepWindow: Double? {
        guard let bed = details.bedtime, let wake = details.wakeTime else { return nil }
        let minutes = (wake - bed + 1440) % 1440
        return Double(minutes) / 60
    }

    // MARK: Completeness

    /// The answers that tailor the app, and whether each is in.
    var checklist: [(title: String, done: Bool)] {
        let d = details
        return [
            ("Sex at birth", d.sex != nil),
            ("Date of birth", birthday != nil),
            ("Height", heightCm != nil),
            ("Weight", weightKg != nil),
            ("Conditions", d.conditions != nil || !(d.otherConditions ?? []).isEmpty),
            ("Injuries", d.injuries != nil || !(d.otherInjuries ?? []).isEmpty),
            ("Allergies", d.medicineAllergies != nil || d.otherAllergies != nil),
            ("Family history", d.family != nil || !(d.otherFamily ?? []).isEmpty),
            ("Main focus", !(d.focus ?? []).isEmpty || !(d.otherFocus ?? []).isEmpty),
            ("Activity", d.activity != nil),
            ("Diet", d.diet != nil || d.otherDiet != nil),
            ("Smoking and alcohol", d.smoking != nil && d.alcohol != nil),
            ("Sleep times", d.bedtime != nil && d.wakeTime != nil),
        ]
    }

    var answered: Int { checklist.filter(\.done).count }
    var completeness: Double { Double(answered) / Double(max(checklist.count, 1)) }

    // MARK: Care+

    /// The person in a few lines, for Care+ to read first; nil when nothing's set.
    var careText: String? {
        let d = details
        var parts: [String] = []
        var basics: [String] = []
        if let age { basics.append("\(age) years old") }
        if let sex = d.sex, sex != .unsaid { basics.append(sex.title.lowercased()) }
        if let heightCm { basics.append("\(heightCm) cm") }
        if let weightKg { basics.append("\(weightKg.formatted(.number.precision(.fractionLength(0...1)))) kg") }
        if let bmi { basics.append("BMI \(bmi.formatted(.number.precision(.fractionLength(1)))), \(Self.band(bmi: bmi)) by Asian-Indian cut-offs") }
        if let waist = d.waistCm { basics.append("waist \(waist) cm\(waistHigh ? " (above the heart-risk line)" : "")") }
        if let bloodGroup { basics.append("blood group \(bloodGroup)") }
        if !basics.isEmpty { parts.append(basics.joined(separator: ", ")) }

        let conditions = (d.conditions ?? []).map(\.title) + (d.otherConditions ?? [])
        if !conditions.isEmpty { parts.append("Conditions: " + conditions.sorted().joined(separator: ", ")) } else if d.conditions != nil { parts.append("No known conditions") }
        let injuries = (d.injuries ?? []).map(\.title).sorted() + (d.otherInjuries ?? [])
        if !injuries.isEmpty { parts.append("Injuries or limits: " + injuries.joined(separator: ", ")) }
        let allergies = (d.medicineAllergies ?? []).map { "\($0) (medicine)" } + (d.otherAllergies ?? [])
        if !allergies.isEmpty { parts.append("Allergies: " + allergies.joined(separator: ", ")) } else if d.medicineAllergies != nil { parts.append("No known medicine allergies") }
        if let stage {
            var line = "Life stage: \(stage.title.lowercased())"
            if stage == .pregnant, let due = d.dueDate, let progress = PregnancyGuide.progress(due: due) {
                line += ", \(progress.week) weeks (due \(due.formatted(.dateTime.day().month(.abbreviated))))"
            }
            if let weeks = weeksPostpartum { line += ", baby born \(weeks) weeks ago" }
            if let contraception = d.contraception, contraception != .nothing { line += ", contraception: \(contraception.title.lowercased())" }
            parts.append(line)
            if stage.tracksCycle, let cycle = UserDefaults.standard.string(forKey: "cycle.summary"), !cycle.isEmpty {
                parts.append(cycle)
            }
        }
        if let mind = UserDefaults.standard.string(forKey: "mind.summary"), !mind.isEmpty {
            parts.append("Mind: " + mind)
        }
        if mensHealthEnabled {
            var line = "Men's health on"
            if d.prostateFamily == true { line += ", father or brother had prostate cancer" }
            if let mens = UserDefaults.standard.string(forKey: "mens.summary"), !mens.isEmpty { line += ": " + mens }
            parts.append(line)
        }
        if fitnessEnabled, let fitness = UserDefaults.standard.string(forKey: "fitness.summary"), !fitness.isEmpty {
            parts.append("Fitness: " + fitness)
        }
        let family = (d.family ?? []).map(\.title).sorted() + (d.otherFamily ?? [])
        if !family.isEmpty { parts.append("Family history: " + family.joined(separator: ", ")) }

        var life: [String] = []
        if let activity = d.activity { life.append(activity.title.lowercased()) }
        if let work = d.work?.title ?? d.otherWork { life.append(work.lowercased()) }
        if let diet = d.diet?.title ?? d.otherDiet { life.append(diet.lowercased() + " diet") }
        if let smoking = d.smoking { life.append(smoking == .yes ? "smokes" : smoking == .sometimes ? "smokes sometimes" : smoking == .quit ? "quit smoking" : "never smoked") }
        if let alcohol = d.alcohol { life.append(alcohol == .none ? "no alcohol" : "alcohol \(alcohol.title.lowercased())") }
        if let bed = d.bedtime, let wake = d.wakeTime { life.append("sleeps \(Self.clock(bed)) to \(Self.clock(wake))") }
        if !life.isEmpty { parts.append("Lifestyle: " + life.joined(separator: ", ")) }
        let focus = (d.focus ?? []).map { $0.title.lowercased() } + (d.otherFocus ?? []).map { $0.lowercased() }
        if !focus.isEmpty { parts.append("Wants to: " + focus.joined(separator: " and ")) }

        guard !parts.isEmpty else { return nil }
        return "About the person (from their profile): " + parts.joined(separator: ". ") + "."
    }

    // MARK: Medicines

    /// The listed medicine allergy a medicine may clash with, matched by name or
    /// by family (penicillins, NSAIDs, sulfa drugs). nil when none.
    func allergy(for medicine: String) -> String? {
        let name = medicine.lowercased().trimmingCharacters(in: .whitespaces)
        guard name.count >= 3 else { return nil }
        let families: [String: [String]] = [
            "penicillin": ["penicillin", "amoxicillin", "amoxycillin", "ampicillin", "augmentin", "cloxacillin", "piperacillin", "flucloxacillin"],
            "nsaid": ["ibuprofen", "aspirin", "diclofenac", "naproxen", "aceclofenac", "ketorolac", "mefenamic", "etoricoxib", "indomethacin", "brufen", "combiflam", "ecosprin", "voveran"],
            "ibuprofen": ["ibuprofen", "brufen", "combiflam"],
            "aspirin": ["aspirin", "ecosprin"],
            "sulfa": ["sulfamethoxazole", "co-trimoxazole", "cotrimoxazole", "septran", "bactrim", "sulfasalazine"],
            "cephalosporin": ["cefixime", "cefuroxime", "ceftriaxone", "cephalexin", "cefpodoxime", "cefadroxil"],
        ]
        for allergy in details.medicineAllergies ?? [] {
            let listed = allergy.lowercased()
            if name.contains(listed) || listed.contains(name) { return allergy }
            for (family, members) in families where listed.contains(family) {
                if members.contains(where: { name.contains($0) }) { return allergy }
            }
        }
        return nil
    }
}
