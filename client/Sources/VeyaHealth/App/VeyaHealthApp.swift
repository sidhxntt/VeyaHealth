import SwiftData
import SwiftUI
import UIKit

@main
struct VeyaHealthApp: App {
    /// Push: the APNs token, and taps on pushes that open the app (PushNotifications).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    private var config = AppConfig.shared

    init() {
        // Crash reports first, so a crash while anything else starts is caught (off without a SENTRY_DSN).
        Diagnostics.start()
        Diagnostics.setUser(APIClient.shared.userID)
        // The app switcher, screen recording and screenshots keep records private (App/PrivacyCover.swift).
        PrivacyCover.start()
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                // Too old for the backend (`GET /v1/app/config`): the update screen, and nothing syncs. From there the
                // app can still be opened on what this iPhone holds, for this launch (`usingWithoutSync`).
                if config.updateRequired && !config.usingWithoutSync {
                    UpdateRequiredView()
                        .transition(.opacity)
                } else {
                    ContentView()
                        .transition(.opacity)
                }
            }
            // Opened through ModelStore (reminders' background work shares it): a store an update can't migrate is
            // moved aside and filled again from the account. The models are listed in ModelStore.models. A launch
            // that ran from memory moves onto the store's file once it can be read (`ModelStore.reopen`): the views
            // are made again on it (a new `id`), so none keeps a record from the store in memory.
            .id(ModelStore.live.reopenings)
            .modelContainer(ModelStore.container(for: ModelStore.models))
            // Any text that doesn't name a role still gets the app's face (SF Compact): see DESIGN.md › Typography.
            .font(Typography.subtext)
            // The launch screen's night (Assets › LaunchGround) under everything, and on the window itself, so the
            // first frames and the cross-fades between the intro, sign-in, onboarding and Home never show the
            // system's white behind them.
            .background {
                Color("LaunchGround")
                    .ignoresSafeArea()
                    .background(LaunchGroundWindow())
            }
            .task { await config.load() }
            // Back from the background: the minimum version and the feature switches may have changed (asked at
            // most every five minutes; see AppConfig.refreshGap).
            .onChange(of: scenePhase) { old, new in
                if old == .background, new != .background { Task { await config.refreshIfDue() } }
            }
        }
    }
}

/// Gives the app's window the launch screen's night as soon as it exists. The window shows wherever nothing is
/// drawn yet (the moment between the launch screen and the first frame, the keyboard's and rotation's edges); left
/// alone it's white.
private struct LaunchGroundWindow: UIViewRepresentable {
    func makeUIView(context: Context) -> GroundView { GroundView() }
    func updateUIView(_ view: GroundView, context: Context) {}

    final class GroundView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window else { return }
            window.backgroundColor = UIColor(named: "LaunchGround")
            // The hosting view is the system's white by default: clear it so the night underneath is what shows.
            window.rootViewController?.view.backgroundColor = .clear
        }
    }
}
