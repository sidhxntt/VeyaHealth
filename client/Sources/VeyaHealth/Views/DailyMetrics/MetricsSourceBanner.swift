import SwiftUI

/// Says whose numbers Daily Metrics is showing, at the top of every tab, whenever they aren't the
/// person's own: the demo account's samples, or nothing yet from Apple Health (with what to do,
/// including when iOS let nothing through). Hidden once Apple Health is read. See DESIGN.md › Daily Metrics.
struct MetricsSourceBanner: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    /// Changes whenever Apple Health is read, so this redraws.
    @AppStorage(HealthReadings.outcomeKey) private var outcome = ""
    @AppStorage(HealthReadings.refreshedKey) private var refreshed = 0.0

    var body: some View {
        let source = MetricsData.shared.source
        if source != .appleHealth {
            VStack(alignment: .leading, spacing: 8) {
                Label(title(source), systemImage: source == .sample ? "flask.fill" : "heart.text.square")
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                Text(message(source))
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                if HealthReadings.isAvailable {
                    AsyncButton(label: HealthReadings.asked ? "Read Apple Health again" : "Connect Apple Health", leadingSymbol: "heart.fill",
                                tone: (photoTheme?.cream ?? Theme.ink), savingLine: "Reading Apple Health…", savedLabel: "Done", savedLine: "", showsLine: false, compact: true) {
                        _ = await HealthReadings.connect()
                    }
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .adaptiveGlass()
            .accessibilityElement(children: .contain)
        }
    }

    private func title(_ source: MetricsData.Source) -> String {
        source == .sample ? "Sample numbers, not yours" : "Nothing from Apple Health yet"
    }

    private func message(_ source: MetricsData.Source) -> String {
        if !HealthReadings.isAvailable { return "Apple Health isn't available on this device, so there's nothing to show here." }
        if source == .sample {
            return "These are demo numbers. They don't count towards your score or set off checks. Connect Apple Health to see your own sleep, steps and heart rate."
        }
        if HealthReadings.asked, outcome == "noData" {
            return "Veya Health couldn't read anything. In the Settings app, open Health › Data Access & Devices › Veya Health and turn on Sleep, Steps and Heart Rate. With a watch, wear it to bed for sleep."
        }
        return "Daily Metrics reads your sleep, steps and heart rate from Apple Health on this iPhone. You choose what to share."
    }
}
