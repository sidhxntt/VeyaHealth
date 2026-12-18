import AudioToolbox
import Foundation
import SwiftData

// Settings added in the 7 Dec audit of Profile & Settings (DESIGN.md › Profile & Settings).

/// Interface sounds (the board's taps, the drums' ticks, the chimes): on unless turned off in Features.
/// Haptics follow iOS's own setting.
enum AppSounds {
    static let key = "app.sounds"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}

/// Plays one of the app's synthesized sounds, unless interface sounds are off.
func playInterfaceSound(_ id: SystemSoundID) {
    guard AppSounds.on else { return }
    AudioServicesPlaySystemSound(id)
}

/// Daily goals the person sets in Features › Daily goals: steps and water. (Sleep comes from the health
/// details' bedtime and wake time; calories and protein from My Fitness's targets.)
enum DailyGoals {
    static let stepsKey = "goals.steps"
    static let waterKey = "goals.waterMl"
    static let stepChoices: [Double] = [6_000, 8_000, 10_000, 12_000, 15_000]
    static let waterChoices: [Double] = [1_500, 2_000, 2_400, 3_000, 3_500]

    static var steps: Double {
        let value = UserDefaults.standard.double(forKey: stepsKey)
        return value > 0 ? value : 10_000
    }

    static var waterMl: Double {
        let value = UserDefaults.standard.double(forKey: waterKey)
        return value > 0 ? value : 2_400
    }
}

/// The most each drink's small glass on Water holds (Profile › Daily goals › Glass sizes, set on a bead rail): how
/// full it looks and how much can be moved into it. Water 1.5 L, tea 600 ml, coffee, juice and milk 400 ml unless
/// changed. A bead is a step: 250 ml for water (12 beads, up to 3 L), 100 ml for the others (tea 12, up to 1.2 L;
/// coffee, juice and milk 10, up to 1 L); at least one bead.
enum DrinkLimits {
    static func key(_ drink: Drink) -> String { "goals.drink.\(drink.rawValue)" }
    static var keys: [String] { Drink.allCases.map(key) }

    static func standard(_ drink: Drink) -> Double {
        switch drink {
        case .water: 1_500
        case .tea: 600
        case .coffee, .juice, .milk: 400
        }
    }

    /// What one bead is worth, in ml.
    static func step(_ drink: Drink) -> Double { drink == .water ? 250 : 100 }

    /// How many beads its rail has (the most it can be).
    static func beads(_ drink: Drink) -> Int {
        switch drink {
        case .water, .tea: 12
        case .coffee, .juice, .milk: 10
        }
    }

    /// The glass size as beads.
    static func count(_ drink: Drink) -> Int {
        max(1, min(beads(drink), Int((cap(drink) / step(drink)).rounded())))
    }

    static func cap(_ drink: Drink) -> Double {
        let value = UserDefaults.standard.double(forKey: key(drink))
        return value > 0 ? value : standard(drink)
    }

    static func set(_ drink: Drink, _ ml: Double) {
        UserDefaults.standard.set(ml, forKey: key(drink))
    }

    /// "600 ml", "1.6 L".
    static func label(_ ml: Double) -> String {
        ml < 1_000 ? "\(Int(ml)) ml" : "\((ml / 1000).formatted(.number.precision(.fractionLength(0...1)))) L"
    }
}

/// Everything the account holds, as one JSON file to keep or share (Privacy & data › Export my data): the profile,
/// the settings and every record (notes, documents' details and readings, medicines and doses, goals, challenges,
/// workouts, cycle, men's health, mind, food, weight, recipes, score history). Scanned pages stay in the app.
@MainActor
enum DataExport {
    static func file(in context: ModelContext) throws -> URL {
        var records: [String: [JSON]] = [:]
        for item in SyncRecords.all(in: context).values {
            var row = item.payload
            row["id"] = item.id
            records[item.kind.rawValue, default: []].append(row)
        }
        let settings = SyncDefaults.records()
        let root: JSON = [
            "app": "Veya Health",
            "exportedAt": WireDate.string(.now),
            "profile": settings.first { $0.kind == .profile }?.payload ?? [:],
            "settings": settings.first { $0.kind == .setting }?.payload ?? [:],
            "records": records,
        ]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        let url = FileManager.default.temporaryDirectory.appending(path: "Veya Health data.json")
        try data.write(to: url, options: .atomic)
        return url
    }
}
