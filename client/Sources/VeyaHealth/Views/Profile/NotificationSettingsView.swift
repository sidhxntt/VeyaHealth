import Inject
import SwiftData
import SwiftUI
import UserNotifications

/// Notifications, from Profile & Settings: whether iOS lets Veya Health notify,
/// each kind on or off (with how many are scheduled), medicine timing, the
/// morning summary's time, sound, what's coming up next, and a test. Every
/// change reschedules straight away. See DESIGN.md › Notifications.
struct NotificationSettingsView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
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
    @AppStorage(NotificationPrefs.Kind.documents.key) private var documents = true
    @AppStorage(NotificationPrefs.earlyKey) private var early = 0
    @AppStorage(NotificationPrefs.morningMinuteKey) private var morningMinute = 8 * 60 + 30
    @AppStorage(NotificationPrefs.soundKey) private var sound = true

    @State private var status: UNAuthorizationStatus?
    @State private var pending: [UNNotificationRequest] = []
    @State private var testSent = false
    /// Coming up and the test notification, on a page of their own (7 Dec), slid in over the settings.
    @State private var showingUpcoming = false

    private let accent = Theme.Metric.orange

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    if showingUpcoming {
                        withAnimation(.spring(duration: 0.42, bounce: 0.12)) { showingUpcoming = false }
                    } else {
                        dismiss()
                    }
                } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
            }
            .padding(.horizontal, ScreenLayout.margin)

            ZStack {
            if showingUpcoming {
                upcomingPage
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .trailing)).combined(with: .opacity))
            } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Settings", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow))
                    Text("Notifications")
                        .font(Typography.heading)
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .padding(.top, 6)
                        .accessibilityAddTraits(.isHeader)

                    permissionCard
                        .padding(.top, 20)

                    group("What Veya Health sends") {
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
                        divider
                        kindRow(.documents, isOn: $documents)
                    }

                    group("Sound") {
                        Toggle(isOn: $sound) {
                            label("speaker.wave.2.fill", tint: Theme.Card.metrics, title: "Play a sound", detail: "Off makes every Veya Health notification silent; they still show.")
                        }
                        .tint(Theme.good)
                        .padding(.vertical, 12)
                    }

                    group("Scheduled") {
                        Button {
                            withAnimation(.spring(duration: 0.42, bounce: 0.12)) { showingUpcoming = true }
                        } label: {
                            HStack(spacing: 12) {
                                label("calendar.badge.clock", tint: Theme.Card.metrics, title: "Coming up",
                                      detail: "\(pending.count) scheduled · send a test notification")
                                Spacer(minLength: 8)
                                Image(systemName: "chevron.right")
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.7))
                            }
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 36)
                .animation(.snappy, value: medicines)
                .animation(.snappy, value: morning)
            }
            .transition(.asymmetric(insertion: .move(edge: .leading), removal: .move(edge: .leading)).combined(with: .opacity))
            }
            }
            .clipped()
            .scrollIndicators(.hidden)
        }
        .skyBackground(.myHealth)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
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
            ("bell.badge.fill", Theme.good, "Notifications are on", "iOS lets Veya Health notify you. Choose what it sends below.")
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
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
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
        .adaptiveGlass(radius: 24)
        .accessibilityElement(children: .contain)
    }

    /// Coming up (7 Dec, its own page): the next eight scheduled, then the test notification and the note.
    private var upcomingPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Eyebrow("Notifications", color: (photoTheme?.tone ?? Sky.myHealth.eyebrow))
                Text("Coming up")
                    .font(Typography.heading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)

                    group("Next up") {
                        let next = pending.compactMap { request -> (Date, UNNotificationRequest)? in
                            guard let date = Self.fireDate(request) else { return nil }
                            return (date, request)
                        }
                        .sorted { $0.0 < $1.0 }
                        .prefix(8)
                        if next.isEmpty {
                            Text(status == .denied ? "Nothing can be delivered while notifications are off in iOS Settings." : "Nothing scheduled right now.")
                                .font(Typography.subtext)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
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
                        tone: photoTheme.map { $0.cream.opacity(0.12) } ?? .white.opacity(0.75),
                        ink: (photoTheme?.cream ?? Theme.ink),
                        savingLine: "Sending…",
                        savedLabel: "Sent",
                        savedLine: "It arrives in a few seconds",
                        action: { sendTest() }
                    )
                    .frame(maxWidth: .infinity)
                    .disabled(status == .denied)
                    .opacity(status == .denied ? 0.4 : 1)
                    .padding(.top, 24)

                    Text("Check alerts are worked out when you open Veya Health. iOS keeps up to 64 scheduled notifications, so medicine reminders cover about the next two weeks and refill each time you open the app.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .simultaneousGesture(
            DragGesture(minimumDistance: 20).onEnded { value in
                if value.startLocation.x < 40, value.translation.width > 80, abs(value.translation.height) < 80 {
                    withAnimation(.spring(duration: 0.42, bounce: 0.12)) { showingUpcoming = false }
                }
            }
        )
    }

    private func actionButton(_ title: String, action: @escaping () -> Void) -> some View {
        AsyncButton(label: title, tone: (photoTheme?.cream ?? Theme.ink), stretches: true, instant: true, showsLine: false, compact: true) {
            action()
        }
    }

    // MARK: Rows

    private func kindRow(_ kind: NotificationPrefs.Kind, isOn: Binding<Bool>) -> some View {
        let count = pending.filter { $0.identifier.hasPrefix(kind.prefix) }.count
        // Documents come from the server when they're ready: nothing is scheduled on the phone.
        let scheduled = isOn.wrappedValue && kind != .documents ? " · \(count) scheduled" : ""
        return Toggle(isOn: isOn) {
            label(kind.symbol, tint: tint(kind), title: kind.title, detail: kind.detail + scheduled)
        }
        .tint(Theme.good)
        .padding(.vertical, 12)
    }

    private func tint(_ kind: NotificationPrefs.Kind) -> Color {
        switch kind {
        case .medicines: Theme.Card.medicines
        case .challenges: ChallengeStyle.accent(0)
        case .checkAlerts: Theme.Metric.red
        case .checkReminders: (photoTheme?.tone ?? Sky.myHealth.eyebrow)
        case .followUps: Theme.Card.symptoms
        case .cycle: CyclePhase.menstrual.color
        case .mens: MenStyle.accent
        case .morning: accent
        case .documents: Theme.Card.labs
        }
    }

    private func label(_ symbol: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // A tile in the photograph's light (Check reminders) gets a deep glyph: white on cream vanished (7 Dec).
            let light = photoTheme.map { tint == $0.cream || tint == $0.tone || tint == $0.soft } ?? false
            Image(systemName: symbol)
                .font(Typography.caption)
                .foregroundStyle(light ? (photoTheme?.deep ?? .white) : .white)
                .frame(width: 34, height: 34)
                .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.subtext)
                Text(detail)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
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
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .contentTransition(.opacity)
            // The app's one kind of single-choice pills (7 Dec): Construct's ink drop glides to the new choice,
            // stretching on the way and settling, with the drip, as everywhere else.
            GlideChips(
                chips: [0, 5, 10, 15].map { minutes in
                    GlideChips.Chip(id: "\(minutes)", title: minutes == 0 ? "On time" : "\(minutes) min", color: photoTheme?.cream ?? Theme.Card.medicines)
                },
                selection: Binding(get: { "\(early)" }, set: { value in
                    withAnimation(.snappy(duration: 0.3)) { early = Int(value) ?? 0 }
                }),
                margin: 0,
                again: .stay
            )
            .sensoryFeedback(.selection, trigger: early)
        }
    }

    private var morningTime: Binding<Date> {
        Binding(
            get: { Day.calendar.date(bySettingHour: morningMinute / 60, minute: morningMinute % 60, second: 0, of: .now) ?? .now },
            set: {
                let parts = Day.calendar.dateComponents([.hour, .minute], from: $0)
                morningMinute = (parts.hour ?? 8) * 60 + (parts.minute ?? 0)
            }
        )
    }

    private func upcoming(_ date: Date, _ request: UNNotificationRequest) -> some View {
        let kind = NotificationPrefs.Kind.allCases.first { request.identifier.hasPrefix($0.prefix) }
        return HStack(spacing: 12) {
            Image(systemName: kind?.symbol ?? "bell.fill")
                .font(Typography.caption)
                .foregroundStyle(kind.map { tint($0) } ?? (photoTheme?.soft ?? Theme.subtle))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(request.content.title)
                    .font(Typography.subtext)
                Text(Day.calendar.isDateInToday(date) ? "Today, \(date.formatted(date: .omitted, time: .shortened))" : date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute()))
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private var divider: some View {
        Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)).padding(.leading, 46)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Typography.eyebrow)
                .eyebrowStyle()
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .padding(.leading, 6)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content() }
                .padding(.horizontal, 14)
                .adaptiveGlass(radius: 24, shadow: false)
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
        content.title = "Veya Health notifications work"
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
