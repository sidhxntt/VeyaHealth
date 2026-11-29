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
         MoodBoosters.key, FoodFavourites.key, DietSettings.key, DietDayState.key, "healthCard.finish", "checks.dismissed"] + NotificationPrefs.Kind.allCases.map(\.key)
    }

    /// Worked out again from the records, so they go when the records do.
    static let derivedKeys = [
        "cycle.summary", "cycle.version", "mens.summary", "mens.version", "mind.summary", "mind.version", "fitness.summary", "fitness.version",
        "checks.fired", "careTakes.v1",
    ]

    static let id = "me"

    static func records() -> [SyncRecords.Item] {
        [SyncRecords.Item(kind: .profile, id: id, payload: payload(profileKeys)),
         SyncRecords.Item(kind: .setting, id: id, payload: payload(settingKeys))]
    }

    /// Writes a server copy into UserDefaults (nil clears it). Returns the payload as this device now encodes it.
    @discardableResult
    static func apply(_ kind: SyncKind, _ payload: JSON?) -> JSON? {
        let keys = kind == .profile ? profileKeys : settingKeys
        let defaults = UserDefaults.standard
        for key in keys {
            if let value = payload?[key], !(value is NSNull) {
                defaults.set(value, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
        return payload == nil ? nil : self.payload(keys)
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
