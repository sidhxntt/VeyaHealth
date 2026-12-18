import Foundation
import SwiftData

/// The app's store for work that runs without a screen: a dose marked "Taken" from a reminder, and the background
/// refresh that keeps reminders coming (MedicationReminders). iOS can start the app in the background for those,
/// before (or without) any window, so they can't wait for SwiftUI's container. `ModelStore` (Sync/ModelStore.swift)
/// opens the container once, so the window and these share it when the app's scene uses
/// `ModelStore.container(for: ModelStore.models)` too.
extension ModelStore {
    /// Every model. A store opened with fewer would lose the rest, so the app's container lists these.
    static let models: [any PersistentModel.Type] = [
        SymptomNote.self, MedicalDocument.self, PersonalGoal.self, Medication.self, DoseLog.self, PersonalChallenge.self,
        ChallengeLog.self, WorkoutPlan.self, WorkoutLog.self, GoalLog.self, ScoreSnapshot.self, CycleEntry.self, MensLog.self,
        MindLog.self, FoodEntry.self, WeightEntry.self, FoodRecipe.self,
    ]

    /// The container, with day stamps from before day keys converted (see `Day`): a reminder's action can come
    /// before any window. Asked each time, as a launch that ran from memory moves onto the store's file once it can
    /// be read (`reopen`).
    static var shared: ModelContainer {
        let store = ModelStore.container(for: models)
        if migrated !== store {
            migrated = store
            DayMigration.run(in: store.mainContext)
        }
        return store
    }

    /// The container `shared` last converted.
    private static var migrated: ModelContainer?
}
