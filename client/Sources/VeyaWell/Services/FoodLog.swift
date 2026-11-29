import Foundation
import SwiftData

/// Saving and removing food and weigh-ins in one place: the store (which syncs), the cache the
/// checks and Care+ read, and Apple Health when it's on.
@MainActor
enum FoodLog {
    static func add(_ entry: FoodEntry, in context: ModelContext) {
        context.insert(entry)
        try? context.save()
        FitnessCache.refresh(in: context)
        FitnessChallenges.run(in: context)
        let food = HealthFood(id: entry.syncID, name: entry.name, day: entry.day, nutrients: entry.nutrients)
        Task { await FitnessHealth.save(food) }
    }

    static func update(_ entry: FoodEntry, in context: ModelContext) {
        try? context.save()
        FitnessCache.refresh(in: context)
        FitnessChallenges.run(in: context)
        let food = HealthFood(id: entry.syncID, name: entry.name, day: entry.day, nutrients: entry.nutrients)
        Task {
            await FitnessHealth.deleteFood(id: food.id)
            await FitnessHealth.save(food)
        }
    }

    static func delete(_ entry: FoodEntry, in context: ModelContext) {
        let id = entry.syncID
        context.delete(entry)
        try? context.save()
        FitnessCache.refresh(in: context)
        FitnessChallenges.run(in: context)
        Task { await FitnessHealth.deleteFood(id: id) }
    }

    /// The same food again, now (from Recent, or "Log again").
    static func again(_ food: FoodSnap, meal: MealSlot, on day: Date, in context: ModelContext) {
        add(FoodEntry(day: day, meal: meal, name: food.name, foodID: food.foodID, grams: food.grams, portion: food.portion,
                      nutrients: food.nutrients, source: food.source), in: context)
    }

    // MARK: Weight

    static func addWeight(kg: Double, bodyFat: Double?, waistCm: Double?, on day: Date, in context: ModelContext) {
        let entry = WeightEntry(day: day, kg: kg, bodyFat: bodyFat, waistCm: waistCm)
        context.insert(entry)
        try? context.save()
        // The latest weigh-in is the profile's weight too, so targets and BMI follow it.
        let latest = (try? context.fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.day, order: .reverse)])))?.first
        if let latest, latest.syncID == entry.syncID {
            UserDefaults.standard.set(kg, forKey: ProfileKeys.weightKg)
        }
        FitnessCache.refresh(in: context)
        let id = entry.syncID
        Task { await FitnessHealth.save(weightKg: kg, bodyFat: bodyFat, on: day, id: id) }
    }

    static func delete(_ entry: WeightEntry, in context: ModelContext) {
        context.delete(entry)
        try? context.save()
        FitnessCache.refresh(in: context)
    }

    /// Brings in weigh-ins from a smart scale or another app (Apple Health), once each.
    static func importWeights(in context: ModelContext) async {
        guard FitnessHealth.isOn else { return }
        let found = await FitnessHealth.otherWeighIns()
        guard !found.isEmpty else { return }
        let known = Set(((try? context.fetch(FetchDescriptor<WeightEntry>())) ?? []).map(\.externalID).filter { !$0.isEmpty })
        var added = 0
        for item in found where !known.contains(item.id) {
            context.insert(WeightEntry(day: item.day, kg: item.kg, source: "health", externalID: item.id))
            added += 1
        }
        guard added > 0 else { return }
        try? context.save()
        if let latest = (try? context.fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.day, order: .reverse)])))?.first {
            UserDefaults.standard.set(latest.kg, forKey: ProfileKeys.weightKg)
        }
        FitnessCache.refresh(in: context)
    }
}
