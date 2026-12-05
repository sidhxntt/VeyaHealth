import Inject
import SwiftData
import SwiftUI

/// What's left to do today, on its own screen: Home's Today cards (the card arc), moved off Home, which now
/// has just a button for it. Each card is done right on it, or opens its screen. See DESIGN.md › Home › Today.
struct TodayCardsView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var onOpenWorkout: (String, Date) -> Void = { _, _ in }
    var onOpenChallenge: (PersonalChallenge) -> Void = { _ in }
    var onOpenHealthProfile: () -> Void = {}
    var onOpenMedicines: () -> Void = {}
    var onOpenGoals: () -> Void = {}
    var onOpenWomensHealth: () -> Void = {}
    var onOpenMensHealth: () -> Void = {}
    /// Today at a glance: everything about today, grouped (it had a tile on Home).
    var onOpenGlance: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var medications: [Medication]
    @Query(sort: \MedicalDocument.createdAt, order: .reverse) private var documents: [MedicalDocument]
    @Query(sort: \PersonalChallenge.createdAt, order: .reverse) private var challenges: [PersonalChallenge]
    @Query(sort: \PersonalGoal.createdAt) private var goals: [PersonalGoal]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @Query private var doseLogs: [DoseLog]
    @Query private var goalLogs: [GoalLog]
    @Query private var workoutLogs: [WorkoutLog]
    @Query private var challengeLogs: [ChallengeLog]
    private let profileWatch = ProfileWatch()
    @State private var appeared = false

    private let margin: CGFloat = 24

    var body: some View {
        let _ = profileWatch.stamp
        let profile = CrossProfile.build(notes: notes, documents: documents)
        // The logs are read so a dose, rating or session logged anywhere refreshes the list.
        let _ = (doseLogs.count, goalLogs.count, workoutLogs.count, challengeLogs.count)

        let day = TodayPlanner.build(medications: medications, plan: plans.first, challenges: challenges, goals: goals, profile: profile, person: .current, notes: notes, documents: documents)
        let summary = day.left == 0 ? (day.done > 0 ? "All done" : "Nothing due") : day.done > 0 ? "\(day.left) left · \(day.done) done" : "\(day.left) to do"

        // Full screen: the title at the top, then the arc filling the rest, the cards as tall as it allows.
        VStack(alignment: .leading, spacing: 0) {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .trailing) {
                // A small header pill (not an action button): everything about today, grouped.
                Button(action: onOpenGlance) {
                    Label("At a glance", systemImage: "list.bullet.rectangle")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.75)), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white, lineWidth: 1))
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityHint("Everything about today, grouped, each opening its own screen")
            }
            .padding(.horizontal, margin)

            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(Date.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                    Text("Today")
                        .font(Typography.heading)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 8)
                Text(summary)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, margin)
            .padding(.top, 8)

            GeometryReader { geo in
                TodayCarousel(
                    day: day,
                    onOpenWorkout: onOpenWorkout,
                    onOpenChallenge: onOpenChallenge,
                    onOpenHealthProfile: onOpenHealthProfile,
                    onOpenMedicines: onOpenMedicines,
                    onOpenGoals: onOpenGoals,
                    onOpenWomensHealth: onOpenWomensHealth,
                    onOpenMensHealth: onOpenMensHealth,
                    fillHeight: geo.size.height,
                    showsHeader: false
                )
                .padding(.horizontal, margin)
                .frame(maxHeight: .infinity, alignment: .center)
            }
            .padding(.top, 8)
            .padding(.bottom, 8)
            .reveal(appeared, delay: 0.05)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .skyBackground(.dusk, entrance: .none)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme == nil ? .light : .dark)
        .onAppear {
            withAnimation { appeared = true }
        }
        .enableInjection()
    }
}
