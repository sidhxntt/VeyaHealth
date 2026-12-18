import Foundation
import SwiftData
import SwiftUI

// My Fitness: a mode you turn on in onboarding or Profile. With it on, My Health gets a
// My Health | My Fitness switch, and My Fitness holds Workout Plans, Fitness Goals, Food and
// Calories, Weight and Body, Activity and a fitness challenge, with Care+ reading them with
// the rest of the records. See DESIGN.md › My Fitness.

/// What the person is training for. Sets the calorie shift and the protein target.
enum FitnessGoal: String, Codable, CaseIterable, Identifiable, Sendable {
    case loseFat, buildMuscle, keepFit, endurance

    var id: Self { self }

    var title: String {
        switch self {
        case .loseFat: "Lose fat"
        case .buildMuscle: "Build muscle"
        case .keepFit: "Stay fit"
        case .endurance: "Build stamina"
        }
    }

    var detail: String {
        switch self {
        case .loseFat: "A gentle calorie gap, plenty of protein"
        case .buildMuscle: "A small surplus and strength training"
        case .keepFit: "Eat what you burn, move most days"
        case .endurance: "Fuel for cardio and longer sessions"
        }
    }

    var symbol: String {
        switch self {
        case .loseFat: "flame.fill"
        case .buildMuscle: "dumbbell.fill"
        case .keepFit: "figure.walk"
        case .endurance: "figure.run"
        }
    }

    /// Grams of protein a day per kilo of body weight.
    var proteinPerKg: Double {
        switch self {
        case .loseFat: 1.6
        case .buildMuscle: 1.8
        case .keepFit: 1.2
        case .endurance: 1.4
        }
    }

    /// The pace that goes with it when none is set: kilos a week (negative to lose).
    var defaultPace: Double {
        switch self {
        case .loseFat: -0.5
        case .buildMuscle: 0.25
        case .keepFit, .endurance: 0
        }
    }

    /// The Personal Workout Plans area it matches.
    var area: TrackArea {
        switch self {
        case .loseFat: .fatLoss
        case .buildMuscle: .leanBulking
        case .keepFit: .bodyRecomposition
        case .endurance: .endurance
        }
    }
}

/// My Fitness's colours.
enum FitnessStyle {
    /// A deep leaf green, the workouts sky's own hue.
    static let accent = Color(hex: 0x4F8A3C)
    static let light = Color(hex: 0xA7CC8C)
    static let deep = Color(hex: 0x3D6B2C)
    static let calories = Color(hex: 0xEE7B4F)
    static let protein = Color(hex: 0xD9547A)
    static let carbs = Color(hex: 0xE9A93A)
    static let fat = Color(hex: 0x5B8FD9)
    static let weight = Color(hex: 0x5B7FC7)
}

extension Theme.Depth {
    /// My Fitness tiles: six colours of their own, none of them on My Health's board (its blue, orange, teal,
    /// brown, pink and the Women's and Men's cards), so the two sides never look alike. See DESIGN.md › My Fitness.
    /// Tomato.
    static let food = DepthTint(base: Color(hex: 0xE0564A), light: Color(hex: 0xF28C7F))
    /// Lime, the fitness sky's own green.
    static let workouts = DepthTint(base: Color(hex: 0x6FA83A), light: Color(hex: 0xA9D27A))
    /// Indigo.
    static let weight = DepthTint(base: Color(hex: 0x5A57D1), light: Color(hex: 0x9896EE))
    /// Amber.
    static let fitnessGoals = DepthTint(base: Color(hex: 0xD9961C), light: Color(hex: 0xF1C463))
    /// Ocean cyan.
    static let activity = DepthTint(base: Color(hex: 0x1E9AB5), light: Color(hex: 0x6FCBE0))
    /// Plum, under the streak flame.
    static let fitnessChallenges = DepthTint(base: Color(hex: 0x9B4FC4), light: Color(hex: 0xC996E6))
}

// MARK: - Nutrients

/// What a food or a day adds up to. Calories in kcal; protein, carbs, fat, fibre, sugar
/// and saturated fat in grams; sodium in milligrams.
struct Nutrients: Hashable, Codable, Sendable {
    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var fibre: Double = 0
    var sugar: Double = 0
    var sodium: Double = 0
    var satFat: Double = 0

    static let zero = Nutrients()

    static func + (a: Nutrients, b: Nutrients) -> Nutrients {
        Nutrients(calories: a.calories + b.calories, protein: a.protein + b.protein, carbs: a.carbs + b.carbs, fat: a.fat + b.fat,
                  fibre: a.fibre + b.fibre, sugar: a.sugar + b.sugar, sodium: a.sodium + b.sodium, satFat: a.satFat + b.satFat)
    }

    func scaled(_ factor: Double) -> Nutrients {
        Nutrients(calories: calories * factor, protein: protein * factor, carbs: carbs * factor, fat: fat * factor,
                  fibre: fibre * factor, sugar: sugar * factor, sodium: sodium * factor, satFat: satFat * factor)
    }

    var isEmpty: Bool { calories < 0.5 && protein < 0.1 && carbs < 0.1 && fat < 0.1 }
}

// MARK: - Logs

enum MealSlot: String, Codable, CaseIterable, Identifiable, Sendable {
    case breakfast, lunch, snacks, dinner

    var id: Self { self }

    var title: String {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .snacks: "Snacks"
        case .dinner: "Dinner"
        }
    }

    var symbol: String {
        switch self {
        case .breakfast: "sunrise.fill"
        case .lunch: "sun.max.fill"
        case .snacks: "cup.and.saucer.fill"
        case .dinner: "moon.stars.fill"
        }
    }

    /// The meal for a time of day.
    static func at(_ date: Date) -> MealSlot {
        let hour = Day.calendar.component(.hour, from: date)
        switch hour {
        case 4..<11: return .breakfast
        case 11..<16: return .lunch
        case 16..<19: return .snacks
        default: return .dinner
        }
    }
}

/// Where a logged food's numbers came from.
enum FoodSource: String, Codable, Sendable {
    /// Veya Health's food list (USDA, and Indian dishes worked out from recipes).
    case database
    /// A packaged food's label, from Open Food Facts by its barcode.
    case barcode
    /// Read from a photo of the plate, on the iPhone or by Veya Health's server.
    case photo
    /// Calories typed in.
    case quick

    var title: String {
        switch self {
        case .database: "Food list"
        case .barcode: "Barcode · Open Food Facts"
        case .photo: "Photo"
        case .quick: "Quick add"
        }
    }
}

/// One food eaten: what, when, how much, and what it adds up to.
@Model
final class FoodEntry {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var day: Date
    var mealRaw: String
    var name: String
    /// The food it came from ("pick:…", "dish:…", "usda:…", "off:<barcode>"), or empty.
    var foodID: String = ""
    /// How much, in grams; 0 for a quick add.
    var grams: Double = 0
    /// "2 × 1 roti", "150 g".
    var portion: String = ""
    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var fibre: Double = 0
    var sugar: Double = 0
    var sodium: Double = 0
    var satFat: Double = 0
    var sourceRaw: String = FoodSource.database.rawValue
    var loggedAt: Date = Date.now

    init(day: Date, meal: MealSlot, name: String, foodID: String = "", grams: Double = 0, portion: String = "", nutrients: Nutrients, source: FoodSource) {
        // `day` is when it was eaten (an instant); it's kept as that day's key.
        self.day = Day.key(of: day)
        mealRaw = meal.rawValue
        self.name = name
        self.foodID = foodID
        self.grams = grams
        self.portion = portion
        calories = nutrients.calories
        protein = nutrients.protein
        carbs = nutrients.carbs
        fat = nutrients.fat
        fibre = nutrients.fibre
        sugar = nutrients.sugar
        sodium = nutrients.sodium
        satFat = nutrients.satFat
        sourceRaw = source.rawValue
    }

    var meal: MealSlot {
        get { MealSlot(rawValue: mealRaw) ?? .snacks }
        set { mealRaw = newValue.rawValue }
    }

    var source: FoodSource { FoodSource(rawValue: sourceRaw) ?? .database }

    var nutrients: Nutrients {
        get { Nutrients(calories: calories, protein: protein, carbs: carbs, fat: fat, fibre: fibre, sugar: sugar, sodium: sodium, satFat: satFat) }
        set {
            calories = newValue.calories
            protein = newValue.protein
            carbs = newValue.carbs
            fat = newValue.fat
            fibre = newValue.fibre
            sugar = newValue.sugar
            sodium = newValue.sodium
            satFat = newValue.satFat
        }
    }

    /// With the day as local midnight in the person's calendar now (`day` is a key, see `Day`).
    var snapshot: FoodSnap {
        FoodSnap(id: syncID, day: Day.local(day), meal: meal, name: name, foodID: foodID, grams: grams, portion: portion, nutrients: nutrients, source: source,
                 time: Day.key(of: loggedAt) == day ? loggedAt : nil)
    }
}

/// A weigh-in.
@Model
final class WeightEntry {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var day: Date
    var kg: Double
    var bodyFat: Double?
    var waistCm: Double?
    /// "manual", or "health" when it came from Apple Health (a smart scale).
    var sourceRaw: String = "manual"
    /// The Apple Health sample it came from, so it's brought in once.
    var externalID: String = ""

    init(day: Date, kg: Double, bodyFat: Double? = nil, waistCm: Double? = nil, source: String = "manual", externalID: String = "") {
        self.day = day
        self.kg = kg
        self.bodyFat = bodyFat
        self.waistCm = waistCm
        sourceRaw = source
        self.externalID = externalID
    }

    var snapshot: WeightSnap { WeightSnap(day: day, kg: kg, bodyFat: bodyFat, waistCm: waistCm) }
}

struct FoodSnap: Hashable, Sendable, Identifiable {
    let id: String
    let day: Date
    let meal: MealSlot
    let name: String
    let foodID: String
    let grams: Double
    let portion: String
    let nutrients: Nutrients
    let source: FoodSource
    /// When it was eaten, when it was logged on the day itself (a past day's food has no time).
    var time: Date?
}

struct WeightSnap: Hashable, Sendable {
    let day: Date
    let kg: Double
    let bodyFat: Double?
    let waistCm: Double?
}

// MARK: - Targets

/// The day's targets: calories from the body and the day's activity, protein from the goal,
/// fat and carbs from what's left, and the lines not to cross for sugar and salt.
struct FitnessTargets: Hashable, Sendable {
    var calories: Int
    var protein: Int
    var carbs: Int
    var fat: Int
    var fibre: Int
    var sugarMax: Int
    /// Milligrams.
    var sodiumMax: Int
    /// Resting burn (Mifflin-St Jeor); nil without height, weight and age.
    var bmr: Int?
    /// What the day burns before the goal's shift.
    var burn: Int
    /// From the watch today, when it's connected; already in `burn`.
    var activeToday: Int?
    /// Added or taken off for the goal.
    var shift: Int
    var customCalories: Bool
    var customProtein: Bool
    /// How it was worked out, in a line.
    var how: String
    /// Missing profile answers that would make it better.
    var missing: [String] = []
    /// The lowest daily calories Veya Health works out for this person: the floor for their sex,
    /// their resting burn, and their full burn when no gap is allowed.
    var safeFloor: Int = 1200
    /// Why no calorie gap is worked out for this person (under 18, underweight, a hard time with
    /// food, pregnancy or a new baby); nil when one can be.
    var noDeficit: String?
    /// Lines to show with the targets: what changed them, and what to ask a doctor about.
    var notes: [String] = []

    /// Their own calorie target is under the safe floor.
    var belowSafeFloor: Bool { customCalories && calories < safeFloor }

    /// Activity factors for the resting burn (with no watch).
    static func factor(_ level: ActivityLevel?) -> Double {
        switch level {
        case .sitting: 1.2
        case .light: 1.375
        case .active: 1.55
        case .veryActive: 1.725
        case nil: 1.375
        }
    }

    static func build(person: UserProfile, activeToday: Double? = nil) -> FitnessTargets {
        let d = person.details
        let goal = d.fitnessGoal ?? .keepFit
        var missing: [String] = []
        if person.weightKg == nil { missing.append("weight") }
        if person.heightCm == nil { missing.append("height") }
        if person.age == nil { missing.append("date of birth") }

        var bmr: Int?
        if let kg = person.weightKg, let cm = person.heightCm, let age = person.age {
            let base: Double = 10 * kg + 6.25 * Double(cm) - 5 * Double(age)
            let sexPart: Double
            switch d.sex ?? .unsaid {
            case .male: sexPart = 5
            case .female: sexPart = -161
            case .unsaid: sexPart = -78
            }
            bmr = Int((base + sexPart).rounded())
        }

        // With the watch: the resting day (×1.2) plus what it measured moving. Without: the activity level.
        let active = activeToday.flatMap { $0 > 0 ? Int($0.rounded()) : nil }
        var burn: Int
        var how: String
        if let bmr {
            if let active {
                burn = Int((Double(bmr) * 1.2).rounded()) + active
                how = "Resting burn \(bmr) kcal, everyday life, and \(active) kcal your watch measured today"
            } else {
                burn = Int((Double(bmr) * factor(d.activity)).rounded())
                how = "Resting burn \(bmr) kcal × \((d.activity ?? .light).title.lowercased())"
            }
        } else {
            burn = d.sex == .female ? 2000 : 2400
            how = "A typical day, until your height, weight and date of birth are in"
        }

        var notes: [String] = []

        // Breastfeeding takes energy: ICMR-NIN 2020 adds 600 kcal a day for the first six
        // months and 520 after.
        if person.isPostpartum, d.breastfeeding == true {
            let extra = (person.weeksPostpartum ?? 0) < 26 ? 600 : 520
            burn += extra
            how += ", plus \(extra) kcal for breastfeeding"
        }

        // The goal's shift: a kilo of body fat is about 7,700 kcal.
        let pace = d.weeklyPaceKg ?? goal.defaultPace
        var shift = Int((pace * 7700 / 7).rounded())
        if shift < 0 { shift = max(shift, -Int(Double(burn) * 0.25)) }
        let noDeficit = noDeficitReason(person)
        if let noDeficit, shift < 0 {
            shift = 0
            notes.append(noDeficit)
        }
        var calories = burn + shift
        let floor = d.sex == .male ? 1500 : 1200
        // With no gap allowed, the day's full burn is the floor too.
        let safeFloor = noDeficit == nil ? max(floor, bmr ?? floor) : max(floor, burn)
        calories = max(calories, safeFloor)
        let customCalories = d.calorieTarget != nil
        if let own = d.calorieTarget {
            calories = own
            if own < safeFloor {
                notes.append("Your own target is under \(safeFloor.formatted()) kcal, the least Veya Health would suggest for you. Eating this little for long can cost muscle, energy and nutrients: check it with your doctor or a dietitian.")
            }
        }

        // Protein by the goal, from the goal weight when it's lower (so it isn't inflated by extra weight).
        let reference = min(person.weightKg ?? 65, d.goalWeightKg ?? .greatestFiniteMagnitude)
        var protein = Int((reference * goal.proteinPerKg).rounded())
        // Kidney disease: too much protein strains the kidneys, so it stays at the everyday 0.8 g a kilo.
        if person.has(.kidneyDisease) {
            protein = min(protein, Int((reference * 0.8).rounded()))
            notes.append("With kidney disease, protein is kept to 0.8 g a kilo. Your kidney doctor or dietitian may set a different amount for your stage: follow theirs.")
        }
        let customProtein = d.proteinTarget != nil
        if let own = d.proteinTarget { protein = own }
        if person.has(.diabetes), d.insulin == true {
            notes.append("On insulin, eating less or fewer carbs can bring low sugars. Talk to your doctor before you change how you eat: your doses may need changing too.")
        }
        let fat = Int((Double(calories) * 0.27 / 9).rounded())
        let carbs = max(0, Int(((Double(calories) - Double(protein) * 4 - Double(fat) * 9) / 4).rounded()))
        let fibre = max(25, Int((Double(calories) / 1000 * 14).rounded()))
        let sugarMax = Int((Double(calories) * 0.1 / 4).rounded())
        let sodiumMax = person.has(.highBloodPressure) ? 1500 : 2000

        if let warning = goalWeightWarning(person) { notes.append(warning) }

        return FitnessTargets(calories: calories, protein: protein, carbs: carbs, fat: fat, fibre: fibre, sugarMax: sugarMax,
                              sodiumMax: sodiumMax, bmr: bmr, burn: burn, activeToday: active, shift: shift,
                              customCalories: customCalories, customProtein: customProtein, how: how, missing: missing,
                              safeFloor: safeFloor, noDeficit: noDeficit, notes: notes)
    }

    /// Why no calorie gap should be worked out for this person, in kind words; nil when one can.
    static func noDeficitReason(_ person: UserProfile) -> String? {
        if person.details.eatingDisorderHistory == true {
            return "Your targets are set to fuel you, with no calorie gap, because you told us food has been hard. If you want to change your weight, a doctor or dietitian can help you do it safely."
        }
        if person.isMinor, person.age != nil {
            return "Under 18 your body is still growing, so Veya Health doesn't set a calorie gap. Talk to your doctor if you're worried about your weight."
        }
        if person.isPregnant { return "No calorie gap in pregnancy: you and your baby need the energy." }
        if person.isPostpartum { return "No calorie gap while you recover from having your baby." }
        if let bmi = person.bmi, bmi < 18.5 {
            return "Your BMI is under 18.5, already below the healthy range, so Veya Health doesn't set a calorie gap. Talk to your doctor if you want to lose weight."
        }
        return nil
    }

    /// A goal weight under the healthy range for the person's height (BMI 18.5), in kind words.
    static func goalWeightWarning(_ person: UserProfile) -> String? {
        guard let goal = person.details.goalWeightKg, let range = person.healthyWeightRange, goal < range.lowerBound.rounded(.down) else { return nil }
        return "Your goal of \(FoodText.kg(goal)) kg is under the healthy range for your height (from \(FoodText.kg(range.lowerBound)) kg). Veya Health won't set a calorie gap below it: talk to your doctor about a goal that's right for you."
    }

    /// Today's, with the watch's active calories when it's connected.
    @MainActor static var today: FitnessTargets {
        build(person: .current, activeToday: FitnessActivity.activeToday)
    }
}

/// The watch's numbers My Fitness reads (Daily Metrics' data, from the backend until
/// HealthKit sends them; see MetricsData).
@MainActor
enum FitnessActivity {
    static var connected: Bool { UserDefaults.standard.bool(forKey: ProfileKeys.watchConnected) }

    /// Active kcal burned today, from the Move ring; nil without the watch. Only the person's own
    /// (Apple Health): sample numbers never change their calorie target.
    static var activeToday: Double? {
        guard connected, MetricsData.shared.isReal else { return nil }
        let rings = MetricsData.shared.snapshot.activityRings
        guard let move = rings.first(where: { $0.name.lowercased().contains("move") }) ?? rings.first, move.value > 0 else { return nil }
        return Double(move.value)
    }

    static var stepsToday: Int? {
        guard connected else { return nil }
        let steps = MetricsData.shared.exactDay(.now)?.steps ?? 0
        return steps > 0 ? Int(steps) : nil
    }

    static var restingHeartRate: Double? {
        guard connected else { return nil }
        let value = MetricsData.shared.exactDay(.now)?.restingHeartRate ?? 0
        return value > 0 ? value : nil
    }
}

// MARK: - Summary

/// What the food and weight logs add up to.
struct FitnessSummary: Sendable {
    let foods: [FoodSnap]
    let weights: [WeightSnap]

    init(foods: [FoodSnap], weights: [WeightSnap]) {
        self.foods = foods.sorted { $0.day < $1.day }
        self.weights = weights.sorted { $0.day < $1.day }
    }

    private var calendar: Calendar { Day.calendar }

    func foods(on day: Date) -> [FoodSnap] { foods.filter { calendar.isDate($0.day, inSameDayAs: day) } }

    func total(on day: Date) -> Nutrients { foods(on: day).reduce(.zero) { $0 + $1.nutrients } }

    func total(on day: Date, meal: MealSlot) -> Nutrients { foods(on: day).filter { $0.meal == meal }.reduce(.zero) { $0 + $1.nutrients } }

    /// Days with food logged, newest first, up to `limit`.
    func loggedDays(limit: Int = 60) -> [Date] {
        let days = Set(foods.map { calendar.startOfDay(for: $0.day) })
        return Array(days.sorted(by: >).prefix(limit))
    }

    /// The average of the days logged in the last `days` days.
    func average(days: Int = 7, endingOn end: Date = .now) -> (nutrients: Nutrients, days: Int) {
        let last = calendar.startOfDay(for: end)
        let first = calendar.date(byAdding: .day, value: -(days - 1), to: last) ?? last
        let logged = loggedDays(limit: 400).filter { $0 >= first && $0 <= last }
        guard !logged.isEmpty else { return (.zero, 0) }
        let sum = logged.reduce(Nutrients.zero) { $0 + total(on: $1) }
        return (sum.scaled(1 / Double(logged.count)), logged.count)
    }

    /// Days in a row (ending today or yesterday) with some food logged.
    var logStreak: Int {
        let logged = Set(foods.map { calendar.startOfDay(for: $0.day) })
        var day = calendar.startOfDay(for: .now)
        if !logged.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        var count = 0
        while logged.contains(day) {
            count += 1
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return count
    }

    /// The last `count` logged days' values of one nutrient, newest first.
    func recent(_ count: Int, _ value: (Nutrients) -> Double) -> [(day: Date, value: Double)] {
        loggedDays(limit: count).map { (day: $0, value: value(total(on: $0))) }
    }

    /// Recently eaten foods, one per name, newest first.
    var recentFoods: [FoodSnap] {
        var seen = Set<String>()
        var out: [FoodSnap] = []
        for food in foods.reversed() where !seen.contains(food.name.lowercased()) {
            seen.insert(food.name.lowercased())
            out.append(food)
            if out.count == 30 { break }
        }
        return out
    }

    // MARK: Weight

    var latestWeight: WeightSnap? { weights.last }

    /// A smoothed weight for each weigh-in (an exponential average, 10% a day), so a salty
    /// dinner or a glass of water doesn't read as gaining fat.
    var trend: [(day: Date, kg: Double)] {
        var out: [(day: Date, kg: Double)] = []
        var value: Double?
        var lastDay: Date?
        for entry in weights {
            if let current = value, let lastDay {
                let gap = max(1, Double(calendar.dateComponents([.day], from: lastDay, to: entry.day).day ?? 1))
                let alpha = 1 - pow(0.9, gap)
                value = current + alpha * (entry.kg - current)
            } else {
                value = entry.kg
            }
            lastDay = entry.day
            out.append((day: entry.day, kg: value ?? entry.kg))
        }
        return out
    }

    /// The trend's change over the last `days` days (kg), nil without weigh-ins on both ends.
    func trendChange(days: Int) -> Double? {
        let points = trend
        guard let last = points.last else { return nil }
        let start = calendar.date(byAdding: .day, value: -days, to: last.day) ?? last.day
        let before = points.last { $0.day <= start }
        guard let first = before ?? points.first, first.day < last.day else { return nil }
        return last.kg - first.kg
    }

    /// Raw weigh-ins: the biggest rise between a weigh-in and one up to `days` earlier.
    func rise(within days: Int) -> Double? {
        guard let latest = weights.last else { return nil }
        let start = calendar.date(byAdding: .day, value: -days, to: latest.day) ?? latest.day
        let earlier = weights.filter { $0.day >= start && $0.day < latest.day }
        guard let low = earlier.map(\.kg).min() else { return nil }
        return latest.kg - low
    }

    // MARK: Care+

    func careText(targets: FitnessTargets, person: UserProfile) -> String {
        var parts: [String] = []
        let d = person.details
        var line = "My Fitness on"
        if let goal = d.fitnessGoal { line += ", goal: \(goal.title.lowercased())" }
        if let target = d.goalWeightKg { line += ", goal weight \(number(target)) kg" }
        parts.append(line)
        parts.append("daily target \(targets.calories) kcal and \(targets.protein) g protein")
        let week = average(days: 7)
        if week.days > 0 {
            let n = week.nutrients
            parts.append("last 7 days (\(week.days) logged): about \(Int(n.calories)) kcal, \(Int(n.protein)) g protein, \(Int(n.carbs)) g carbs, \(Int(n.fat)) g fat, \(Int(n.sugar)) g sugar, \(Int(n.sodium)) mg sodium, \(Int(n.satFat)) g saturated fat a day")
        }
        let today = total(on: .now)
        if !today.isEmpty { parts.append("today so far \(Int(today.calories)) kcal, \(Int(today.protein)) g protein") }
        if let latest = latestWeight {
            var w = "weight \(number(latest.kg)) kg on \(latest.day.formatted(.dateTime.day().month(.abbreviated)))"
            if let change = trendChange(days: 28) { w += ", trend \(change >= 0 ? "+" : "")\(number(change)) kg over 4 weeks" }
            if let fat = latest.bodyFat { w += ", body fat \(number(fat))%" }
            parts.append(w)
        }
        return parts.joined(separator: "; ")
    }

    private func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }
}

/// The latest food and weight logs, for code without a model context (checks, Care+).
/// Refreshed by `ContentView` and on every save.
@MainActor
enum FitnessCache {
    static private(set) var foods: [FoodSnap] = []
    static private(set) var weights: [WeightSnap] = []
    static let versionKey = "fitness.version"
    static let summaryKey = "fitness.summary"

    static var summary: FitnessSummary { FitnessSummary(foods: foods, weights: weights) }

    static func update(foods newFoods: [FoodEntry], weights newWeights: [WeightEntry]) {
        let f = newFoods.map(\.snapshot).sorted { $0.day < $1.day }
        let w = newWeights.map(\.snapshot).sorted { $0.day < $1.day }
        guard f != foods || w != weights else { return }
        foods = f
        weights = w
        let person = UserProfile.current
        let text = person.fitnessEnabled ? summary.careText(targets: FitnessTargets.today, person: person) : ""
        UserDefaults.standard.set(text, forKey: summaryKey)
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: versionKey) + 1, forKey: versionKey)
    }

    static func refresh(in context: ModelContext) {
        let foods = (try? context.fetch(FetchDescriptor<FoodEntry>())) ?? []
        let weights = (try? context.fetch(FetchDescriptor<WeightEntry>())) ?? []
        update(foods: foods, weights: weights)
    }
}

/// Saved favourite foods (by food id), on this device and in the account's settings.
enum FoodFavourites {
    static let key = "food.favourites"

    static func decode(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8), let list = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return list
    }

    static func encode(_ list: [String]) -> String {
        guard let data = try? JSONEncoder().encode(list) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// What a typed amount may be. Past these it's a slip of the finger (500 kg, 10,000 g of rice), so
/// the save button waits and a line says why.
enum FitnessLimits {
    /// One food entry, in grams (a whole 2 kg biryani handi is the most one entry should hold).
    static let grams: ClosedRange<Double> = 1...2000
    /// A quick add, in kcal.
    static let quickCalories: ClosedRange<Double> = 1...5000
    /// Protein, carbs or fat typed into a quick add, in grams.
    static let quickMacro: ClosedRange<Double> = 0...500
    static let weightKg: ClosedRange<Double> = 20...300
    static let bodyFat: ClosedRange<Double> = 2...70
    static let waistCm: ClosedRange<Double> = 40...200
    /// An ingredient in a recipe, and the cooked pot, in grams.
    static let ingredientGrams: ClosedRange<Double> = 1...10_000
    static let potGrams: ClosedRange<Double> = 0...30_000

    /// Why an amount can't be saved, or nil when it can. A blank optional field is fine.
    static func problem(grams: Double) -> String? {
        if grams <= 0 { return nil }
        return Self.grams.contains(grams) ? nil : "That's over 2 kg in one go. Check the amount, or log it as a few foods."
    }

    static func problem(quickCalories kcal: Double, macros: [Double]) -> String? {
        if kcal > quickCalories.upperBound { return "Over 5,000 kcal in one entry looks like a typo. Check the number." }
        if macros.contains(where: { $0 > quickMacro.upperBound }) { return "Over 500 g of protein, carbs or fat looks like a typo. Check the numbers." }
        return nil
    }

    static func problem(bodyFat: Double?, waistCm: Double?) -> String? {
        if let bodyFat, !Self.bodyFat.contains(bodyFat) { return "Body fat is usually between 2% and 70%. Check the number, or leave it blank." }
        if let waistCm, !Self.waistCm.contains(waistCm) { return "A waist is usually between 40 and 200 cm. Check the number, or leave it blank." }
        return nil
    }
}

/// Number formatting for food.
enum FoodText {
    static func kcal(_ value: Double) -> String { Int(value.rounded()).formatted() }
    static func grams(_ value: Double) -> String {
        value < 10 ? value.formatted(.number.precision(.fractionLength(0...1))) : Int(value.rounded()).formatted()
    }
    static func kg(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }
}

// MARK: - My recipes

/// One ingredient of a recipe, with its nutrients per 100 g kept, so the recipe still adds up if
/// the food list changes.
struct RecipeIngredient: Codable, Hashable, Sendable, Identifiable {
    var id = UUID()
    var name: String
    var foodID: String
    var grams: Double
    var per100: Nutrients

    var nutrients: Nutrients { per100.scaled(grams / 100) }
}

/// A dish the person cooks: the ingredients as they go in, and the pot's weight once cooked, so a
/// katori of it is worked out from their own kitchen. The most accurate way to log home cooking.
@Model
final class FoodRecipe {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var name: String
    var ingredientsJSON: String = "[]"
    /// The cooked weight; 0 means the ingredients' total (no water cooked off or added).
    var cookedGrams: Double = 0
    /// How many servings the pot makes.
    var servings: Int = 1
    var createdAt: Date = Date.now

    init(name: String, ingredients: [RecipeIngredient], cookedGrams: Double, servings: Int) {
        self.name = name
        self.cookedGrams = cookedGrams
        self.servings = max(1, servings)
        ingredientsJSON = (try? JSONEncoder().encode(ingredients)).map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    var ingredients: [RecipeIngredient] {
        get {
            guard let data = ingredientsJSON.data(using: .utf8), let list = try? JSONDecoder().decode([RecipeIngredient].self, from: data) else { return [] }
            return list
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            ingredientsJSON = String(decoding: data, as: UTF8.self)
        }
    }

    var total: Nutrients { ingredients.reduce(.zero) { $0 + $1.nutrients } }
    var rawGrams: Double { ingredients.reduce(0) { $0 + $1.grams } }
    var potGrams: Double { cookedGrams > 0 ? cookedGrams : rawGrams }

    /// As a food to log: per 100 g of the cooked dish, with a serving and the whole pot as portions.
    var item: FoodItem {
        let pot = max(potGrams, 1)
        let per100 = total.scaled(100 / pot)
        var portions = [FoodItem.Serving(grams: pot / Double(max(servings, 1)), label: servings > 1 ? "1 serving (1/\(servings) of the pot)" : "The whole recipe")]
        if servings > 1 { portions.append(FoodItem.Serving(grams: pot, label: "The whole recipe")) }
        portions.append(FoodItem.Serving(grams: 150, label: "1 katori (150 g)"))
        return FoodItem(id: "mine:\(syncID)", name: name, aliases: "my recipe", origin: .mine, per100: per100, servings: portions)
    }
}
