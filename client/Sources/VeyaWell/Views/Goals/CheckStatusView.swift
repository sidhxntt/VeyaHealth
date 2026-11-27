import SwiftData
import SwiftUI

/// Where a check stands right now, worked out by `CheckEngine` from the records:
/// a pill on the goals list, or a card on the check's detail.
struct CheckStatusView: View {
    let goal: PersonalGoal
    var full = false

    @Query private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]
    @Query private var medications: [Medication]
    @Query(sort: \WorkoutPlan.createdAt, order: .reverse) private var plans: [WorkoutPlan]
    @Query private var goals: [PersonalGoal]
    @Query private var logs: [GoalLog]
    @Query private var doseLogs: [DoseLog]

    var body: some View {
        let _ = (logs.count, doseLogs.count)
        let status = CheckEngine.status(for: goal, records: .init(notes: notes, documents: documents, medications: medications, plan: plans.first, goals: goals))
        let style = Self.style(status.state)
        if full {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: style.symbol)
                        .font(Typography.subtext)
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(style.color, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(style.label.uppercased())
                            .font(Typography.eyebrow)
                            .tracking(1.2)
                            .foregroundStyle(style.color)
                        Text(status.headline)
                            .font(Typography.button)
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text(status.detail)
                    .font(Typography.subtext)
                    .foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
                let fired = CheckEngine.firedDays(goal).count
                Text(status.state == .reminder || status.state == .unsupported
                     ? "VeyaWell sends this as a notification."
                     : "Checked every time you open VeyaWell\(fired > 0 ? " · went off on \(fired) day\(fired == 1 ? "" : "s") so far" : "").")
                    .font(Typography.caption)
                    .foregroundStyle(Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(radius: 22, shadow: false)
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(status.state == .triggered ? style.color.opacity(0.6) : .clear, lineWidth: 1.5))
            .accessibilityElement(children: .combine)
        } else {
            Label(status.state == .triggered ? status.headline : style.short(status), systemImage: style.symbol)
                .font(Typography.caption)
                .fontWeight(.semibold)
                .foregroundStyle(status.state == .triggered ? Color.white : style.color)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(status.state == .triggered ? style.color : Color.white.opacity(0.6), in: Capsule())
                .accessibilityLabel("Check status: \(status.headline)")
        }
    }

    struct Style {
        let symbol: String
        let color: Color
        let label: String
        func short(_ status: CheckStatus) -> String {
            switch status.state {
            case .clear: "All clear"
            case .reminder: status.headline
            case .unsupported: "Can't check yet"
            case .triggered: status.headline
            }
        }
    }

    static func style(_ state: CheckStatus.State) -> Style {
        switch state {
        case .triggered: Style(symbol: "exclamationmark.triangle.fill", color: Theme.Metric.red, label: "Went off")
        case .clear: Style(symbol: "checkmark.circle.fill", color: Theme.good, label: "All clear")
        case .reminder: Style(symbol: "bell.fill", color: Sky.myHealth.eyebrow, label: "Reminder")
        case .unsupported: Style(symbol: "questionmark.circle.fill", color: Theme.subtle, label: "Not checked yet")
        }
    }
}
