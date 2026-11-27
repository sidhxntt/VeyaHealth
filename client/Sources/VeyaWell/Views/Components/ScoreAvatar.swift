import SwiftData
import SwiftUI

extension EnvironmentValues {
    /// The signed-in user's gender, which picks their memoji. ContentView sets it.
    var userGender: Gender {
        get { self[UserGenderKey.self] }
        set { self[UserGenderKey.self] = newValue }
    }
}

private struct UserGenderKey: EnvironmentKey {
    static var defaultValue: Gender { .male }
}

/// The user's memoji inside a ring showing their health score. It sits
/// top-right on every main tab (Home, My Health, Personal Challenges, Health
/// Profile and a symptom note) and opens Profile & Settings. See DESIGN.md ›
/// Score avatar.
struct ScoreAvatar: View {
    @Environment(\.openProfile) private var openProfile
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]

    private let profileWatch = ProfileWatch()

    static let size: CGFloat = 50

    var body: some View {
        // The Health Profile score: built only from cross-source connections.
        let _ = profileWatch.stamp
        let score = CrossProfile.build(notes: notes, documents: documents).score

        Button { openProfile() } label: {
            ZStack {
                // 4pt of sky between the memoji and the ring's inner edge.
                ProgressRing(progress: Double(score) / 100, lineWidth: 3, color: Theme.scoreColor(score), track: Theme.scoreColor(score).opacity(0.18))
                UserAvatar(size: 36)
            }
            .frame(width: Self.size, height: Self.size)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel("Profile and settings, health score \(score)")
    }
}
