import SwiftUI
import UserNotifications

/// Push from the backend (server/app/services/push.py): today, a document read on the server ("Your document is
/// ready"), and the test push. The phone registers once notifications are allowed and the person is signed in,
/// tells the server its token (`POST /v1/devices`), and forgets it on sign-out. A push carries a `route` the app
/// opens when it's tapped. What a push says never includes anything from someone's records.
///
/// The phone's own reminders (medicines, checks, cycle…) are scheduled elsewhere (NotificationPrefs); they show
/// only when the app isn't open, except medicine reminders, which show in the app too, as pushes from the
/// server do. This is also where a dose reminder's Taken, Skip and "Remind me in 10 minutes" arrive.
@MainActor
final class PushNotifications: NSObject {
    static let shared = PushNotifications()

    /// Posted with the route of a tapped push; ContentView opens it.
    static let open = Notification.Name("PushNotifications.open")

    /// A route tapped before the app could open it (signed out, still loading). ContentView takes it once it's in.
    var pendingRoute: [String: String]?

    /// This phone's APNs token once registered, so sign-out can tell the server to stop pushing here.
    private var deviceToken: String?
    /// This phone's APNs token, for a sign-out the server hears about later (APIClient.signOut).
    var token: String? { deviceToken }
    private var sentFor: String?
    /// One Idempotency-Key per device write until it gets through.
    private var keys = IdempotencyKeys()

    /// Called at launch, so taps on pushes that opened the app are heard.
    func attach() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// Registers for push when notifications are allowed. Never asks: the app asks where a reminder needs it
    /// (medicines, checks), and the next time it comes to the front this registers. Safe to call often.
    func register() async {
        #if DEBUG
        // Development: `-quietPush` at launch allows notifications quietly (provisional: no prompt), so a simulator
        // driven from the command line registers for push. Debug builds only.
        if ProcessInfo.processInfo.arguments.contains("-quietPush") {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .provisional])
        }
        #endif
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            Log.push.debug("Notifications not allowed (status \(status.rawValue, privacy: .public)): not registering for push")
            return
        }
        UIApplication.shared.registerForRemoteNotifications()
        await sendToken()
    }

    func registered(_ token: Data) {
        deviceToken = token.map { String(format: "%02x", $0) }.joined()
        Task { await sendToken() }
    }

    /// Sends the token to the server for the signed-in account (once per account and launch).
    private func sendToken() async {
        guard let deviceToken, let account = APIClient.shared.userID, sentFor != account else { return }
        // Simulator and Xcode builds get sandbox tokens; TestFlight and App Store builds production ones.
        #if DEBUG || targetEnvironment(simulator)
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        let what = "POST /v1/devices \(account) \(environment)"
        do {
            // The token itself is never logged.
            try await APIClient.shared.send("POST", "/v1/devices", ["token": deviceToken, "environment": environment],
                                            idempotencyKey: keys.key(for: what))
            keys.finish(what, error: nil)
            sentFor = account
            Log.push.info("Push token sent to the server (\(environment, privacy: .public))")
        } catch {
            keys.finish(what, error: error)
            Log.push.error("Couldn't send the push token: \((error as? APIError)?.status ?? 0, privacy: .public)")
        }
    }

    /// Stops pushes to this phone for the account signing out. Best effort: a session the server already ended
    /// can't, and the next sign-in moves the token anyway.
    func unregister() async {
        defer { sentFor = nil }
        guard let deviceToken, let account = sentFor else { return }
        let what = "DELETE /v1/devices \(account)"
        do {
            try await APIClient.shared.send("DELETE", "/v1/devices/\(deviceToken)", idempotencyKey: keys.key(for: what))
            keys.finish(what, error: nil)
        } catch {
            keys.finish(what, error: error)
        }
    }

    /// The account was deleted on the server, and its devices with it.
    func forget() {
        sentFor = nil
    }
}

extension PushNotifications: UNUserNotificationCenterDelegate {
    /// Pushes from the server and medicine reminders show while the app is open (a dose shouldn't pass unseen
    /// because the app was in front). The phone's other reminders (a challenge, a check-in) don't interrupt, but
    /// they're kept in Notification Centre: with the app in front they used to vanish altogether (18 Dec).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        let request = notification.request
        if PushNotifications.isDocuments(request.content.userInfo) {
            Task { await SyncEngine.shared.collectReadings() }
        }
        if request.trigger is UNPushNotificationTrigger || request.identifier.hasPrefix(MedicationReminders.prefix) {
            return [.banner, .list, .sound]
        }
        return [.list]
    }

    /// A push about a document read on the server: the reading it announces may have finished after the app
    /// stopped waiting for it, so it's fetched (`SyncEngine.collectReadings`).
    nonisolated static func isDocuments(_ info: [AnyHashable: Any]) -> Bool {
        info["kind"] as? String == "documents" || (info["route"] as? [String: String])?["screen"] == "documents"
    }

    /// Taken, Skip or "Remind me in 10 minutes" on a dose reminder: done without opening the app
    /// (`MedicationReminders.respond`). Tapping a medicine reminder opens Your Medications; tapping a push opens
    /// its `route` ({"screen": "documents", "kind": "lab_report"}).
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let request = response.notification.request
        if let action = DoseAction(actionIdentifier: response.actionIdentifier, userInfo: request.content.userInfo) {
            await MedicationReminders.respond(action)
            return
        }
        if PushNotifications.isDocuments(request.content.userInfo) {
            Task { await SyncEngine.shared.collectReadings() }
        }
        let isMedicine = request.identifier.hasPrefix(MedicationReminders.prefix)
        let tapped = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        guard let route = isMedicine ? (tapped ? ["screen": "medicines"] : nil) : request.content.userInfo["route"] as? [String: String]
        else { return }
        await MainActor.run {
            PushNotifications.shared.pendingRoute = route
            NotificationCenter.default.post(name: PushNotifications.open, object: nil)
        }
    }
}

/// Hands the APNs token from UIKit to `PushNotifications`, and sets up what has to be ready before launch ends
/// (even a launch in the background): the dose reminder actions, the refresh after medicine saves, and the
/// background refresh that keeps reminders coming.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        PushNotifications.shared.attach()
        MedicationReminders.registerCategories()
        MedicationReminders.watch()
        MedicationReminders.registerBackgroundRefresh()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushNotifications.shared.registered(deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Log.push.error("Not registered for push: \((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)")
    }
}
