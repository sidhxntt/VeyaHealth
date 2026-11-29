import Foundation
import HealthKit

// My Fitness and Apple Health, when the person turns it on (My Fitness › Settings):
// - food logged here is saved to Apple Health (calories, protein, carbs, fat, fibre, sugar,
//   sodium, saturated fat), and removed again when it's deleted here;
// - weigh-ins are saved there, and weigh-ins from a smart scale or another app come in;
// - food logged in other apps (MyFitnessPal, Cronometer…) shows on the day as "From other apps".
// Off by default: nothing is asked or shared until the switch is on. See DESIGN.md › My Fitness › Apple Health.

/// What's saved to Apple Health for one food: plain values, so it can cross to HealthKit's queue.
struct HealthFood: Sendable {
    let id: String
    let name: String
    let day: Date
    let nutrients: Nutrients
}

enum FitnessHealth {
    static let key = "fitness.healthSync"

    private static let store = HKHealthStore()

    static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) && isAvailable }

    /// The food values Apple Health keeps, with their units.
    private static var foodTypes: [(HKQuantityTypeIdentifier, HKUnit)] {
        [(.dietaryEnergyConsumed, .kilocalorie()), (.dietaryProtein, .gram()), (.dietaryCarbohydrates, .gram()), (.dietaryFatTotal, .gram()),
         (.dietaryFiber, .gram()), (.dietarySugar, .gram()), (.dietarySodium, .gramUnit(with: .milli)), (.dietaryFatSaturated, .gram())]
    }

    private static func value(_ identifier: HKQuantityTypeIdentifier, in n: Nutrients) -> Double {
        switch identifier {
        case .dietaryEnergyConsumed: n.calories
        case .dietaryProtein: n.protein
        case .dietaryCarbohydrates: n.carbs
        case .dietaryFatTotal: n.fat
        case .dietaryFiber: n.fibre
        case .dietarySugar: n.sugar
        case .dietarySodium: n.sodium
        default: n.satFat
        }
    }

    private static func set(_ identifier: HKQuantityTypeIdentifier, _ value: Double, in n: inout Nutrients) {
        switch identifier {
        case .dietaryEnergyConsumed: n.calories = value
        case .dietaryProtein: n.protein = value
        case .dietaryCarbohydrates: n.carbs = value
        case .dietaryFatTotal: n.fat = value
        case .dietaryFiber: n.fibre = value
        case .dietarySugar: n.sugar = value
        case .dietarySodium: n.sodium = value
        default: n.satFat = value
        }
    }

    private static var quantityTypes: Set<HKQuantityType> {
        Set(foodTypes.map { HKQuantityType($0.0) } + [HKQuantityType(.bodyMass), HKQuantityType(.bodyFatPercentage)])
    }

    /// Asks once for reading and writing food and weight. True when the sheet was shown and answered.
    static func connect() async -> Bool {
        guard isAvailable else { return false }
        let types = quantityTypes
        do {
            try await store.requestAuthorization(toShare: types, read: types)
            return true
        } catch {
            return false
        }
    }

    // MARK: Food

    static func save(_ food: HealthFood) async {
        guard isOn else { return }
        var samples: [HKQuantitySample] = []
        for (identifier, unit) in foodTypes {
            let amount = value(identifier, in: food.nutrients)
            guard amount > 0 else { continue }
            let metadata: [String: Any] = [
                HKMetadataKeyFoodType: food.name,
                HKMetadataKeySyncIdentifier: "veyawell.food.\(food.id).\(identifier.rawValue)",
                HKMetadataKeySyncVersion: Int(Date.now.timeIntervalSince1970),
            ]
            samples.append(HKQuantitySample(type: HKQuantityType(identifier), quantity: HKQuantity(unit: unit, doubleValue: amount),
                                            start: food.day, end: food.day, metadata: metadata))
        }
        guard !samples.isEmpty else { return }
        try? await store.save(samples)
    }

    static func deleteFood(id: String) async {
        guard isOn else { return }
        for (identifier, _) in foodTypes {
            let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: ["veyawell.food.\(id).\(identifier.rawValue)"])
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                store.deleteObjects(of: HKQuantityType(identifier), predicate: predicate) { _, _, _ in done.resume() }
            }
        }
    }

    /// What other apps logged on a day (VeyaWell's own samples left out); nil with nothing there.
    static func otherAppsFood(on day: Date) async -> Nutrients? {
        guard isOn else { return nil }
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start
        let inDay = HKQuery.predicateForSamples(withStart: start, end: end)
        let notOurs = NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: HKSource.default()))
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [inDay, notOurs])
        var total = Nutrients()
        var found = false
        for (identifier, unit) in foodTypes {
            let descriptor = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(identifier), predicate: predicate), options: .cumulativeSum)
            guard let sum = try? await descriptor.result(for: store)?.sumQuantity() else { continue }
            let amount = sum.doubleValue(for: unit)
            guard amount > 0 else { continue }
            found = true
            set(identifier, amount, in: &total)
        }
        return found ? total : nil
    }

    // MARK: Weight

    static func save(weightKg: Double, bodyFat: Double?, on day: Date, id: String) async {
        guard isOn else { return }
        var samples = [HKQuantitySample(type: HKQuantityType(.bodyMass), quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: weightKg),
                                        start: day, end: day, metadata: [HKMetadataKeySyncIdentifier: "veyawell.weight.\(id)", HKMetadataKeySyncVersion: 1])]
        if let bodyFat {
            samples.append(HKQuantitySample(type: HKQuantityType(.bodyFatPercentage), quantity: HKQuantity(unit: .percent(), doubleValue: bodyFat / 100),
                                            start: day, end: day, metadata: [HKMetadataKeySyncIdentifier: "veyawell.bodyfat.\(id)", HKMetadataKeySyncVersion: 1]))
        }
        try? await store.save(samples)
    }

    /// Weigh-ins from other apps and smart scales in the last 90 days: (sample id, day, kg).
    static func otherWeighIns() async -> [(id: String, day: Date, kg: Double)] {
        guard isOn else { return [] }
        let since = Calendar.current.date(byAdding: .day, value: -90, to: .now) ?? .now
        let notOurs = NSCompoundPredicate(notPredicateWithSubpredicate: HKQuery.predicateForObjects(from: HKSource.default()))
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [HKQuery.predicateForSamples(withStart: since, end: nil), notOurs])
        let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(.bodyMass), predicate: predicate)],
                                                 sortDescriptors: [SortDescriptor(\.startDate)], limit: 200)
        guard let samples = try? await descriptor.result(for: store) else { return [] }
        return samples.map { (id: $0.uuid.uuidString, day: $0.startDate, kg: $0.quantity.doubleValue(for: .gramUnit(with: .kilo))) }
    }
}
