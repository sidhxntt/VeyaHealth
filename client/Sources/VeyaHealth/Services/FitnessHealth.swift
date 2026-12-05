import Foundation
import HealthKit

// My Fitness and Apple Health, when the person turns it on (My Fitness › Settings):
// - food logged here is saved to Apple Health (calories, protein, carbs, fat, fibre, sugar,
//   sodium, saturated fat), and removed again when it's deleted here;
// - weigh-ins are saved there, and weigh-ins from a smart scale or another app come in;
// - food logged in other apps (MyFitnessPal, Cronometer…) shows on the day as "From other apps".
// Off by default: nothing is asked or shared until the switch is on. See DESIGN.md › My Fitness › Apple Health.
//
// iOS never says whether reading was refused, but it does say whether saving was: `shareStatus` reads
// that, and a failed save or delete is kept as `problem` (this iPhone only) for My Fitness › Settings to
// show. Deleting food or a weigh-in here deletes Veya Health's copy in Apple Health whenever saving is
// still allowed, even with the switch turned off since.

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

    /// This iPhone only: the last thing that went wrong with Apple Health, in words; cleared by a save that works.
    static let problemKey = "fitness.healthProblem"

    static var problem: String? { UserDefaults.standard.string(forKey: problemKey).flatMap { $0.isEmpty ? nil : $0 } }

    private static func note(_ problem: String?) {
        if let problem { UserDefaults.standard.set(problem, forKey: problemKey) } else { UserDefaults.standard.removeObject(forKey: problemKey) }
    }

    /// Whether Veya Health may save food and weight.
    enum ShareStatus: Sendable { case notAsked, allowed, refused, partly }

    static var shareStatus: ShareStatus {
        guard isAvailable else { return .refused }
        let statuses = [HKQuantityType(.dietaryEnergyConsumed), HKQuantityType(.bodyMass)].map { store.authorizationStatus(for: $0) }
        if statuses.allSatisfy({ $0 == .notDetermined }) { return .notAsked }
        if statuses.allSatisfy({ $0 == .sharingAuthorized }) { return .allowed }
        if statuses.allSatisfy({ $0 != .sharingAuthorized }) { return .refused }
        return .partly
    }

    /// May still delete what Veya Health saved, switch on or not.
    private static var canDelete: Bool { isAvailable && shareStatus != .refused && shareStatus != .notAsked }

    /// Veya Health's own sync identifiers, under the app's current and earlier names.
    private static func ids(_ kind: String, _ id: String) -> [String] { ["veyahealth.\(kind).\(id)", "veyawell.\(kind).\(id)"] }

    static let refusedText = "Apple Health isn't letting Veya Health save food or weight. In the Settings app, open Health › Data Access & Devices › Veya Health and turn them on."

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

    /// Asks once for reading and writing food and weight, then says what was allowed. Reading can't be
    /// checked (iOS keeps that private), saving can: refused comes back as `.refused`.
    static func connect() async -> ShareStatus {
        guard isAvailable else { return .refused }
        let types = quantityTypes
        do {
            try await store.requestAuthorization(toShare: types, read: types)
        } catch {
            note("Apple Health couldn't be asked just now. Try again in a moment.")
            return .notAsked
        }
        let status = shareStatus
        note(status == .refused ? refusedText : status == .partly ? "Apple Health lets Veya Health save only some of food and weight. Settings › Health › Data Access & Devices › Veya Health turns the rest on." : nil)
        return status
    }

    /// Saves, keeping what went wrong (or clearing it when it worked).
    private static func put(_ samples: [HKQuantitySample], what: String) async {
        guard !samples.isEmpty else { return }
        do {
            try await store.save(samples)
            note(nil)
        } catch {
            let refused = (error as? HKError)?.code == .errorAuthorizationDenied || shareStatus == .refused
            note(refused ? refusedText : "\(what) couldn't be saved to Apple Health. It's safe in Veya Health; it'll go to Apple Health next time it's changed.")
        }
    }

    private static func delete(_ type: HKQuantityType, syncIDs: [String]) async {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: syncIDs)
        let failed = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            store.deleteObjects(of: type, predicate: predicate) { ok, _, error in
                done.resume(returning: !ok && (error as? HKError)?.code != .errorNoData)
            }
        }
        if failed { note("A deleted entry's copy couldn't be removed from Apple Health. You can delete it in the Health app.") }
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
                HKMetadataKeySyncIdentifier: "veyahealth.food.\(food.id).\(identifier.rawValue)",
                HKMetadataKeySyncVersion: Int(Date.now.timeIntervalSince1970),
            ]
            samples.append(HKQuantitySample(type: HKQuantityType(identifier), quantity: HKQuantity(unit: unit, doubleValue: amount),
                                            start: food.day, end: food.day, metadata: metadata))
        }
        await put(samples, what: "\(food.name)")
    }

    /// Removes Veya Health's copy of a food from Apple Health. Runs whenever saving is still allowed,
    /// so a food deleted after the switch went off doesn't stay behind there.
    static func deleteFood(id: String) async {
        guard canDelete else { return }
        for (identifier, _) in foodTypes {
            await delete(HKQuantityType(identifier), syncIDs: ids("food", "\(id).\(identifier.rawValue)"))
        }
    }

    /// What other apps logged on a day (Veya Health's own samples left out); nil with nothing there.
    /// When two apps logged the same meal (the same food, within half an hour, about the same amount:
    /// one app syncing it to another, or logged twice), it counts once.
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
            let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(identifier), predicate: predicate)],
                                                     sortDescriptors: [SortDescriptor(\.startDate)], limit: 500)
            guard let samples = try? await descriptor.result(for: store) else { continue }
            let entries = samples
                .filter { !(($0.metadata?[HKMetadataKeySyncIdentifier] as? String)?.hasPrefix("veya") ?? false) }
                .map { LoggedFood(source: $0.sourceRevision.source.bundleIdentifier, name: $0.metadata?[HKMetadataKeyFoodType] as? String ?? "",
                                  time: $0.startDate, amount: $0.quantity.doubleValue(for: unit)) }
            let amount = LoggedFood.deduplicated(entries).reduce(0) { $0 + $1.amount }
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
                                        start: day, end: day, metadata: [HKMetadataKeySyncIdentifier: "veyahealth.weight.\(id)", HKMetadataKeySyncVersion: 1])]
        if let bodyFat {
            samples.append(HKQuantitySample(type: HKQuantityType(.bodyFatPercentage), quantity: HKQuantity(unit: .percent(), doubleValue: bodyFat / 100),
                                            start: day, end: day, metadata: [HKMetadataKeySyncIdentifier: "veyahealth.bodyfat.\(id)", HKMetadataKeySyncVersion: 1]))
        }
        await put(samples, what: "Your weigh-in")
    }

    /// Removes Veya Health's copy of a weigh-in (and its body fat) from Apple Health. A weigh-in that
    /// came from a scale is the scale's: it's left there.
    static func deleteWeight(id: String) async {
        guard canDelete else { return }
        await delete(HKQuantityType(.bodyMass), syncIDs: ids("weight", id))
        await delete(HKQuantityType(.bodyFatPercentage), syncIDs: ids("bodyfat", id))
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

/// One food another app logged, for counting a meal once when two apps logged it.
struct LoggedFood: Sendable, Equatable {
    let source: String
    let name: String
    let time: Date
    let amount: Double

    /// Drops repeats: an entry from a different app with the same food name (or no name on either),
    /// within 30 minutes and within 10% of the amount of one already kept. The same app logging the
    /// same food twice is kept as two: people do eat seconds.
    static func deduplicated(_ entries: [LoggedFood]) -> [LoggedFood] {
        var kept: [LoggedFood] = []
        for entry in entries.sorted(by: { $0.time < $1.time }) {
            let repeated = kept.contains { other in
                other.source != entry.source
                    && other.name.lowercased() == entry.name.lowercased()
                    && abs(other.time.timeIntervalSince(entry.time)) <= 1800
                    && abs(other.amount - entry.amount) <= max(other.amount, entry.amount) * 0.1
            }
            if !repeated { kept.append(entry) }
        }
        return kept
    }
}
