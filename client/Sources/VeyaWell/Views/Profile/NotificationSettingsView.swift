import Inject
import SwiftData
import SwiftUI
import UserNotifications

/// Notifications, from Profile & Settings: whether iOS lets VeyaWell notify,
/// each kind on or off (with how many are scheduled), medicine timing, the
/// morning summary's time, sound, what's coming up next, and a test. Every
/// change reschedules straight away. See DESIGN.md › Notifications.
struct NotificationSettingsView: View {
    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage(NotificationPrefs.Kind.medicines.key) private var medicines = true
    @AppStorage(NotificationPrefs.Kind.challenges.key) private var challenges = true
    @AppStorage(NotificationPrefs.Kind.checkAlerts.key) private var checkAlerts = true
    @AppStorage(NotificationPrefs.Kind.checkReminders.key) private var checkReminders = true
    @AppStorage(NotificationPrefs.Kind.followUps.key) private var followUps = true
    @AppStorage(NotificationPrefs.Kind.cycle.key) private var cycle = true
    @AppStorage(NotificationPrefs.Kind.mens.key) private var mens = true
    @AppStorage(NotificationPrefs.Kind.morning.key) private var morning = false
    @AppStorage(NotificationPrefs.earlyKey) private var early = 0
    @AppStorage(NotificationPrefs.morningMinuteKey) private var morningMinute = 8 * 60 + 30
    @AppStorage(NotificationPrefs.soundKey) private var sound = true

    @State private var status: UNAuthorizationStatus?
    @State private var pending: [UNNotificationRequest] = []
    @State private var testSent = false

    private let accent = Theme.Metric.orange

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .foregroundStyle(Theme.ink)
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Settings", color: Sky.myHealth.eyebrow)
                    Text("Notifications")
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)

                    permissionCard
                        .padding(.top, 20)

                    group("What VeyaWell sends") {
                        kindRow(.medicines, isOn: $medicines)
                        if medicines {
                            earlyPicker
                                .padding(.top, 2)
                                .padding(.bottom, 16)
                                .transition(.opacity)
                        }
                        divider
                        kindRow(.challenges, isOn: $challenges)
                        divider
                        kindRow(.checkAlerts, isOn: $checkAlerts)
                        divider
                        kindRow(.checkReminders, isOn: $checkReminders)
                        divider
                        kindRow(.followUps, isOn: $followUps)
                        divider
                        if UserProfile.current.womensHealthEnabled {
                            kindRow(.cycle, isOn: $cycle)
                            divider
                        }
                        if UserProfile.current.mensHealthEnabled {
                            kindRow(.mens, isOn: $mens)
                            divider
                        }
                        kindRow(.morning, isOn: $morning)
                        if morning {
                            DatePicker("Time", selection: morningTime, displayedComponents: .hourAndMinute)
                                .font(Typography.subtext)
                                .tint(accent)
                                .padding(.leading, 48)
                                .padding(.bottom, 12)
                                .transition(.opacity)
                        }
                    }

                    group("Sound") {
                        Toggle(isOn: $sound) {
                            label("speaker.wave.2.fill", tint: Theme.Card.metrics, title: "Play a sound", detail: "Off makes every VeyaWell notification silent; they still show.")
                        }
                        .tint(Theme.good)
                        .padding(.vertical, 12)
                    }

                    group("Coming up") {
                        let next = pending.compactMap { request -> (Date, UNNotificationRequest)? in
                            guard let date = Self.fireDate(request) else { return nil }
                            return (date, request)
                        }
                        .sorted { $0.0 < $1.0 }
                        .prefix(8)
                        if next.isEmpty {
                            Text(status == .denied ? "Nothing can be delivered while notifications are off in iOS Settings." : "Nothing scheduled right now.")
                                .font(Typography.subtext)
                                .foregroundStyle(Theme.subtle)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.vertical, 14)
                        } else {
                            ForEach(Array(next.enumerated()), id: \.offset) { index, item in
                                if index > 0 { divider }
                                upcoming(item.0, item.1)
                            }
                        }
                    }

                    // Shows "Sent" until the test has arrived (testSent clears after 4s), then resets.
                    AsyncButton(
                        label: testSent ? "Send another" : "Send a test notification",
                        leadingSymbol: "paperplane.fill",
                        tone: .white.opacity(0.75),
                        ink: Theme.ink,
                        savingLine: "Sending…",
                        savedLabel: "Sent",
                        savedLine: "It arrives in a few seconds",
                        action: { sendTest() }
                    )
                    .frame(maxWidth: .infinity)
                    .disabled(status == .denied)
                    .opacity(status == .denied ? 0.4 : 1)
                    .padding(.top, 24)

                    Text("Check alerts are worked out when you open VeyaWell. iOS keeps up to 64 scheduled notifications, so medicine reminders cover about the next two weeks and refill each time you open the app.")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 36)
                .animation(.snappy, value: medicines)
                .animation(.snappy, value: morning)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.myHealth)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
        .task { await refresh() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await refresh() } } }
        .onChange(of: medicines) { _, _ in changed() }
        .onChange(of: challenges) { _, _ in changed() }
        .onChange(of: checkAlerts) { _, _ in changed() }
        .onChange(of: checkReminders) { _, _ in changed() }
        .onChange(of: followUps) { _, _ in changed() }
        .onChange(of: cycle) { _, _ in changed() }
        .onChange(of: morning) { _, _ in changed() }
        .onChange(of: early) { _, _ in changed() }
        .onChange(of: morningMinute) { _, _ in changed() }
        .onChange(of: sound) { _, _ in changed() }
        .enableInjection()
    }

    // MARK: Permission

    private var permissionCard: some View {
        let state: (symbol: String, color: Color, title: String, detail: String) = switch status ?? .notDetermined {
        case .authorized, .provisional, .ephemeral:
            ("bell.badge.fill", Theme.good, "Notifications are on", "iOS lets VeyaWell notify you. Choose what it sends below.")
        case .denied:
            ("bell.slash.fill", Theme.Metric.red, "Notifications are off in iOS", "Nothing below can reach you until you allow them in Settings.")
        default:
            ("bell.fill", accent, "Not set up yet", "Allow notifications so reminders and alerts can reach you.")
        }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: state.symbol)
                    .font(Typography.button)
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(state.color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .symbolEffect(.bounce, value: status)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.title)
                        .font(Typography.button)
                    Text(state.detail)
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if status == .denied {
                actionButton("Open iOS Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } else if status == .notDetermined {
                actionButton("Allow notifications") {
                    Task {
                        _ = await MedicationReminders.requestPermission()
                        NotificationPrefs.apply(in: context)
                        await refresh()
                    }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(radius: 24)
        .accessibilityElement(children: .contain)
    }

    private func actionButton(_ title: String, action: @escaping () -> Void) -> some View {
        AsyncButton(label: title, tone: Theme.ink, stretches: true, instant: true, showsLine: false, compact: true) {
            action()
        }
    }

    // MARK: Rows

    private func kindRow(_ kind: NotificationPrefs.Kind, isOn: Binding<Bool>) -> some View {
        let count = pending.filter { $0.identifier.hasPrefix(kind.prefix) }.count
        return Toggle(isOn: isOn) {
            label(kind.symbol, tint: tint(kind), title: kind.title, detail: kind.detail + (isOn.wrappedValue ? " · \(count) scheduled" : ""))
        }
        .tint(Theme.good)
        .padding(.vertical, 12)
    }

    private func tint(_ kind: NotificationPrefs.Kind) -> Color {
        switch kind {
        case .medicines: Theme.Card.medicines
        case .challenges: ChallengeStyle.accent(0)
        case .checkAlerts: Theme.Metric.red
        case .checkReminders: Sky.myHealth.eyebrow
        case .followUps: Theme.Card.symptoms
        case .cycle: CyclePhase.menstrual.color
        case .mens: MenStyle.accent
        case .morning: accent
        }
    }

    private func label(_ symbol: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(Typography.caption)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.subtext)
                    .fontWeight(.semibold)
                Text(detail)
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// At the dose, or 5, 10 or 15 minutes before: a full-width segmented row
    /// with short labels, so each option has room.
    private var earlyPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(early == 0 ? "Remind me at the dose time" : "Remind me \(early) minutes before each dose")
                .font(Typography.caption)
                .foregroundStyle(Theme.subtle)
                .contentTransition(.opacity)
            HStack(spacing: 4) {
                ForEach([0, 5, 10, 15], id: \.self) { minutes in
                    let isOn = early == minutes
                    Button {
                        withAnimation(.snappy(duration: 0.3)) { early = minutes }
                    } label: {
                        Text(minutes == 0 ? "On time" : "\(minutes) min")
                            .font(Typography.caption)
                            .fontWeight(.semibold)
                            .foregroundStyle(isOn ? Color.white : Theme.ink)
                            .lineLimit(1)
                            .fixedSize()
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background {
                                if isOn {
                                    Capsule().fill(Theme.Card.medicines)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(minutes == 0 ? "On time" : "\(minutes) minutes early")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(4)
            .background(.white.opacity(0.7), in: Capsule())
            .sensoryFeedback(.selection, trigger: early)
        }
    }

    private var morningTime: Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: morningMinute / 60, minute: morningMinute % 60, second: 0, of: .now) ?? .now },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                morningMinute = (parts.hour ?? 8) * 60 + (parts.minute ?? 0)
            }
        )
    }

    private func upcoming(_ date: Date, _ request: UNNotificationRequest) -> some View {
        let kind = NotificationPrefs.Kind.allCases.first { request.identifier.hasPrefix($0.prefix) }
        return HStack(spacing: 12) {
            Image(systemName: kind?.symbol ?? "bell.fill")
                .font(Typography.caption)
                .foregroundStyle(kind.map { tint($0) } ?? Theme.subtle)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(request.content.title)
                    .font(Typography.subtext)
                    .fontWeight(.medium)
                Text(Calendar.current.isDateInToday(date) ? "Today, \(date.formatted(date: .omitted, time: .shortened))" : date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private var divider: some View {
        Divider().overlay(Theme.ink.opacity(0.06)).padding(.leading, 46)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Typography.eyebrow)
                .eyebrowStyle()
                .foregroundStyle(Theme.subtle)
                .padding(.leading, 6)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content() }
                .padding(.horizontal, 14)
                .glassCard(radius: 24, shadow: false)
        }
        .padding(.top, 24)
    }

    // MARK: Doing

    private func changed() {
        NotificationPrefs.apply(in: context)
        Task {
            // Scheduling is asynchronous; read back once it's settled.
            try? await Task.sleep(for: .milliseconds(400))
            await refresh()
        }
    }

    private func refresh() async {
        let center = UNUserNotificationCenter.current()
        status = await center.notificationSettings().authorizationStatus
        pending = await center.pendingNotificationRequests()
    }

    private func sendTest() {
        let content = UNMutableNotificationContent()
        content.title = "VeyaWell notifications work"
        content.body = "This is how your reminders and alerts will look."
        content.sound = NotificationPrefs.sound
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "test.\(Date.now.timeIntervalSince1970)", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 4, repeats: false)), withCompletionHandler: nil)
        withAnimation(.snappy) { testSent = true }
        Task {
            try? await Task.sleep(for: .seconds(4))
            withAnimation(.snappy) { testSent = false }
        }
    }

    private static func fireDate(_ request: UNNotificationRequest) -> Date? {
        switch request.trigger {
        case let calendar as UNCalendarNotificationTrigger: calendar.nextTriggerDate()
        case let interval as UNTimeIntervalNotificationTrigger: interval.nextTriggerDate()
        default: nil
        }
    }
}
