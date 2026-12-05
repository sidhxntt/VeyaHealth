import SwiftUI

/// Care+'s short take on an insight, on a soft purple panel: the sparkles mark,
/// "Care+", and "Ask Care+ ›" (opens the chat with the topic pinned), then the
/// take. Shows the written-in-advance text until the on-device one is ready,
/// then fades to it. `onColor` is for gradient or ink cards.
/// See DESIGN.md › Care+ everywhere.
struct CareTakeView: View {
    let topic: CareTopic
    var onColor = false

    @Environment(\.openCare) private var openCare
    /// On a photograph: the panel a faint wash of its light, the words in its light (no purple on the dark).
    @Environment(\.photoTheme) private var photo

    var body: some View {
        let takes = CareTakes.shared
        let written = takes.text(for: topic)
        let accent: Color = onColor ? .white : (photo?.cream ?? Sky.myHealth.eyebrow)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text("Care+")
                if takes.isWriting(topic) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(accent)
                        .accessibilityLabel("Care+ is writing")
                }
                Spacer(minLength: 8)
                // Hidden while nothing can answer: no Apple Intelligence here and Care+ paused on the server.
                if CareAdvisor.canAnswer {
                    Button { openCare(topic) } label: {
                        HStack(spacing: 3) {
                            Text("Ask Care+")
                            Image(systemName: "chevron.right")
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens a Care+ chat about this")
                } else {
                    // Keeps the row's height.
                    Color.clear.frame(width: 1, height: 30)
                }
            }
            .font(Typography.caption)
            .foregroundStyle(accent)

            Text(written ?? topic.take)
                .font(Typography.subtext)
                .foregroundStyle(onColor ? Color.white : (photo?.cream.opacity(0.9) ?? Theme.ink))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
                .animation(.easeInOut(duration: 0.35), value: written)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(onColor ? Color.white.opacity(0.16) : (photo.map { $0.cream.opacity(0.08) } ?? Theme.Metric.purple.opacity(0.09)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .task(id: CareTakes.key(for: topic)) { takes.request(topic) }
    }
}
