import SwiftUI

/// Shared pieces for Personal Challenges. See DESIGN.md › Personal Challenges.
enum ChallengeStyle {
    /// The Overall Health Profile insight gradients, one per challenge kind.
    static func colors(_ index: Int) -> [Color] {
        let gradients = Theme.Profile.insightGradients
        return gradients[index % gradients.count]
    }

    static func gradient(_ index: Int) -> LinearGradient {
        LinearGradient(colors: colors(index), startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The deep end of the gradient, for rings, lines and text on light backgrounds.
    static func accent(_ index: Int) -> Color { colors(index)[0] }
}

/// Monday to Sunday of this week: a filled flame for each kept day.
struct WeekFlames: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let challenge: PersonalChallenge
    let accent: Color

    var body: some View {
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: Day.now)
        let mondayOffset = (calendar.component(.weekday, from: today) + 5) % 7
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - mondayOffset, to: today) }
        let labels = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                let key = Day.key(of: day, calendar: calendar)
                let kept = challenge.kept(on: key)
                let inWindow = key >= challenge.startDate && key <= challenge.endDate
                let missed = inWindow && day < today && !kept
                VStack(spacing: 6) {
                    Image(systemName: kept ? "flame.fill" : "flame")
                        .font(Typography.subtext)
                        .foregroundStyle(kept ? Color.white : (missed ? (photoTheme?.soft ?? Theme.subtle) : (photoTheme?.cream ?? Theme.ink).opacity(0.35)))
                        .frame(width: 38, height: 38)
                        .background(kept ? accent : (photoTheme.map { $0.cream.opacity(0.1) } ?? Theme.solid), in: Circle())
                        .overlay {
                            if calendar.isDate(day, inSameDayAs: today) {
                                Circle().stroke(accent, lineWidth: 2).padding(-3)
                            }
                        }
                    Text(labels[index])
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(calendar.weekdaySymbols[calendar.component(.weekday, from: day) - 1]): \(kept ? "kept" : (missed ? "missed" : "not logged"))")
            }
        }
    }
}

/// Back arrow with an optional trailing button, as on the other My Health screens.
struct ChallengeHeader<Trailing: View>: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var tint: Color = Theme.ink
    let onBack: () -> Void
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "arrow.left")
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Back")
            Spacer()
            trailing
        }
        .font(Typography.button)
        .foregroundStyle(photoTheme?.cream ?? tint)
        .buttonStyle(.plain)
        .padding(.horizontal, ScreenLayout.margin)
    }
}

extension ChallengeHeader where Trailing == EmptyView {
    init(tint: Color = Theme.ink, onBack: @escaping () -> Void) {
        self.init(tint: tint, onBack: onBack) { EmptyView() }
    }
}

extension Date {
    /// "12 Nov", for a day key (a challenge's start or finish): its own date in any time zone.
    var challengeDay: String { Day.local(self).formatted(.dateTime.day().month(.abbreviated)) }
}
