import Foundation
import UIKit
import Vision

// Food from outside the bundled list: a packaged food by its barcode (Open Food Facts), and a
// meal from a photo (on the iPhone first, Veya Health's server when it needs more). See DESIGN.md ›
// My Fitness › Food data.

/// Open Food Facts: the open database of packaged foods (ODbL), read by barcode. Only the
/// barcode leaves the iPhone. Its numbers are crowd-sourced, so they're checked before use: values
/// given only per serving are turned into per 100 g, and numbers no food can have (over 900 kcal or
/// over 100 g of protein, carbs and fat in 100 g) are turned away with a line saying so.
enum OpenFoodFacts {
    enum Lookup: Sendable {
        case found(FoodItem)
        /// Why there's nothing to log, in words for the person.
        case problem(String)
    }

    static func product(barcode: String) async -> FoodItem? {
        if case let .found(item) = await lookup(barcode: barcode) { return item }
        return nil
    }

    static func lookup(barcode: String) async -> Lookup {
        let code = barcode.filter(\.isNumber)
        guard code.count >= 8 else { return .problem("A barcode has 8 to 13 digits. Check the number, or scan it again.") }
        guard let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(code).json?fields=product_name,brands,nutriments,serving_size,serving_quantity") else {
            return .problem("That barcode can't be looked up. Search for the food by name instead.")
        }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("VeyaHealth/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .timedOut {
            return .problem("Open Food Facts is taking too long to answer. Try again in a moment, or use Quick add with the label's numbers.")
        } catch {
            return .problem("No connection to look up barcodes. Try again when you're online, or use Quick add with the label's numbers.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status != 404 else { return .problem("\(code) isn't in Open Food Facts yet. Search for it by name, or use Quick add with the label's numbers.") }
        guard status == 200,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let product = root["product"] as? [String: Any] else {
            return .problem("\(code) isn't in Open Food Facts yet. Search for it by name, or use Quick add with the label's numbers.")
        }
        let facts = product["nutriments"] as? [String: Any] ?? [:]
        func value(_ key: String) -> Double? {
            if let number = facts[key] as? NSNumber { return number.doubleValue }
            if let text = facts[key] as? String { return Double(text) }
            return nil
        }
        let quantity = (product["serving_quantity"] as? NSNumber)?.doubleValue ?? Double(product["serving_quantity"] as? String ?? "")
        let title = (product["product_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let brand = (product["brands"] as? String)?.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
        let name = [brand, title].filter { !$0.isEmpty }.joined(separator: " · ")

        // Per 100 g; or per serving turned into per 100 g when that's all the label gave.
        func per100(_ key: String) -> Double? {
            if let value = value("\(key)_100g") { return value }
            if let serving = value("\(key)_serving"), let quantity, quantity > 0 { return serving * 100 / quantity }
            return nil
        }
        // Energy in kcal, or in kJ when that's all there is.
        guard let kcal = per100("energy-kcal") ?? per100("energy").map({ $0 / 4.184 }), kcal > 0 else {
            return .problem("\(name.isEmpty ? code : name) has no calories in Open Food Facts. Use Quick add with the numbers on the label.")
        }
        let nutrients = Nutrients(
            calories: kcal, protein: per100("proteins") ?? 0, carbs: per100("carbohydrates") ?? 0, fat: per100("fat") ?? 0,
            fibre: per100("fiber") ?? 0, sugar: per100("sugars") ?? 0, sodium: (per100("sodium") ?? 0) * 1000,
            satFat: per100("saturated-fat") ?? 0
        )
        if let problem = implausible(nutrients) {
            return .problem("The numbers for \(name.isEmpty ? code : name) in Open Food Facts look wrong (\(problem)). Use Quick add with the numbers on the label.")
        }
        var servings: [FoodItem.Serving] = []
        if let quantity, quantity > 0, quantity <= FitnessLimits.grams.upperBound {
            let label = (product["serving_size"] as? String).map { "1 serving (\($0))" } ?? "1 serving"
            servings.append(FoodItem.Serving(grams: quantity, label: label))
        }
        servings.append(FoodItem.Serving(grams: 100, label: "100 g"))
        return .found(FoodItem(id: "off:\(code)", name: name.isEmpty ? "Barcode \(code)" : name, origin: .openFoodFacts, per100: nutrients, servings: servings))
    }

    /// What no food can have in 100 g, or nil when the numbers could be real.
    static func implausible(_ n: Nutrients) -> String? {
        if n.calories > 950 { return "over 900 kcal in 100 g" }
        if n.protein + n.carbs + n.fat > 105 { return "more than 100 g of protein, carbs and fat in 100 g" }
        if [n.protein, n.carbs, n.fat, n.sugar, n.fibre].contains(where: { $0 < 0 }) { return "a value below zero" }
        if n.sugar > n.carbs + 1 && n.carbs > 0 { return "more sugar than carbs" }
        return nil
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
/// when it isn't sure, or sees more than one food, Veya Health's server reads it with Claude.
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
        // 2. Veya Health's server (Claude), for mixed plates and dishes the classifier doesn't know.
        guard CareServer.isReachable else {
            return Reading(items: [], read: .none, note: "Couldn't tell what's on the plate here, and Veya Health's server can't be reached. Search for it instead.")
        }
        guard let jpeg = jpegData, let found = await CareServer.meal(jpeg) else {
            return Reading(items: [], read: .none, note: "Couldn't read this photo. Try another angle with the whole plate in view, or search for it.")
        }
        let items = found.compactMap(guess)
        return Reading(items: items, read: items.isEmpty ? .none : .server,
                       note: items.isEmpty ? "No food found in this photo." : "Read by Veya Health's server. Portions are estimates: check them.")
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
