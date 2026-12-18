import Foundation
import SwiftData
import SwiftUI

// Diet plans (My Fitness › Food and Calories): four ready-made days of Indian meals, worked out for the
// person. The calories come from their own target (or the ruler), the foods follow their diet (veg, egg,
// non-veg, vegan, Jain) and the plan's goal, and every portion is a real food from Veya Health's list
// (`FoodDatabase`), scaled so the day adds up. A plan is chosen on Diet plans (`DietPlansView`, Construct's
// brasa made Veya Health's) and followed meal by meal on Today's plan (`DietPlanDayView`, Construct's mise),
// where ticking a food logs it to the food diary. See DESIGN.md › My Fitness › Diet plans.

// MARK: - Plans

enum DietPlanKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case balanced, protein, lean, fuel

    var id: Self { self }

    var title: String {
        switch self {
        case .balanced: "Balanced Thali"
        case .protein: "High-Protein"
        case .lean: "Lean Plate"
        case .fuel: "Endurance Fuel"
        }
    }

    /// One line about what's on the plate.
    var line: String {
        switch self {
        case .balanced: "Dal, sabzi, roti or rice and curd at every main meal, in the right amounts."
        case .protein: "Paneer, eggs, dal and curd at every meal, for muscle that grows."
        case .lean: "Big plates of veg and protein, lighter on rice and roti, for steady fat loss."
        case .fuel: "More rice, oats and fruit to keep long sessions going."
        }
    }

    /// The fitness goal it's made for: the plan for yours comes first, marked "For you".
    var goal: FitnessGoal {
        switch self {
        case .balanced: .keepFit
        case .protein: .buildMuscle
        case .lean: .loseFat
        case .fuel: .endurance
        }
    }

    /// Its 3D plate (Assets: Diet…, made in client/scripts/fitness-art).
    var art: String {
        switch self {
        case .balanced: "DietThali"
        case .protein: "DietProtein"
        case .lean: "DietLean"
        case .fuel: "DietFuel"
        }
    }

    /// Its room: the My Fitness colours.
    var tint: DepthTint {
        switch self {
        case .balanced: Theme.Depth.fitnessGoals
        case .protein: Theme.Depth.weight
        case .lean: Theme.Depth.workouts
        case .fuel: Theme.Depth.activity
        }
    }

    /// The plans in order, the one for the person's goal first.
    @MainActor
    static var forYou: [DietPlanKind] {
        let person = UserProfile.current
        let goal = person.details.fitnessGoal ?? .keepFit
        // A plan with a caution for this person never leads, even for their goal.
        func rank(_ kind: DietPlanKind) -> Int { kind.caution(for: person) != nil ? 2 : kind.goal == goal ? 0 : 1 }
        return allCases.sorted { (rank($0), $0.index) < (rank($1), $1.index) }
    }

    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    /// A line for someone this plan may not suit (a medical diet is their doctor's or dietitian's to
    /// set), or nil. Shown with the plan; the plan itself is still theirs to pick.
    func caution(for person: UserProfile) -> String? {
        if person.has(.kidneyDisease), self == .protein {
            return "Not for kidney disease: high protein can strain the kidneys. Ask your kidney doctor or dietitian."
        }
        if person.has(.diabetes) || person.has(.prediabetes), self == .fuel {
            return "Heavy on rice, oats and fruit. With diabetes, agree your carbs with your doctor first."
        }
        if person.details.eatingDisorderHistory == true, self == .lean {
            return "Built around eating less. If food has been hard for you, Balanced Thali is a gentler place to start."
        }
        if person.isMinor || person.isPregnant, self == .lean {
            return "Built for losing fat, which isn't right \(person.isPregnant ? "in pregnancy" : "while you're still growing"). Balanced Thali suits you better."
        }
        if person.has(.diabetes), person.details.insulin == true {
            return "On insulin, a new way of eating can change your sugars. Check doses with your doctor before you start."
        }
        return nil
    }
}

/// A meal of the plan's day.
enum DietMeal: String, Codable, CaseIterable, Identifiable, Sendable {
    case breakfast, midMorning, lunch, snack, dinner

    var id: Self { self }

    var title: String {
        switch self {
        case .breakfast: "Breakfast"
        case .midMorning: "Mid-morning"
        case .lunch: "Lunch"
        case .snack: "Evening snack"
        case .dinner: "Dinner"
        }
    }

    /// Where it goes in the food diary.
    var slot: MealSlot {
        switch self {
        case .breakfast: .breakfast
        case .midMorning, .snack: .snacks
        case .lunch: .lunch
        case .dinner: .dinner
        }
    }

    static func day(_ meals: Int) -> [DietMeal] {
        switch meals {
        case ...3: [.breakfast, .lunch, .dinner]
        case 4: [.breakfast, .lunch, .snack, .dinner]
        default: allCases
        }
    }

    /// Its share of the day's calories, and its time (minutes after midnight).
    static func plan(_ meals: Int) -> [(meal: DietMeal, share: Double, minute: Int)] {
        switch meals {
        case ...3: [(.breakfast, 0.30, 8 * 60 + 30), (.lunch, 0.40, 13 * 60 + 30), (.dinner, 0.30, 20 * 60)]
        case 4: [(.breakfast, 0.25, 8 * 60 + 30), (.lunch, 0.35, 13 * 60 + 30), (.snack, 0.12, 17 * 60), (.dinner, 0.28, 20 * 60 + 30)]
        default: [(.breakfast, 0.22, 8 * 60), (.midMorning, 0.10, 11 * 60), (.lunch, 0.30, 13 * 60 + 30), (.snack, 0.12, 17 * 60),
                  (.dinner, 0.26, 20 * 60 + 30)]
        }
    }
}

// MARK: - Foods on a plan

/// What a food has in it that a diet may leave out.
enum DietTag: Sendable { case egg, meat, dairy, root }

extension Diet {
    func allows(_ tags: Set<DietTag>) -> Bool {
        switch self {
        case .vegetarian: tags.isDisjoint(with: [.egg, .meat])
        case .eggetarian: !tags.contains(.meat)
        case .nonVeg: true
        case .vegan: tags.isDisjoint(with: [.egg, .meat, .dairy])
        case .jain: tags.isDisjoint(with: [.egg, .meat, .root])
        }
    }
}

/// How a portion is counted: "2 rotis", "1½ katoris", "120 g".
struct PortionUnit: Hashable, Sendable {
    let one: String
    let many: String
    let grams: Double

    static let g = PortionUnit(one: "g", many: "g", grams: 1)
    static let roti = PortionUnit(one: "roti", many: "rotis", grams: 35)
    static let katori = PortionUnit(one: "katori", many: "katoris", grams: 150)
    static let smallKatori = PortionUnit(one: "katori", many: "katoris", grams: 100)
    static let bowl = PortionUnit(one: "bowl", many: "bowls", grams: 200)
    static let sproutsBowl = PortionUnit(one: "bowl", many: "bowls", grams: 150)
    static let plate = PortionUnit(one: "plate", many: "plates", grams: 150)
    static let idli = PortionUnit(one: "idli", many: "idlis", grams: 40)
    static let chilla = PortionUnit(one: "chilla", many: "chillas", grams: 60)
    static let omelette = PortionUnit(one: "omelette", many: "omelettes", grams: 130)
    static let egg = PortionUnit(one: "egg", many: "eggs", grams: 50)
    static let slice = PortionUnit(one: "slice", many: "slices", grams: 28)
    static let glass = PortionUnit(one: "glass", many: "glasses", grams: 250)
    static let cup = PortionUnit(one: "cup", many: "cups", grams: 150)
    static let teaCup = PortionUnit(one: "cup", many: "cups", grams: 150)
    static let scoop = PortionUnit(one: "scoop", many: "scoops", grams: 30)
    static let banana = PortionUnit(one: "banana", many: "bananas", grams: 118)
    static let apple = PortionUnit(one: "apple", many: "apples", grams: 182)
    static let orange = PortionUnit(one: "orange", many: "oranges", grams: 131)
    static let guava = PortionUnit(one: "guava", many: "guavas", grams: 55)
    static let fruitCup = PortionUnit(one: "cup", many: "cups", grams: 145)
    static let date = PortionUnit(one: "date", many: "dates", grams: 24)
    static let greens = PortionUnit(one: "cup", many: "cups", grams: 36)
    static let veg = PortionUnit(one: "cup", many: "cups", grams: 90)
    static let tbsp = PortionUnit(one: "tbsp", many: "tbsp", grams: 16)
    static let dhokla = PortionUnit(one: "piece", many: "pieces", grams: 35)
}

/// One way to fill a part of a meal.
struct DietChoice: Hashable, Sendable {
    let food: String
    /// As it reads in the meal's sentence: "besan chillas", "curd".
    let dish: String
    let unit: PortionUnit
    /// How many units for an average day (scaled to the person).
    let base: Double
    /// The smallest change in units.
    var step: Double = 1
    var tags: Set<DietTag> = []
    /// Staples (rice, roti, dal, protein) scale with the day's calories; fruit and drinks stay as they are.
    var scales = true
}

/// A place on the plate, with its choices in order of preference.
typealias DietPart = [DietChoice]

private func c(_ food: String, _ dish: String, _ unit: PortionUnit, _ base: Double, step: Double = 1,
               tags: Set<DietTag> = [], scales: Bool = true) -> DietChoice {
    DietChoice(food: food, dish: dish, unit: unit, base: base, step: step, tags: tags, scales: scales)
}

// The choices that come up again and again.
private let curd = c("pick:curd-dahi", "curd", .smallKatori, 1, tags: [.dairy])
private let raita = c("dish:raita", "raita", .smallKatori, 1, tags: [.dairy])
private let soyMilk = c("pick:soy-milk", "soy milk", .glass, 1, scales: false)
private let greek = c("pick:greek-yogurt", "Greek yogurt", .cup, 1, tags: [.dairy])
private let chaas = c("dish:chaas", "chaas", .glass, 1, tags: [.dairy], scales: false)
private let coconut = c("pick:coconut-water", "coconut water", .glass, 1, scales: false)
private let tea = c("pick:tea-black-no-sugar", "black tea", .teaCup, 1, scales: false)
private let salad = c("pick:salad-greens", "a green salad", .greens, 2, scales: false)
private let cucumber = c("pick:cucumber", "cucumber", .g, 100, step: 50, scales: false)
private let roti = c("dish:roti", "rotis", .roti, 2)
private let rice = c("pick:rice-white-cooked", "rice", .katori, 1, step: 0.5)
private let brownRice = c("pick:rice-brown-cooked", "brown rice", .katori, 1, step: 0.5)
private let dal = c("dish:dal-tadka", "dal", .katori, 1, step: 0.5)
private let moongDal = c("dish:moong-dal", "moong dal", .katori, 1, step: 0.5)
private let rajma = c("dish:rajma", "rajma", .katori, 1, step: 0.5)
private let chole = c("dish:chole", "chole", .katori, 1, step: 0.5)
private let chickenCurry = c("dish:chicken-curry", "chicken curry", .katori, 1, step: 0.5, tags: [.meat])
private let fishCurry = c("dish:fish-curry", "fish curry", .katori, 1, step: 0.5, tags: [.meat])
private let mixVeg = c("dish:mix-veg", "mixed veg", .katori, 1, step: 0.5)
private let bhindi = c("dish:bhindi", "bhindi", .smallKatori, 1, step: 0.5)
private let cabbage = c("dish:cabbage-sabzi", "cabbage sabzi", .katori, 1, step: 0.5)
private let lauki = c("dish:lauki", "lauki sabzi", .katori, 1, step: 0.5)
private let alooGobi = c("dish:aloo-gobi", "aloo gobi", .katori, 1, step: 0.5, tags: [.root])
private let sprouts = c("dish:sprouts-salad", "sprouts salad", .sproutsBowl, 1, step: 0.5)
private let peanuts = c("pick:peanuts-roasted", "roasted peanuts", .g, 25, step: 5)
private let almonds = c("pick:almonds", "almonds", .g, 15, step: 5, scales: false)
private let apple = c("pick:apple", "an apple", .apple, 1, scales: false)
private let orange = c("pick:orange", "an orange", .orange, 1, scales: false)
private let guava = c("pick:guava", "guavas", .guava, 2, scales: false)
private let papaya = c("pick:papaya", "papaya", .fruitCup, 1, scales: false)
private let banana = c("pick:banana", "a banana", .banana, 1, scales: false)

extension DietPlanKind {
    /// Each meal's parts. A part none of whose choices the diet allows is left out.
    func parts(_ meal: DietMeal) -> [DietPart] {
        switch (self, meal) {
        // Balanced Thali
        case (.balanced, .breakfast):
            [[c("dish:poha", "poha", .plate, 1, step: 0.5, tags: [.root]), c("dish:upma", "upma", .bowl, 1, step: 0.5),
              c("dish:idli", "idlis", .idli, 3), c("dish:besan-chilla", "besan chillas", .chilla, 2),
              c("dish:masala-omelette", "a masala omelette", .omelette, 1, tags: [.egg])],
             [curd, soyMilk], [banana, apple, guava]]
        case (.balanced, .midMorning):
            [[apple, orange, papaya], [almonds]]
        case (.balanced, .lunch):
            [[roti, rice], [dal, rajma, chole, moongDal, chickenCurry, fishCurry], [mixVeg, bhindi, cabbage, alooGobi], [curd, raita, cucumber]]
        case (.balanced, .snack):
            [[sprouts, peanuts, c("dish:dhokla", "dhokla", .dhokla, 2)], [chaas, tea, coconut]]
        case (.balanced, .dinner):
            [[roti, c("dish:khichdi", "khichdi", .bowl, 1, step: 0.5)], [moongDal, dal, fishCurry],
             [lauki, mixVeg, c("dish:palak-paneer", "palak paneer", .katori, 1, step: 0.5, tags: [.dairy])], [salad]]

        // High-Protein
        case (.protein, .breakfast):
            [[c("dish:masala-omelette", "a masala omelette", .omelette, 1, tags: [.egg]), c("dish:besan-chilla", "besan chillas", .chilla, 2),
              c("pick:tofu-firm", "tofu bhurji", .g, 120, step: 20)],
             [c("pick:bread-whole-wheat", "whole-wheat toast", .slice, 2), roti], [greek, soyMilk]]
        case (.protein, .midMorning):
            // Food, never a protein powder or other supplement (7 Dec).
            [[greek, soyMilk, c("pick:chickpeas-boiled", "boiled chana", .g, 100, step: 25)],
             [banana, apple]]
        case (.protein, .lunch):
            [[roti, brownRice],
             [c("dish:chicken-tikka", "chicken tikka", .g, 150, step: 25, tags: [.meat]),
              c("dish:paneer-tikka", "paneer tikka", .g, 120, step: 20, tags: [.dairy]),
              c("pick:tofu-firm", "tofu tikka", .g, 150, step: 25),
              c("pick:soya-chunks-defatted-soy", "soya chunks", .g, 40, step: 10)],
             [dal, rajma, moongDal], [salad, cucumber]]
        case (.protein, .snack):
            [[c("pick:egg-boiled", "boiled eggs", .egg, 2, tags: [.egg]), sprouts, peanuts], [greek, chaas, coconut]]
        case (.protein, .dinner):
            [[roti],
             [chickenCurry, fishCurry, c("dish:palak-paneer", "palak paneer", .katori, 1, step: 0.5, tags: [.dairy]),
              c("dish:matar-paneer", "matar paneer", .katori, 1, step: 0.5, tags: [.dairy]), chole],
             [moongDal, dal], [salad]]

        // Lean Plate
        case (.lean, .breakfast):
            [[c("dish:besan-chilla", "besan chillas", .chilla, 2), c("dish:masala-omelette", "a masala omelette", .omelette, 1, tags: [.egg]),
              c("pick:oats-cooked-with-water", "oats", .g, 234, step: 30), c("dish:idli", "idlis", .idli, 2)],
             [curd, greek, soyMilk], [guava, apple, orange]]
        case (.lean, .midMorning):
            [[papaya, orange, apple], [chaas, tea]]
        case (.lean, .lunch):
            [[c("dish:roti", "a roti", .roti, 1), c("pick:rice-brown-cooked", "brown rice", .katori, 0.5, step: 0.5)],
             [dal, chickenCurry, rajma, moongDal], [mixVeg, bhindi, cabbage], [salad], [raita, curd]]
        case (.lean, .snack):
            [[sprouts, c("pick:egg-boiled", "boiled eggs", .egg, 2, tags: [.egg]), c("pick:peanuts-roasted", "roasted peanuts", .g, 20, step: 5)],
             [tea, coconut]]
        case (.lean, .dinner):
            [[c("dish:chicken-tikka", "chicken tikka", .g, 150, step: 25, tags: [.meat]),
              c("dish:paneer-tikka", "paneer tikka", .g, 120, step: 20, tags: [.dairy]),
              c("pick:tofu-firm", "grilled tofu", .g, 150, step: 25)],
             [c("pick:broccoli", "broccoli", .veg, 1, step: 0.5), c("pick:spinach-cooked", "spinach", .katori, 1, step: 0.5)], [moongDal]]

        // Endurance Fuel
        case (.fuel, .breakfast):
            [[c("pick:oats-dry", "oats", .g, 50, step: 10), c("dish:poha", "poha", .plate, 1.5, step: 0.5, tags: [.root]),
              c("dish:idli", "idlis", .idli, 4)],
             [c("pick:milk-toned-2", "milk", .glass, 1, tags: [.dairy]), soyMilk], [banana], [almonds]]
        case (.fuel, .midMorning):
            [[banana, c("pick:dates", "dates", .date, 3, scales: false), apple],
             [c("pick:bread-whole-wheat", "whole-wheat toast", .slice, 2)], [c("pick:peanut-butter", "peanut butter", .tbsp, 1)]]
        case (.fuel, .lunch):
            [[c("pick:rice-white-cooked", "rice", .katori, 1.5, step: 0.5), c("dish:veg-pulao", "veg pulao", .bowl, 1, step: 0.5), c("dish:roti", "rotis", .roti, 3)],
             [rajma, dal, chickenCurry, chole], [mixVeg, alooGobi], [curd, raita]]
        case (.fuel, .snack):
            [[c("pick:sweet-potato-boiled", "boiled sweet potato", .g, 150, step: 25, tags: [.root]), c("dish:dhokla", "dhokla", .dhokla, 3), banana],
             [coconut, chaas]]
        case (.fuel, .dinner):
            [[roti, rice], [dal, fishCurry, chickenCurry, rajma], [lauki, mixVeg], [curd, raita]]
        }
    }
}

// MARK: - The person's plan

/// The plan someone chose: saved as "diet.plan" (synced with the settings).
struct DietSettings: Codable, Hashable, Sendable {
    var kind: DietPlanKind
    var calories: Int
    var meals: Int
    var diet: Diet
    var started: Date

    static let key = "diet.plan"

    static func load(_ json: String) -> DietSettings? {
        guard let data = json.data(using: .utf8), !json.isEmpty else { return nil }
        return try? JSONDecoder().decode(DietSettings.self, from: data)
    }

    var json: String { (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }

    /// The person's diet from the profile (vegetarian when not said).
    @MainActor
    static var profileDiet: Diet { UserProfile.current.details.diet ?? .vegetarian }

    /// Their calorie target to the nearest 50.
    @MainActor
    static var target: Int { Int((Double(FitnessTargets.today.calories) / 50).rounded()) * 50 }
}

/// Today's swaps and what's been logged from the plan: saved as "diet.day", started afresh each day.
struct DietDayState: Codable, Hashable, Sendable {
    var day: String
    /// Part key ("lunch.1") → the choice picked instead of the first.
    var swaps: [String: Int] = [:]
    /// Part key → the food diary entry it logged.
    var logged: [String: String] = [:]

    static let key = "diet.day"

    static var today: String {
        let f = DateFormatter()
        f.calendar = Day.calendar
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: .now)
    }

    static func load(_ json: String) -> DietDayState {
        guard let data = json.data(using: .utf8), let state = try? JSONDecoder().decode(DietDayState.self, from: data), state.day == today
        else { return DietDayState(day: today) }
        return state
    }

    var json: String { (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) } ?? "" }
}

// MARK: - The day, worked out

struct PlannedItem: Identifiable, Hashable {
    /// "lunch.1": the meal and the part.
    let id: String
    let choice: DietChoice
    let food: FoodItem
    let grams: Double
    let nutrients: Nutrients
    /// The other choices the diet allows, by their index in the part.
    let alternatives: [(index: Int, choice: DietChoice)]

    static func == (a: PlannedItem, b: PlannedItem) -> Bool { a.id == b.id && a.choice == b.choice && a.grams == b.grams }
    func hash(into h: inout Hasher) { h.combine(id); h.combine(choice); h.combine(grams) }

    /// "2 rotis", "1½ katoris", "120 g".
    var portion: String { DietPlanner.portion(grams, choice.unit) }

    /// The name as the food diary shows it.
    var name: String { food.name }
}

struct PlannedMeal: Identifiable, Hashable {
    let meal: DietMeal
    let minute: Int
    let target: Double
    let items: [PlannedItem]

    var id: DietMeal { meal }
    var total: Nutrients { items.reduce(.zero) { $0 + $1.nutrients } }

    /// "Besan chillas with curd and guavas."
    var sentence: String {
        let words = items.map(\.choice.dish)
        guard let first = words.first else { return "" }
        let head = first.prefix(1).uppercased() + first.dropFirst()
        let rest = Array(words.dropFirst())
        switch rest.count {
        case 0: return head + "."
        case 1: return "\(head) with \(rest[0])."
        default: return "\(head) with \(rest.dropLast().joined(separator: ", ")) and \(rest.last!)."
        }
    }

    var time: String {
        var parts = DateComponents()
        parts.hour = minute / 60
        parts.minute = minute % 60
        let date = Day.calendar.date(from: parts) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }
}

enum DietPlanner {
    /// The everyday foods by id (built once).
    static let foods: [String: FoodItem] = Dictionary(FoodDatabase.all.filter { $0.tier == 1 }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

    /// The day for a plan: each meal's parts (the diet's first choice, or the swap), portioned so each meal comes
    /// close to its share of the calories and the day to the calories asked for. Portions move in whole steps
    /// (a roti, half a katori, 20 g of paneer): first a meal at a time, then the main meals (breakfast, lunch,
    /// dinner, each kept within 35% of its share) take up what the small fixed things (a banana, a glass of
    /// chaas) leave over. Within 3% of the day's calories for nearly every plan, diet and size; the screens show
    /// the real total either way.
    static func day(_ settings: DietSettings, swaps: [String: Int] = [:]) -> [PlannedMeal] {
        struct Pick {
            let key: String
            let choice: DietChoice
            let food: FoodItem
            let alternatives: [(index: Int, choice: DietChoice)]
            var units: Double
            func kcal(_ u: Double) -> Double { food.nutrients(grams: u * choice.unit.grams).calories }
        }
        struct Meal {
            let meal: DietMeal
            let share: Double
            let minute: Int
            var picks: [Pick]
            var kcal: Double { picks.reduce(0) { $0 + $1.kcal($1.units) } }
        }
        let calories = Double(settings.calories)
        var meals: [Meal] = DietMeal.plan(settings.meals).map { slot in
            let target = calories * slot.share
            var picks: [Pick] = []
            for (p, part) in settings.kind.parts(slot.meal).enumerated() {
                let allowed = part.enumerated().filter { settings.diet.allows($0.element.tags) && foods[$0.element.food] != nil }
                guard !allowed.isEmpty else { continue }
                let key = "\(slot.meal.rawValue).\(p)"
                let pick = allowed.first { $0.offset == swaps[key] } ?? allowed[0]
                guard let food = foods[pick.element.food] else { continue }
                picks.append(Pick(key: key, choice: pick.element, food: food,
                                  alternatives: allowed.filter { $0.offset != pick.offset }.map { ($0.offset, $0.element) },
                                  units: pick.element.base))
            }
            // A first guess: scale the staples together.
            let fixed = picks.filter { !$0.choice.scales }.reduce(0.0) { $0 + $1.kcal($1.units) }
            let flexible = picks.filter(\.choice.scales).reduce(0.0) { $0 + $1.kcal($1.units) }
            let factor = flexible > 0 ? min(3, max(0.3, (target - fixed) / flexible)) : 1
            for i in picks.indices where picks[i].choice.scales {
                let c = picks[i].choice
                picks[i].units = max(c.step, (c.base * factor / c.step).rounded() * c.step)
            }
            return Meal(meal: slot.meal, share: slot.share, minute: slot.minute, picks: picks)
        }

        /// The step (meal, food, new units) that brings `error` closest to zero, if any helps.
        func best(_ error: Double, in indices: [Int], band: Double?) -> (meal: Int, pick: Int, units: Double)? {
            var found: (score: Double, meal: Int, pick: Int, units: Double)?
            for m in indices {
                let mealKcal = meals[m].kcal
                for (i, pick) in meals[m].picks.enumerated() where pick.choice.scales {
                    for delta in [pick.choice.step, -pick.choice.step] {
                        let units = pick.units + delta
                        guard units >= pick.choice.step - 1e-9, units <= pick.choice.base * 4 + 1e-9 else { continue }
                        let change = pick.kcal(units) - pick.kcal(pick.units)
                        if let band, abs(mealKcal + change - calories * meals[m].share) > band * calories * meals[m].share { continue }
                        let score = abs(error - change)
                        if score < (found?.score ?? .infinity) { found = (score, m, i, units) }
                    }
                }
            }
            guard let found, found.score < abs(error) - 1e-6 else { return nil }
            return (found.meal, found.pick, found.units)
        }
        for m in meals.indices {
            for _ in 0..<30 {
                guard let step = best(calories * meals[m].share - meals[m].kcal, in: [m], band: nil) else { break }
                meals[step.meal].picks[step.pick].units = step.units
            }
        }
        let main = meals.indices.filter { [.breakfast, .lunch, .dinner].contains(meals[$0].meal) }
        for _ in 0..<40 {
            guard let step = best(calories - meals.reduce(0) { $0 + $1.kcal }, in: main, band: 0.35) else { break }
            meals[step.meal].picks[step.pick].units = step.units
        }

        return meals.map { meal in
            let items = meal.picks.map { pick -> PlannedItem in
                let grams = pick.units * pick.choice.unit.grams
                return PlannedItem(id: pick.key, choice: pick.choice, food: pick.food, grams: grams, nutrients: pick.food.nutrients(grams: grams),
                                   alternatives: pick.alternatives)
            }
            return PlannedMeal(meal: meal.meal, minute: meal.minute, target: calories * meal.share, items: items)
        }
    }

    /// The day's totals.
    static func totals(_ settings: DietSettings) -> Nutrients {
        day(settings).reduce(.zero) { $0 + $1.total }
    }

    static func portion(_ grams: Double, _ unit: PortionUnit) -> String {
        if unit == .g { return "\(Int(grams.rounded())) g" }
        let n = grams / unit.grams
        let whole = Int(n)
        let half = abs(n - Double(whole) - 0.5) < 0.01
        let count: String = half ? (whole == 0 ? "½" : "\(whole)½") : "\(Int(n.rounded()))"
        let word = (n <= 1 && !(half && whole >= 1)) ? unit.one : unit.many
        return "\(count) \(word)"
    }
}
