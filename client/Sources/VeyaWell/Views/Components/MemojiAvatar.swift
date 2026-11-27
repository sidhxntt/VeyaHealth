import SwiftUI

/// The user's memoji in a circle, zoomed so the face fills it. With `plain`
/// there's no white disc behind it, so the sky shows through.
struct MemojiAvatar: View {
    var gender: Gender
    var size: CGFloat = 56
    var plain = false

    var body: some View {
        Image(gender.avatarAsset)
            .resizable()
            .scaledToFill()
            // The memoji art sits in the middle of a 512pt square; zoom to the face.
            .scaleEffect(1.6, anchor: UnitPoint(x: 0.51, y: 0.47))
            .frame(width: size, height: size)
            .background(plain ? Color.clear : Color.white)
            .clipShape(Circle())
            .accessibilityHidden(true)
    }
}

/// The user's own avatar: their memoji, or, when they've chosen "Prefer not to
/// say" for sex at birth, the first letter of their name on a lilac disc.
/// Use it wherever the avatar stands for the user; `MemojiAvatar` is for
/// showing a specific memoji (the choices in Edit profile).
struct UserAvatar: View {
    var size: CGFloat = 56

    @AppStorage(ProfileKeys.name) private var name = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @AppStorage(HealthDetails.key) private var detailsJSON = ""

    var body: some View {
        if HealthDetails.decode(detailsJSON).sex == .unsaid {
            InitialAvatar(name: name, size: size)
        } else {
            MemojiAvatar(gender: Gender(rawValue: genderRaw) ?? .male, size: size, plain: true)
        }
    }
}

/// The first letter of a name, white and rounded, on a lilac gradient disc.
struct InitialAvatar: View {
    let name: String
    var size: CGFloat = 56

    private var initial: String? {
        name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [Theme.Card.myHealth, Sky.myHealth.eyebrow], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle()
                .strokeBorder(.white.opacity(0.35), lineWidth: max(1, size * 0.03))
            if let initial {
                Text(initial)
                    .font(.system(size: size * 0.46, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
            } else {
                Image(systemName: "person.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

#Preview {
    HStack(spacing: 16) {
        MemojiAvatar(gender: .male)
        MemojiAvatar(gender: .female)
    }
    .padding()
    .background(Theme.background)
}
