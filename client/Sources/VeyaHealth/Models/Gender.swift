/// Picks the memoji shown for the user. Same avatars as the Finance app.
enum Gender: String, CaseIterable, Identifiable, Sendable {
    case male, female

    var id: String { rawValue }

    /// Name of the memoji in the asset catalog.
    var avatarAsset: String {
        switch self {
        case .male: "AvatarMale"
        case .female: "AvatarFemale"
        }
    }
}
