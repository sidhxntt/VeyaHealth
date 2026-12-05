import Foundation

// The food list behind Food and Calories, shipped in the app (Resources/Foods.json) so search
// works offline and on the iPhone:
// - USDA FoodData Central, SR Legacy (public domain): about 8,250 foods, per 100 g.
// - Common foods picked out of it under everyday names and Indian portions ("1 katori").
// - Indian dishes worked out from standard home recipes with the same USDA ingredients
//   (dal, roti, idli, biryani…), fried foods with the oil they soak up. Estimates: recipes vary
//   from kitchen to kitchen, so each dish carries its cooking fat for the oil and ghee adjuster.
// Packaged foods come from Open Food Facts by barcode (see FoodLookup.swift).
// Rebuild with client/scripts/foods/build.py. See DESIGN.md › My Fitness › Food data.

/// One food, with its nutrients per 100 g and its usual portions.
struct FoodItem: Identifiable, Hashable, Sendable {
    struct Serving: Hashable, Sendable {
        let grams: Double
        let label: String
    }

    enum Origin: String, Sendable {
        /// USDA SR Legacy.
        case usda
        /// Worked out from a standard recipe.
        case recipe
        /// Open Food Facts (a packaged food's label).
        case openFoodFacts
        /// Read from a photo.
        case photo
        /// The person's own recipe (My recipes).
        case mine

        var credit: String {
            switch self {
            case .usda: "USDA FoodData Central"
            case .recipe: "Estimated from a standard recipe (USDA ingredients)"
            case .openFoodFacts: "Open Food Facts (the pack's label)"
            case .photo: "Estimated from your photo"
            case .mine: "Your recipe"
            }
        }
    }

    let id: String
    let name: String
    /// Other names to find it by ("chawal bhaat").
    let aliases: String
    let origin: Origin
    /// 1 for the everyday picks and dishes, 2 for the full USDA list.
    let tier: Int
    let per100: Nutrients
    let servings: [Serving]
    /// For a dish: grams of oil, ghee and butter cooked into 100 g of it, and how much of that fat
    /// is saturated (0…1). 0 when it has none to adjust.
    let addedFat100: Double
    let addedFatSat: Double
    /// Lowercased name and aliases, for search.
    let haystack: String

    init(id: String, name: String, aliases: String = "", origin: Origin, tier: Int = 1, per100: Nutrients, servings: [Serving],
         addedFat100: Double = 0, addedFatSat: Double = 0) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.origin = origin
        self.tier = tier
        self.per100 = per100
        self.servings = servings
        self.addedFat100 = addedFat100
        self.addedFatSat = addedFatSat
        haystack = (name + " " + aliases).lowercased()
    }

    /// What `grams` of it adds up to.
    func nutrients(grams: Double) -> Nutrients { per100.scaled(grams / 100) }

    /// What `grams` adds up to with the cooking fat at `oil` × the recipe's (0 none, 0.5 less, 1 usual,
    /// 1.5 more). Fat is 9 kcal a gram; the dish's other nutrients don't change.
    func nutrients(grams: Double, oil: Double) -> Nutrients {
        var n = nutrients(grams: grams)
        guard addedFat100 > 0, oil != 1 else { return n }
        let change = addedFat100 * grams / 100 * (oil - 1)
        n.fat = max(0, n.fat + change)
        n.satFat = max(0, n.satFat + change * addedFatSat)
        n.calories = max(0, n.calories + change * 9)
        return n
    }

    /// The first usual portion, or 100 g.
    var defaultServing: Serving { servings.first ?? Serving(grams: 100, label: "100 g") }

    static func == (a: FoodItem, b: FoodItem) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum FoodDatabase {
    /// Every food, loaded once on first use (about 1.7 MB of JSON; call `warmUp` early).
    static let all: [FoodItem] = load()

    /// Loads the list in the background, so the first search doesn't wait.
    static func warmUp() {
        Task.detached(priority: .utility) { _ = FoodDatabase.all.count }
    }

    static func item(_ id: String) -> FoodItem? { all.first { $0.id == id } }

    /// Foods whose name or other names have every word of the query (as the start of a word),
    /// everyday picks and dishes first, then shorter, simpler names.
    static func search(_ query: String, limit: Int = 40) -> [FoodItem] {
        let words = query.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        var scored: [(score: Double, item: FoodItem)] = []
        for item in all {
            let hay = item.haystack
            var matched = true
            var score: Double = 0
            for word in words {
                if hay.hasPrefix(word) { score += 6 } else if hay.contains(" " + word) || hay.contains("," + word) || hay.contains("(" + word) {
                    score += 3
                } else {
                    matched = false
                    break
                }
            }
            guard matched else { continue }
            if item.tier == 1 { score += 20 }
            if item.name.lowercased().hasPrefix(words[0]) { score += 4 }
            // Cooked and plain beat raw, dry and branded for everyday logging.
            if hay.contains("raw") && !words.contains("raw") { score -= 2 }
            if item.name.uppercased() == item.name { score -= 3 }
            score -= Double(item.name.count) / 40
            scored.append((score, item))
        }
        return scored.sorted { $0.score > $1.score }.prefix(limit).map(\.item)
    }

    /// The best everyday match for a word (a photo's label, a server's guess), or nil.
    static func bestMatch(_ name: String) -> FoodItem? {
        search(name, limit: 5).first
    }

    // MARK: Loading

    private static func load() -> [FoodItem] {
        guard let url = Bundle.main.url(forResource: "Foods", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["foods"] as? [[String: Any]] else { return [] }
        return rows.compactMap(parse)
    }

    private static func parse(_ row: [String: Any]) -> FoodItem? {
        guard let id = row["i"] as? String, let name = row["n"] as? String else { return nil }
        func n(_ key: String) -> Double { (row[key] as? NSNumber)?.doubleValue ?? 0 }
        let per100 = Nutrients(calories: n("k"), protein: n("p"), carbs: n("c"), fat: n("f"), fibre: n("fi"), sugar: n("su"), sodium: n("na"), satFat: n("sf"))
        let servings: [FoodItem.Serving] = (row["v"] as? [[Any]] ?? []).compactMap { pair in
            guard pair.count == 2, let grams = (pair[0] as? NSNumber)?.doubleValue, let label = pair[1] as? String, grams > 0 else { return nil }
            return FoodItem.Serving(grams: grams, label: label)
        }
        let origin: FoodItem.Origin = (row["s"] as? String) == "recipe" ? .recipe : .usda
        return FoodItem(id: id, name: name, aliases: row["a"] as? String ?? "", origin: origin, tier: (row["t"] as? NSNumber)?.intValue ?? 2, per100: per100, servings: servings,
                        addedFat100: n("ao"), addedFatSat: n("asf"))
    }
}
