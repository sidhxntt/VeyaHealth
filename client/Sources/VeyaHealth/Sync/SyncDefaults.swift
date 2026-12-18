import Foundation

/// The profile and settings, which live in UserDefaults (the views read them with
/// @AppStorage), travel as two records with id "me": `profile` and `setting`. Each
/// payload is the keys that are set, with their stored values.
///
/// `onboarding.done` travels with the settings, so a new install of an account that
/// finished onboarding doesn't ask again, and a new account does.
///
/// Device-only keys stay out: the app lock, scheduled reminder ids,
/// Apple Health's switch (`fitness.healthSync`: each iPhone asks for its own permission),
/// and the caches the app works out again from the records (`cycle/mens/mind/fitness.summary`
/// and `.version`, `checks.fired`, `careTakes.v1`).
@MainActor
enum SyncDefaults {
    static let profileKeys = [
        ProfileKeys.name, ProfileKeys.gender, ProfileKeys.birthday, ProfileKeys.heightCm, ProfileKeys.weightKg,
        ProfileKeys.bloodGroup, HealthDetails.key,
    ]

    static var settingKeys: [String] {
        ["onboarding.done", ProfileKeys.watchConnected, NotificationPrefs.earlyKey, NotificationPrefs.morningMinuteKey, NotificationPrefs.soundKey,
         MoodBoosters.key, FoodFavourites.key, DietSettings.key, DietDayState.key, "healthCard.finish", "checks.dismissed",
         // Fired checks sync, so a check that went off on one phone doesn't alert again on the other.
         "checks.fired",
         // 7 Dec: the cards hidden on My Health and My Fitness and their switch, interface sounds and the daily goals,
         // so they follow the account to another iPhone and go with it on sign-out.
         HiddenCards.myHealthKey, HiddenCards.myFitnessKey, HiddenCards.editingKey, AppSounds.key, DailyGoals.stepsKey, DailyGoals.waterKey]
        // 7 Dec: how much each drink's glass on Water holds.
        + DrinkLimits.keys
            + NotificationPrefs.Kind.allCases.map(\.key)
    }

    /// Worked out again from the records, so they go when the records do.
    static let derivedKeys = [
        "cycle.summary", "cycle.version", "mens.summary", "mens.version", "mind.summary", "mind.version", "fitness.summary", "fitness.version",
        "careTakes.v1",
        // Device-only, but the account's: cleared with it on sign-out.
        "checks.fired.local", "fitness.healthProblem", "fitness.skippedWeighIns",
    ]

    static let id = "me"

    static func records() -> [SyncRecords.Item] {
        [SyncRecords.Item(kind: .profile, id: id, payload: payload(profileKeys)),
         SyncRecords.Item(kind: .setting, id: id, payload: payload(settingKeys))]
    }

    /// The keys a record carries.
    static func keys(for kind: SyncKind) -> [String] { kind == .profile ? profileKeys : settingKeys }

    /// What's set here for one record: key → value.
    static func values(for kind: SyncKind) -> JSON { payload(keys(for: kind)) }

    /// A digest of each key that's set, to tell which keys changed. Pure, for the tests.
    static func prints(_ values: JSON) -> [String: String] {
        values.mapValues { SyncRecords.fingerprint(["v": $0]) }
    }

    /// The keys whose value differs between two sets of prints (set, changed or removed). Pure, for the tests.
    static func changedKeys(_ now: [String: String], from before: [String: String]) -> Set<String> {
        Set(now.keys).union(before.keys).filter { now[$0] != before[$0] }
    }

    /// Writes a server copy into UserDefaults (nil clears it), leaving `keeping` alone (keys changed here that
    /// haven't gone up yet). Returns the payload as this device now encodes it.
    @discardableResult
    static func apply(_ kind: SyncKind, _ payload: JSON?, keeping: Set<String> = []) -> JSON? {
        let keys = keys(for: kind).filter { !keeping.contains($0) }
        let defaults = UserDefaults.standard
        for key in keys {
            if let value = payload?[key], !(value is NSNull) {
                defaults.set(value, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        return payload == nil ? nil : self.payload(self.keys(for: kind))
    }

    /// Clears the account's keys and the caches built from its records.
    static func clear() {
        for key in profileKeys + settingKeys + derivedKeys {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private static func payload(_ keys: [String]) -> JSON {
        var out: JSON = [:]
        for key in keys {
            guard let value = UserDefaults.standard.object(forKey: key), JSONSerialization.isValidJSONObject([value]) else { continue }
            out[key] = value
        }
        return out
    }
}
