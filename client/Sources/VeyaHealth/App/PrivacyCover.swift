import SwiftUI
import UIKit

// Keeps health records off screens they weren't meant for. Started once at launch (VeyaHealthApp).
//
// - The app switcher: the moment Veya Health stops being the app in front (swiping up to the switcher, going home,
//   Control Centre, a call), a cover goes over everything, My Health's sky with the app's icon and name, so the
//   switcher's picture of the app shows no records. It lifts as soon as the app is back. Signed out there's nothing
//   private (the intro and the sign-in), so nothing is covered.
// - Screen recording, mirroring and AirPlay (the scene's capture state): the same cover, saying why, with a
//   "Show my records" button: they're the person's own records, so it's their choice (showing them to a doctor on
//   a TV, say). Chosen once, it stays lifted until the capture ends.
// - Screenshots: iOS can't stop one, so after the first in a session a gentle toast says it's in Photos with health
//   details in it. Only once signed in and past onboarding, and once a session, so it never nags.
//
// The cover is its own window over the app, its sheets and the toasts (.alert + 2), so nothing shows through. It's
// made when the app first comes to the front, so it's drawn and ready before it's first needed.
@MainActor
enum PrivacyCover {
    private static var window: UIWindow?
    private static let model = PrivacyCoverModel()
    private static var started = false
    private static var inactive = false
    private static var captured = false
    private static var screenshotNoticed = false
    /// While the screen is captured: looks again shortly, to cover once someone signs in (and lift when they leave).
    private static var recheck: Task<Void, Never>?

    static func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        _ = center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { goingAway() }
        }
        _ = center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { cameBack() }
        }
        _ = center.addObserver(forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { captureChanged() }
        }
        _ = center.addObserver(forName: UIApplication.userDidTakeScreenshotNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { tookScreenshot() }
        }
        // Signed out while it's up: nothing left to hide.
        _ = center.addObserver(forName: APIClient.sessionEnded, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { update() }
        }
    }

    /// Whether there's anything to hide: someone is signed in.
    private static var hasRecords: Bool { SyncEngine.shared.isSignedIn }

    private static func goingAway() {
        inactive = true
        update()
    }

    private static func cameBack() {
        install()
        inactive = false
        // The passcode may have been removed in Settings while the app was away (AppLock).
        AppLock.reconcile()
        captureChanged()
    }

    private static func captureChanged() {
        let now = isCaptured
        if !now { model.shownAnyway = false }
        captured = now
        update()
    }

    private static func tookScreenshot() {
        guard hasRecords, UserDefaults.standard.bool(forKey: "onboarding.done"), !screenshotNoticed else { return }
        screenshotNoticed = true
        Toasts.shared.info("Screenshot saved to Photos", "It has your health details in it, so share it with care.", id: "privacy.screenshot")
    }

    /// Shows or lifts the cover. Leaving the app wins over a capture (the switcher's picture is never the button).
    fileprivate static func update() {
        let reason: PrivacyCoverModel.Reason?
        if inactive && hasRecords {
            reason = .away
        } else if (captured || previewCapture) && hasRecords && !model.shownAnyway {
            reason = .captured
        } else {
            reason = nil
        }
        if reason != nil { install() }
        // While captured, look again every couple of seconds: signing in or out sends no word of its own.
        recheck?.cancel()
        recheck = nil
        if captured || previewCapture {
            recheck = Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                update()
            }
        }
        model.reason = reason
        guard let window else { return }
        window.isHidden = reason == nil
        // Over a recording it's a screen of its own (its button takes the taps); going away it never takes focus.
        window.isUserInteractionEnabled = reason == .captured
    }

    /// The scene is being recorded, mirrored or AirPlayed.
    private static var isCaptured: Bool {
        scene?.traitCollection.sceneCaptureState == .active
    }

    private static var scene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }

    /// Development only: `-previewPrivacyCover` shows the recording cover at launch (the simulator's own recording
    /// doesn't count as a capture), to check how it looks.
    private static var previewCapture: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-previewPrivacyCover")
        #else
        false
        #endif
    }

    /// Makes the cover's window once, hidden and already laid out.
    private static func install() {
        guard window == nil, let scene else { return }
        let w = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: PrivacyCoverView(model: model))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.windowLevel = .alert + 2
        w.backgroundColor = .clear
        w.isHidden = true
        host.view.frame = w.bounds
        host.view.layoutIfNeeded()
        window = w
        // The capture state can change without the notification (it's a trait of the scene).
        scene.registerForTraitChanges([UITraitSceneCaptureState.self]) { (_: UIWindowScene, _: UITraitCollection) in
            captureChanged()
        }
    }
}

/// Why the cover is up.
@MainActor @Observable
final class PrivacyCoverModel {
    enum Reason { case away, captured }

    var reason: Reason?
    /// The person chose to show their records while the screen is captured.
    var shownAnyway = false

    func showAnyway() {
        shownAnyway = true
        PrivacyCover.update()
    }
}

/// My Health's sky, the app's icon and name; over a recording, why, and the button that lifts it.
struct PrivacyCoverView: View {
    let model: PrivacyCoverModel

    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            AppMark()
            Text("Veya Health")
                .font(Typography.wordmark)
                .foregroundStyle(Theme.ink)
            if model.reason == .captured {
                VStack(spacing: 16) {
                    Text("Your screen is being recorded or shared, so your health records are hidden.")
                        .font(Typography.subtext)
                        .foregroundStyle(Theme.subtle)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: model.showAnyway) {
                        Text("Show my records")
                            .font(Typography.button)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 24)
                            .frame(height: 54)
                            .background(Theme.ink, in: Capsule())
                    }
                    .buttonStyle(CardButtonStyle())
                }
                .padding(20)
                .glassCard()
                .padding(.top, 18)
            }
            Spacer()
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .skyBackground(.myHealth, entrance: .none)
        .preferredColorScheme(.light)
        .accessibilityElement(children: .contain)
    }
}

/// The app's icon, as the Home Screen shows it (the bundle's own icon file); a plain tile if it can't be read.
private struct AppMark: View {
    private static let icon: UIImage? = {
        let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any]
        let primary = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        let files = primary?["CFBundleIconFiles"] as? [String]
        return files?.last.flatMap { UIImage(named: $0) }
    }()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        Group {
            if let icon = Self.icon {
                Image(uiImage: icon).resizable().scaledToFill()
            } else {
                shape.fill(Theme.ink)
            }
        }
        .frame(width: 96, height: 96)
        .clipShape(shape)
        .shadow(color: Theme.ink.opacity(0.14), radius: 16, y: 10)
        .accessibilityHidden(true)
    }
}
