import SwiftUI

/// What the backend says about this version of the app (`GET /v1/app/config`, no sign-in needed): whether
/// it's still allowed, where to get a newer one, and which server features are on (Care+'s answers from the
/// server, and reading documents on the server). Read at launch, and on coming back to the app once the last answer
/// is `refreshGap` old (the server says it can be kept that long).
///
/// Offline, or when the server can't answer, the last answer it gave is kept (UserDefaults, this iPhone
/// only: it isn't one of SyncDefaults' keys). With none, everything is on and no update is asked for.
@MainActor
@Observable
final class AppConfig {
    static let shared = AppConfig()

    /// The server's answer, as kept.
    struct Snapshot: Codable, Equatable {
        /// The oldest version the server allows ("1.2"), when it sets one.
        var minimumVersion: String?
        var appStoreURL: String?
        /// Care+'s answers from the server (`/v1/care/*`). The iPhone's own model still answers when this is off.
        var care = true
        /// Reading documents on the server when this iPhone can't (`SyncEngine.readOnServer`).
        var documentReading = true
        /// The weekly health magazine (Profile's magazine icon).
        var magazine = true

        /// The reply's fields; anything missing or of the wrong type counts as on, or as no minimum. Pure, for
        /// the tests.
        static func parse(_ reply: JSON) -> Snapshot {
            let features = reply["features"] as? JSON ?? [:]
            let minimum = (reply["minimum_version"] as? String)?.trimmingCharacters(in: .whitespaces)
            let store = (reply["app_store_url"] as? String)?.trimmingCharacters(in: .whitespaces)
            return Snapshot(
                minimumVersion: minimum?.isEmpty == false ? minimum : nil,
                appStoreURL: store?.isEmpty == false ? store : nil,
                care: features["care"] as? Bool ?? true,
                documentReading: features["document_reading"] as? Bool ?? true,
                magazine: features["magazine"] as? Bool ?? true
            )
        }
    }

    private(set) var snapshot: Snapshot
    /// "Check again" on the update screen is asking the server.
    private(set) var checking = false
    /// "Use it without syncing" on the update screen, for this launch only: the app opens on what this iPhone holds
    /// (medicines, reminders, records), and nothing syncs until it's updated (`SyncEngine` checks `updateRequired`).
    var usingWithoutSync = false
    /// When the server last answered.
    @ObservationIgnored private var loadedAt: Date?

    /// How long an answer stands before coming back to the app asks again: the server's `Cache-Control: max-age`.
    static let refreshGap: TimeInterval = 300

    static let storageKey = "appConfig.last"

    init() {
        snapshot = UserDefaults.standard.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(Snapshot.self, from: $0) } ?? Snapshot()
    }

    /// This build's version, e.g. "1.0.0".
    static var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// Older than the server's minimum: the app shows "Update Veya Health" instead of anything else.
    var updateRequired: Bool { snapshot.minimumVersion.map { Self.isOlder(Self.version, than: $0) } ?? false }
    var minimum: String? { snapshot.minimumVersion }
    var appStoreURL: URL? { snapshot.appStoreURL.flatMap(URL.init(string:)) }
    var care: Bool { snapshot.care }
    var documentReading: Bool { snapshot.documentReading }
    var magazine: Bool { snapshot.magazine }

    /// Asks the server; keeps the last answer when it can't be reached. Returns whether it answered.
    @discardableResult
    func load() async -> Bool {
        let reply: JSON
        do {
            reply = try await APIClient.shared.send("GET", "/v1/app/config")
        } catch {
            Log.app.notice("App config not loaded; keeping the last one (\((error as? APIError)?.status ?? 0, privacy: .public))")
            return false
        }
        loadedAt = .now
        let next = Snapshot.parse(reply)
        guard next != snapshot else { return true }
        // Fades between the update screen and the app when that changes.
        withAnimation(.easeInOut(duration: 0.4)) { snapshot = next }
        if let data = try? JSONEncoder().encode(next) { UserDefaults.standard.set(data, forKey: Self.storageKey) }
        Log.app.info("App config: minimum \(next.minimumVersion ?? "none", privacy: .public), care \(next.care, privacy: .public), document reading \(next.documentReading, privacy: .public)")
        return true
    }

    /// Coming back to the app: asks the server only when the last answer is `refreshGap` old or there's none yet.
    func refreshIfDue() async {
        guard Self.isDue(loadedAt: loadedAt) else { return }
        await load()
    }

    /// Whether an answer from `loadedAt` should be asked for again (or the clock was moved back past it). Pure,
    /// for the tests.
    static func isDue(loadedAt: Date?, now: Date = .now) -> Bool {
        guard let loadedAt else { return true }
        let age = now.timeIntervalSince(loadedAt)
        return age >= refreshGap || age < 0
    }

    /// "Check again" on the update screen: asks the server, for long enough that the spinner reads as a check.
    /// Returns whether the server answered.
    func checkAgain() async -> Bool {
        guard !checking else { return false }
        checking = true
        defer { checking = false }
        let started = Date()
        let reached = await load()
        let left = 0.9 - Date().timeIntervalSince(started)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        return reached
    }

    /// "1.2" < "1.10" < "2": compared number by number, missing parts count as 0, and anything after the
    /// digits in a part ("3-beta") is ignored.
    static func isOlder(_ version: String, than minimum: String) -> Bool {
        func parts(_ text: String) -> [Int] {
            text.split(separator: ".").map { Int($0.prefix { $0.isASCII && $0.isNumber }) ?? 0 }
        }
        let a = parts(version)
        let b = parts(minimum)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x < y }
        }
        return false
    }
}

/// Shown instead of the app when this version is too old to keep working with the backend: the My Health sky,
/// a glass card saying what's needed and that nothing's lost, the App Store button (once the server gives its
/// link), "Check again", and "Use it without syncing": someone's medicines and records are never locked away
/// behind an update they can't make right now.
struct UpdateRequiredView: View {
    private var config = AppConfig.shared
    @Environment(\.openURL) private var openURL

    private struct StillOld: LocalizedError {
        let errorDescription: String?
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)

            VStack(alignment: .leading, spacing: 14) {
                Eyebrow("VEYA HEALTH", color: Sky.myHealth.eyebrow)
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Sky.myHealth.eyebrow)
                    .accessibilityHidden(true)
                Text("Update Veya Health")
                    .font(Typography.heading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .accessibilityAddTraits(.isHeader)
                Text("This version is too old to keep your health records in sync. Everything you\u{2019}ve logged is safe, on this iPhone and in your account.")
                    .font(Typography.subtext)
                    .foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
                Text(versionLine)
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.ink)
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()

            Spacer(minLength: 24)

            VStack(spacing: 12) {
                if let url = config.appStoreURL {
                    AsyncButton(label: "Update in the App Store", leadingSymbol: "arrow.down.app.fill", tone: Theme.ink,
                                stretches: true, instant: true, showsLine: false) {
                        openURL(url)
                    }
                }
                AsyncButton(label: "Check again", leadingSymbol: "arrow.clockwise",
                            tone: config.appStoreURL == nil ? Theme.ink : .white,
                            ink: config.appStoreURL == nil ? .white : Theme.ink,
                            stretches: true, savingLine: "Checking\u{2026}", savedLabel: "Up to date",
                            savedLine: "Opening Veya Health", compact: config.appStoreURL != nil) {
                    let reached = await config.checkAgain()
                    // If the minimum came down, the app opens and this screen goes; otherwise say why not.
                    guard reached else { throw StillOld(errorDescription: "Couldn\u{2019}t reach Veya Health. Try again in a moment.") }
                    if config.updateRequired {
                        throw StillOld(errorDescription: "Still needs \(config.minimum ?? "a newer version")")
                    }
                }
                AsyncButton(label: "Use it without syncing", leadingSymbol: "iphone", tone: .white, ink: Theme.ink,
                            stretches: true, instant: true, showsLine: false, compact: true) {
                    config.usingWithoutSync = true
                }
                Text("Your medicines, reminders and records stay on this iPhone. Nothing new reaches your account until you update.")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .skyBackground(.myHealth)
        .preferredColorScheme(.light)
    }

    /// "You have 1.0.0 · needs 1.2".
    private var versionLine: String {
        "You have \(AppConfig.version)" + (config.minimum.map { " \u{00B7} needs \($0)" } ?? "")
    }
}
