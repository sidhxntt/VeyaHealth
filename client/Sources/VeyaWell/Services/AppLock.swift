import LocalAuthentication
import SwiftUI

/// The app lock: Face ID (or the passcode) whenever VeyaWell comes back after
/// being in the background. On in Profile › Privacy & data. See DESIGN.md ›
/// Profile & Settings.
@MainActor
enum AppLock {
    static let key = "privacy.lock"

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) }

    /// Face ID, Touch ID or the passcode.
    static func unlock(reason: String = "Unlock your health records") async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    static var biometryName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "your passcode"
        }
    }
}

/// What shows over the app while it's locked.
struct LockScreen: View {
    let onUnlock: () -> Void

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(Theme.ink, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                Text("VeyaWell is locked")
                    .font(Typography.cardTitle)
                Text("Your health records stay private.")
                    .font(Typography.subtext)
                    .foregroundStyle(Theme.subtle)
                Button(action: onUnlock) {
                    Label("Unlock with \(AppLock.biometryName)", systemImage: "faceid")
                        .font(Typography.button)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 24)
                        .frame(height: 54)
                        .background(Theme.ink, in: Capsule())
                }
                .buttonStyle(CardButtonStyle())
                .padding(.top, 6)
            }
            .foregroundStyle(Theme.ink)
        }
        .preferredColorScheme(.light)
    }
}
