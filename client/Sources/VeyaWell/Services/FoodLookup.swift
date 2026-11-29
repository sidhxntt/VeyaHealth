import Foundation
import UIKit
import Vision

// Food from outside the bundled list: a packaged food by its barcode (Open Food Facts), and a
// meal from a photo (on the iPhone first, VeyaWell's server when it needs more). See DESIGN.md ›
// My Fitness › Food data.

/// Open Food Facts: the open database of packaged foods (ODbL), read by barcode. Only the
/// barcode leaves the iPhone. Nil when it isn't there, it has no calories, or it can't be reached.
enum OpenFoodFacts {
    static func product(barcode: String) async -> FoodItem? {
        let code = barcode.filter(\.isNumber)
        guard code.count >= 8, let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=product_name,brands,nutriments,serving_size,serving_quantity") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("VeyaWell/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let product = root["product"] as? [String: Any],
              let facts = product["nutriments"] as? [String: Any] else { return nil }
        func value(_ key: String) -> Double? {
            if let number = facts[key] as? NSNumber { return number.doubleValue }
            if let text = facts[key] as? String { return Double(text) }
            return nil
        }
        // Energy in kcal, or in kJ when that's all there is.
        guard let kcal = value("energy-kcal_100g") ?? value("energy_100g").map({ $0 / 4.184 }) else { return nil }
        let per100 = Nutrients(
            calories: kcal, protein: value("proteins_100g") ?? 0, carbs: value("carbohydrates_100g") ?? 0, fat: value("fat_100g") ?? 0,
            fibre: value("fiber_100g") ?? 0, sugar: value("sugars_100g") ?? 0, sodium: (value("sodium_100g") ?? 0) * 1000,
            satFat: value("saturated-fat_100g") ?? 0
        )
        let title = (product["product_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let brand = (product["brands"] as? String)?.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        let name = [brand, title].filter { !$0.isEmpty }.joined(separator: " · ")
        var servings: [FoodItem.Serving] = []
        let quantity = (product["serving_quantity"] as? NSNumber)?.doubleValue ?? Double(product["serving_quantity"] as? String ?? "")
        if let quantity, quantity > 0 {
            let label = (product["serving_size"] as? String).map { "1 serving (\($0))" } ?? "1 serving"
            servings.append(FoodItem.Serving(grams: quantity, label: label))
        }
        servings.append(FoodItem.Serving(grams: 100, label: "100 g"))
        return FoodItem(id: "off:\(code)", name: name.isEmpty ? "Barcode \(code)" : name, origin: .openFoodFacts, per100: per100, servings: servings)
    }
}

/// One food read from a photo of a meal, for the person to check before it's logged.
struct MealGuess: Identifiable, Hashable, Sendable {
    let id = UUID()
    var name: String
    var grams: Double
    /// Per 100 g.
    var per100: Nutrients
    /// The food list's entry, when it matched one.
    var foodID: String

    var nutrients: Nutrients { per100.scaled(grams / 100) }
}

/// Reads a meal photo: Apple's on-device image classifier first (nothing leaves the iPhone);
/// when it isn't sure, or sees more than one food, VeyaWell's server reads it with Claude.
enum MealPhotoReader {
    enum Where: Sendable { case iPhone, server, none }

    struct Reading: Sendable {
        let items: [MealGuess]
        let read: Where
        /// A line about how it was read, or why nothing was found.
        let note: String
    }

    @MainActor
    static func read(_ image: UIImage) async -> Reading {
        let small = resized(image, maxSide: 1024)
        // 1. On the iPhone.
        let jpegData = small.jpegData(compressionQuality: 0.7)
        if let jpegData {
            let labels = await classify(jpegData)
            if let local = matchOnDevice(labels) {
                return Reading(items: [local], read: .iPhone, note: "Recognised on your iPhone. Check the portion.")
            }
        }
        // 2. VeyaWell's server (Claude), for mixed plates and dishes the classifier doesn't know.
        guard CareServer.isReachable else {
            return Reading(items: [], read: .none, note: "Couldn't tell what's on the plate here, and VeyaWell's server can't be reached. Search for it instead.")
        }
        guard let jpeg = jpegData, let found = await CareServer.meal(jpeg) else {
            return Reading(items: [], read: .none, note: "Couldn't read this photo. Try another angle with the whole plate in view, or search for it.")
        }
        let items = found.compactMap(guess)
        return Reading(items: items, read: items.isEmpty ? .none : .server,
                       note: items.isEmpty ? "No food found in this photo." : "Read by VeyaWell's server. Portions are estimates: check them.")
    }

    /// The server's item, with the food list's numbers when the name matches an everyday food.
    private static func guess(_ row: JSON) -> MealGuess? {
        guard let name = (row["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        let grams = max(1, (row["grams"] as? NSNumber)?.doubleValue ?? 100)
        func n(_ key: String) -> Double { (row[key] as? NSNumber)?.doubleValue ?? 0 }
        let total = Nutrients(calories: n("calories"), protein: n("protein"), carbs: n("carbs"), fat: n("fat"),
                              fibre: n("fibre"), sugar: n("sugar"), sodium: n("sodium"), satFat: n("sat_fat"))
        if let match = FoodDatabase.bestMatch(name), match.tier == 1 {
            return MealGuess(name: match.name, grams: grams, per100: match.per100, foodID: match.id)
        }
        guard total.calories > 0 else { return nil }
        return MealGuess(name: name, grams: grams, per100: total.scaled(100 / grams), foodID: "")
    }

    /// One confident food label that's on the food list, with its usual portion.
    private static func matchOnDevice(_ labels: [(String, Float)]) -> MealGuess? {
        let generic: Set<String> = ["food", "dish", "meal", "plate", "tableware", "dishware", "cuisine", "produce", "fruit", "vegetable", "dessert", "baked_goods", "snack", "drink", "beverage", "bowl", "table"]
        let foods = labels.filter { !generic.contains($0.0) && $0.1 >= 0.35 }
        // Only one clear food: two or more close together means a mixed plate.
        guard let top = foods.first, top.1 >= 0.6 else { return nil }
        if foods.count > 1, foods[1].1 > top.1 * 0.6 { return nil }
        let word = top.0.replacingOccurrences(of: "_", with: " ")
        guard let item = FoodDatabase.bestMatch(word), item.tier == 1 else { return nil }
        return MealGuess(name: item.name, grams: item.defaultServing.grams, per100: item.per100, foodID: item.id)
    }

    /// Apple's image classifier, off the main thread: labels with their confidence, best first.
    private static func classify(_ image: Data) async -> [(String, Float)] {
        await Task.detached(priority: .userInitiated) { () -> [(String, Float)] in
            let request = VNClassifyImageRequest()
            let handler = VNImageRequestHandler(data: image)
            do {
                try handler.perform([request])
            } catch {
                return []
            }
            return (request.results ?? [])
                .filter { $0.confidence > 0.1 }
                .sorted { $0.confidence > $1.confidence }
                .prefix(8)
                .map { ($0.identifier, $0.confidence) }
        }.value
    }

    @MainActor
    private static func resized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let size = image.size
        let scale = min(1, maxSide / max(size.width, size.height))
        guard scale < 1 else { return image }
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
    }
}
