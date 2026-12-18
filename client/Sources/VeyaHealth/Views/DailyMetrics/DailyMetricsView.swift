import Inject
import SwiftUI

/// Daily Metrics, after the stories: asks for an Apple Watch first, then
/// Overview / Sleep / Activity / Vitals under a glass tab bar, on the blue sky.
struct DailyMetricsView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var onHome: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    // On once Connect was tapped (it travels with the account); each iPhone still asks Apple Health for itself.
    @AppStorage(ProfileKeys.watchConnected) private var watchConnected = false
    /// When Apple Health was last read: the tabs are rebuilt with the new numbers.
    @AppStorage(HealthReadings.refreshedKey) private var refreshed = 0.0
    @State private var tab: MetricsTab

    init(onHome: @escaping () -> Void = {}, initialTab: MetricsTab = .overview) {
        self.onHome = onHome
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 0) {
            header

            if watchConnected {
                tabContent
                    .transition(.opacity)
            } else {
                ConnectWatchView {
                    // Apple Health's sheet first; the tabs open whatever it lets through, and say so when it's nothing.
                    _ = await HealthReadings.connect()
                    withAnimation(.easeInOut(duration: 0.35)) { watchConnected = true }
                }
                .transition(.opacity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if watchConnected {
                MetricsNavBar(selection: $tab)
            }
        }
        .skyBackground(.metrics)
        .task {
            // Connected before everything was read (7 Dec): Apple Health's sheet once more, for the new kinds.
            await HealthReadings.askForNewKinds()
            if HealthReadings.isDue { await HealthReadings.refresh() }
        }
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .enableInjection()
    }

    /// Back, the current tab's name as an eyebrow, and Home.
    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Back")
            Spacer()
            Eyebrow(watchConnected && tab != .overview ? "Daily Metrics · \(tab.title)" : "Daily Metrics", color: (photoTheme?.tone ?? Sky.metrics.eyebrow))
                .contentTransition(.opacity)
            Spacer()
            Button(action: onHome) {
                Image("HomeIcon")
                    .frame(width: 44, height: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Home")
        }
        .font(Typography.button)
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .buttonStyle(.plain)
        .padding(.horizontal, MetricsLayout.margin)
    }

    @ViewBuilder private var tabContent: some View {
        Group {
            switch tab {
            case .overview: OverviewTab(onOpen: { next in withAnimation(.spring(duration: 0.35, bounce: 0.2)) { tab = next } })
            case .sleep: SleepTab()
            case .activity: ActivityTab()
            case .vitals: VitalsTab()
            }
        }
        .id("\(tab.rawValue)-\(refreshed)")
        .transition(.opacity)
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Connect

/// Shown until Apple Health is connected.
struct ConnectWatchView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let onConnect: () async -> Void

    var body: some View {
        EmptyStateView(
            art: "Watch",
            artHeight: 170,
            tint: (photoTheme?.tone ?? Sky.metrics.eyebrow),
            eyebrow: "Not connected",
            title: "Connect your watch to get started",
            message: "Daily Metrics reads your sleep, activity and heart data from Apple Health.",
            benefits: [
                EmptyStateBenefit(symbol: "moon.zzz.fill", title: "Sleep", detail: "Stages, schedule and what happened overnight"),
                EmptyStateBenefit(symbol: "flame.fill", title: "Activity", detail: "Steps, rings and workouts"),
                EmptyStateBenefit(symbol: "heart.fill", title: "Vitals", detail: "Heart rate, HRV, blood oxygen and more"),
            ],
            actionTitle: "Connect Apple Health",
            actionSymbol: "applewatch",
            action: { Task { await onConnect() } },
            footnote: "You choose what to share. It stays on this iPhone.",
            margin: MetricsLayout.margin
        )
    }
}

#Preview("Connect") {
    DailyMetricsView()
}
