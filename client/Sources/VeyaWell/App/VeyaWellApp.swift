import SwiftData
import SwiftUI

@main
struct VeyaWellApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [SymptomNote.self, MedicalDocument.self, PersonalGoal.self, Medication.self, DoseLog.self, PersonalChallenge.self, ChallengeLog.self, WorkoutPlan.self, WorkoutLog.self, GoalLog.self, ScoreSnapshot.self, CycleEntry.self, MensLog.self, MindLog.self, FoodEntry.self, WeightEntry.self, FoodRecipe.self])
    }
}
