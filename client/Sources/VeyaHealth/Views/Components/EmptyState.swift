import SwiftUI

/// One thing the user gets once they start: an icon, a short title, a detail.
struct EmptyStateBenefit: Identifiable {
    let symbol: String
    let title: String
    let detail: String
    var id: String { title }
}

/// A full-screen empty state (Daylight): the screen's heading, the animated art
/// (no glow, no shadows: only the button has one), an eyebrow, a title and a line of copy,
/// what you'll get in a glass card, then the main action. See DESIGN.md › Empty states.
struct EmptyStateView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    /// The screen's own heading, top-left, when the screen has one.
    var heading: String? = nil
    let art: String
    var artHeight: CGFloat = 150
    /// The feature's colour: the glow, eyebrow and benefit icons.
    let tint: Color
    let eyebrow: String
    let title: String
    let message: String
    var benefits: [EmptyStateBenefit] = []
    let actionTitle: String
    var actionSymbol: String? = "plus"
    let action: () -> Void
    var secondaryTitle: String? = nil
    var secondaryAction: () -> Void = {}
    var footnote: String? = nil
    var margin: CGFloat = ScreenLayout.margin
    /// False when it sits inside a page that already scrolls.
    var scrolls = true

    @State private var appeared = false

    var body: some View {
        Group {
            if scrolls {
                ScrollView { content }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
            } else {
                content
            }
        }
        .onAppear { appeared = true }
    }

    private var content: some View {
        VStack(spacing: 0) {
            if let heading {
                Text(heading.replacingOccurrences(of: "\n", with: " "))
                    .font(Typography.heading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 8)
            }

            stage
                .reveal(appeared, delay: 0.05)

            VStack(spacing: 8) {
                Eyebrow(eyebrow, color: tint)
                Text(title)
                    .font(Typography.cardTitle)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 4)
            .reveal(appeared, delay: 0.12)

            if !benefits.isEmpty {
                VStack(spacing: 14) {
                    ForEach(benefits) { benefit in
                        HStack(spacing: 12) {
                            Image(systemName: benefit.symbol)
                                .font(Typography.subtext)
                                .foregroundStyle(tint)
                                .frame(width: 36, height: 36)
                                .background(tint.opacity(0.14), in: Circle())
                            VStack(alignment: .leading, spacing: 1) {
                                Text(benefit.title)
                                    .font(Typography.subtext)
                                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                Text(benefit.detail)
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(16)
                // No shadow: on these screens only the button has one.
                .adaptiveGlass(radius: 24, shadow: false)
                .padding(.top, 22)
                .reveal(appeared, delay: 0.19)
            }

            VStack(spacing: 14) {
                AsyncButton(label: actionTitle, leadingSymbol: actionSymbol, tone: (photoTheme?.cream ?? Theme.ink), ink: photoTheme?.deep ?? .white, instant: true, showsLine: false) {
                    action()
                }

                if let secondaryTitle {
                    Button(secondaryTitle, action: secondaryAction)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .buttonStyle(.plain)
                }
                if let footnote {
                    Label(footnote, systemImage: "lock.fill")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            .padding(.top, 22)
            .reveal(appeared, delay: 0.24)
        }
        .padding(.horizontal, margin)
        .padding(.bottom, 24)
    }

    /// The art on its own: no glow behind it (it read as a shadow), so only the button has one.
    private var stage: some View {
        ZStack {
            LottieArt(art)
                .frame(height: artHeight)
                .bobbing(6, duration: 2)
        }
        .frame(height: 220)
        .accessibilityHidden(true)
    }
}

/// A small empty state inside a page: an icon on a tinted disc, a title, a line
/// and an optional button, on glass. For "nothing matches" and empty sections.
struct InlineEmptyState: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let symbol: String
    let title: String
    let message: String
    var tint: Color = Theme.subtle
    var actionTitle: String? = nil
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(Typography.cardTitle)
                .foregroundStyle(tint)
                .frame(width: 56, height: 56)
                .background(tint.opacity(0.14), in: Circle())
            Text(title)
                .font(Typography.button)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            Text(message)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle {
                AsyncButton(label: actionTitle, tone: (photoTheme?.cream ?? Theme.ink), ink: photoTheme?.deep ?? .white, instant: true, showsLine: false, compact: true) {
                    action()
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity)
        .adaptiveGlass(radius: 24, shadow: false)
        .accessibilityElement(children: .combine)
    }
}
