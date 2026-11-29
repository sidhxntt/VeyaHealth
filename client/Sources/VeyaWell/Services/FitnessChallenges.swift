import Foundation
import SwiftData

/// The fitness challenges that check themselves from the food log: Log Every Meal, No Added Sugar,
/// No Fried Food and Kitchen Closed After 9. Each is a ready-made Your Own Challenge (see
/// `PresetChallenge.fitness`); this fills in its days so there's nothing to tick. A day you answered
/// yourself is never changed. See DESIGN.md › My Fitness › Challenges.
@MainActor
enum FitnessChallenges {
    enum Rule {
        /// Breakfast, lunch and dinner all logged. Kept as soon as the third is in.
        case logEveryMeal
        /// No sweets, mithai, sugary drinks or sugar in chai. Judged once the day is over.
        case noAddedSugar
        /// Nothing deep-fried. Judged once the day is over.
        case noFriedFood
        /// Nothing eaten from 9 PM. Judged once the day is over.
        case kitchenClosed
    }

    static func rule(for title: String) -> Rule? {
        switch title {
        case PresetChallenge.logEveryMeal: .logEveryMeal
        case PresetChallenge.noAddedSugar: .noAddedSugar
        case PresetChallenge.noFriedFood: .noFriedFood
        case PresetChallenge.kitchenClosed: .kitchenClosed
        default: nil
        }
    }

    /// Fills in the days of every running self-checking challenge. Call after food changes and when
    /// the app opens.
    static func run(in context: ModelContext) {
        let challenges = (try? context.fetch(FetchDescriptor<PersonalChallenge>())) ?? []
        let running = challenges.filter { $0.kind == .custom && $0.outcome == .active && rule(for: $0.title) != nil }
        guard !running.isEmpty else { return }
        let foods = ((try? context.fetch(FetchDescriptor<FoodEntry>())) ?? []).map(\.snapshot)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        var changed = false
        for challenge in running {
            guard let rule = rule(for: challenge.title) else { continue }
            var day = challenge.startDate
            let last = min(today, challenge.endDate)
            while day <= last {
                if challenge.log(on: day) == nil,
                   let kept = verdict(rule, foods: foods.filter { calendar.isDate($0.day, inSameDayAs: day) }, isToday: day == today) {
                    challenge.record(kept: kept, on: day, in: context)
                    changed = true
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        if changed {
            try? context.save()
            for challenge in running { ChallengeReminders.schedule(challenge) }
        }
    }

    /// Kept, slipped, or nil while it can't be told yet (today, or too little logged to judge).
    static func verdict(_ rule: Rule, foods: [FoodSnap], isToday: Bool) -> Bool? {
        let meals = Set(foods.map(\.meal)).intersection([.breakfast, .lunch, .dinner]).count
        switch rule {
        case .logEveryMeal:
            // Only ever kept: a day without all three stays open, and counts as missed when it's over.
            return meals == 3 ? true : nil
        case .noAddedSugar, .noFriedFood, .kitchenClosed:
            // A day is judged once it's over, and only when at least two meals were logged.
            guard !isToday, meals >= 2 else { return nil }
            switch rule {
            case .noAddedSugar: return !foods.contains(where: isSweet)
            case .noFriedFood: return !foods.contains(where: isFried)
            default: return !foods.contains { Calendar.current.component(.hour, from: $0.day) >= 21 }
            }
        }
    }

    // MARK: What counts

    private static let sweetIDs: Set<String> = [
        "dish:kheer", "dish:sooji-halwa", "dish:jalebi", "dish:besan-ladoo", "dish:gulab-jamun", "dish:rasgulla", "dish:lassi",
        "dish:chai", "dish:filter-coffee",
        "pick:sugar", "pick:jaggery-estimate-brown-sugar", "pick:honey", "pick:jam", "pick:dark-chocolate", "pick:milk-chocolate",
        "pick:ice-cream-vanilla", "pick:biscuits-butter", "pick:biscuits-plain-graham", "pick:cake", "pick:cola", "pick:orange-juice",
        "pick:apple-juice", "pick:granola-bar",
    ]

    private static let sweetWords = ["sweet", "sugar", "mithai", "chocolate", "candy", "candies", "cake", "cookie", "biscuit", "ice cream",
                                     "soda", "cola", "juice", "syrup", "dessert", "halwa", "ladoo", "laddu", "barfi", "burfi", "jalebi",
                                     "jamun", "rasgulla", "kheer", "payasam", "pastry", "doughnut", "donut"]

    /// Fruit, milk and curd: their sugar is their own.
    private static let naturalSugarIDs: Set<String> = [
        "pick:banana", "pick:apple", "pick:orange", "pick:mango", "pick:grapes", "pick:papaya", "pick:watermelon", "pick:muskmelon",
        "pick:guava", "pick:pomegranate", "pick:pineapple", "pick:strawberries", "pick:chikoo", "pick:jackfruit", "pick:litchi",
        "pick:kiwi", "pick:pear", "pick:dates", "pick:raisins", "pick:milk-whole", "pick:milk-toned-2", "pick:milk-skimmed",
        "pick:curd-dahi", "pick:greek-yogurt", "pick:greek-yogurt-low-fat", "pick:coconut-water", "pick:sweet-potato-boiled",
    ]

    static func isSweet(_ food: FoodSnap) -> Bool {
        if sweetIDs.contains(food.foodID) { return true }
        let name = food.name.lowercased()
        let notSweets = ["unsweetened", "no sugar", "sugar free", "sugar-free", "sweet corn", "corn, sweet", "sweet potato", "lemon juice", "lime juice"]
        if notSweets.contains(where: { name.contains($0) }) { return false }
        let words = name.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        let named = sweetWords.contains { word in word.contains(" ") ? name.contains(word) : words.contains { $0.hasPrefix(word) } }
        if named && !naturalSugarIDs.contains(food.foodID) { return true }
        // Anything else with a lot of sugar that isn't fruit or dairy: a packaged sweet, a sweet drink.
        return food.nutrients.sugar >= 8 && !naturalSugarIDs.contains(food.foodID) && !food.foodID.hasPrefix("dish:")
    }

    private static let friedIDs: Set<String> = [
        "dish:samosa", "dish:pakora", "dish:puri", "dish:bhatura", "dish:medu-vada", "dish:vada-pav", "dish:jalebi", "dish:pani-puri",
        "dish:bhel", "dish:aloo-tikki", "pick:potato-chips",
    ]

    private static let friedWords = ["fried", "fries", "chips", "crisps", "pakora", "pakoda", "bhaji", "bhajiya", "vada", "wada",
                                     "samosa", "puri", "poori", "bhatura", "kachori", "namkeen", "sev", "mixture", "tempura",
                                     "doughnut", "donut", "fritter"]

    /// Deep-fried: a fried egg or fried rice (a little oil in a pan) doesn't count.
    static func isFried(_ food: FoodSnap) -> Bool {
        if friedIDs.contains(food.foodID) { return true }
        let name = food.name.lowercased()
        if ["air-popped", "air fried", "baked", "fried rice", "egg, fried", "stir", "without pakora", "pav bhaji"].contains(where: { name.contains($0) }) { return false }
        let words = name.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        return friedWords.contains { word in words.contains { $0 == word || ($0.hasPrefix(word) && word.count >= 5) } }
    }
}
