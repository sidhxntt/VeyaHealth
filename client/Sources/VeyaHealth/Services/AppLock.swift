import LocalAuthentication
import SwiftUI

/// The app lock: Face ID (or the passcode) whenever Veya Health comes back after
/// being in the background. On in Profile › Privacy & data. See DESIGN.md ›
/// Profile & Settings.
///
/// It needs a passcode on the iPhone: with none, there's nothing to check, so the
/// lock doesn't pretend. The switch says a passcode is needed and can't be turned
/// on, and a lock that was on when the passcode was removed is turned off, with a
/// toast saying why (`reconcile()`, at launch and whenever the app comes back).
@MainActor
enum AppLock {
    static let key = "privacy.lock"

    /// Whether the iPhone can check it's you.
    enum Availability: Equatable {
        /// Face ID, Touch ID or the passcode can be asked for.
        case ready
        /// No passcode is set, so nothing can be asked for.
        case noPasscode
        /// Something else stops the check (the passcode is set, so the lock stays on and the check is tried).
        case unavailable
    }

    /// How a failed `canEvaluatePolicy` reads: only a missing passcode means the lock can't work.
    nonisolated static func availability(canEvaluate: Bool, error: NSError?) -> Availability {
        if canEvaluate { return .ready }
        guard let error, error.domain == LAErrorDomain else { return .unavailable }
        return error.code == LAError.Code.passcodeNotSet.rawValue ? .noPasscode : .unavailable
    }

    static var isOn: Bool { UserDefaults.standard.bool(forKey: key) && !skipped && canLock }

    /// False on an iPhone with no passcode. Observed (AppLockStatus), so the switch updates when the app comes
    /// back from Settings with a passcode set.
    static var canLock: Bool { AppLockStatus.shared.availability != .noPasscode }

    /// Development only: `-skipLock` at launch (`make dev`) never locks, so the simulator opens straight in.
    static var skipped: Bool { ProcessInfo.processInfo.arguments.contains("-skipLock") }

    /// Face ID, Touch ID or the passcode. With no passcode on the iPhone there's nothing to check: the lock is
    /// turned off (and the person told) and the app opens, since keeping it shut would lock them out for good.
    static func unlock(reason: String = "Unlock your health records") async -> Bool {
        AppLockStatus.shared.refresh()
        switch AppLockStatus.shared.availability {
        case .noPasscode:
            reconcile()
            return true
        case .ready, .unavailable:
            return await check(reason)
        }
    }

    /// The switch in Profile: asks for Face ID or the passcode before turning the lock on or off. With no passcode
    /// it can't be turned on (and turning it off needs nothing).
    static func confirm(turningOn: Bool) async -> Bool {
        AppLockStatus.shared.refresh()
        guard canLock else { return !turningOn }
        return await check(turningOn ? "Turn on the app lock" : "Turn off the app lock")
    }

    /// Turns the lock off when the iPhone has no passcode, and says so once.
    static func reconcile() {
        AppLockStatus.shared.refresh()
        guard !canLock, UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(false, forKey: key)
        Toasts.shared.warning("The app lock is off", "This iPhone has no passcode, so Veya Health can't lock. Set one in Settings › Face ID & Passcode, then turn the lock on again in Profile.", id: "applock.nopasscode")
    }

    /// The switch's words: what it does, or why it can't.
    static var switchTitle: String { canLock ? "Lock with \(biometryName)" : "App lock" }
    static var switchDetail: String {
        canLock ? "Asks every time Veya Health comes back from the background"
            : "Needs a passcode on this iPhone. Set one in Settings › Face ID & Passcode."
    }

    private static func check(_ reason: String) async -> Bool {
        let context = LAContext()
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

/// Whether the iPhone has a passcode, kept fresh (`refresh()`, at launch and whenever the app comes back), so
/// views that read it redraw when it changes.
@MainActor @Observable
final class AppLockStatus {
    static let shared = AppLockStatus()

    private(set) var availability: AppLock.Availability = .ready

    private init() { refresh() }

    func refresh() {
        let context = LAContext()
        var error: NSError?
        let can = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
        let now = AppLock.availability(canEvaluate: can, error: error)
        if now != availability { availability = now }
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
                Text("Veya Health is locked")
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
