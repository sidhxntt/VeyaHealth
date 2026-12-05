import SwiftUI
import UIKit

// Construct Design · async-button, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=async-button

/// One button, nothing around it, that tells the truth about the request. Press it and it folds into a
/// circle whose ring is the spinner. If the save lands, the ring closes and turns into a check while the
/// button springs open to "Saved" in green. If it fails, the circle turns red and shakes like a head
/// saying no (a real spring: hard at first, dying out), opens into "Retry", and the line under it
/// becomes the reason. Its width always springs to the width of its next label: nothing jumps.
/// `instant` makes it a plain step (no ring, no result): it presses and calls `action` at once, and still
/// springs to the width of a new label.
/// Reduce Motion: no shake and no width spring; the colours and icons still change.
struct AsyncButton: View {
    enum Phase: Equatable { case idle, loading, success, error }

    let label: String
    /// An icon after the idle label (an arrow, a tick).
    var symbol: String?
    /// An icon before the idle label (a camera).
    var leadingSymbol: String?
    /// An image from the asset catalogue before the idle label (a logo), 20pt.
    var leadingAsset: String?
    /// The idle colour.
    var tone: Color = Theme.ink
    /// The idle label's colour (dark on a white button). The ring, check and retry are white on their fills.
    var ink: Color = .white
    /// Fill the width it's offered (side-by-side buttons, matching widths). It still folds into the circle.
    var stretches = false
    /// The line under the button while idle; nil leaves it empty.
    var idleLine: String?
    var savingLine = "Saving…"
    var savedLabel = "Saved"
    var savedLine = "All changes saved"
    var instant = false
    /// Whether the line under the button shows (and keeps its room).
    var showsLine = true
    /// A smaller pill (40pt, `subtext`), for a secondary action.
    var compact = false
    /// The work. Return to succeed, throw to fail (the error's description becomes the reason).
    let action: () async throws -> Void
    /// Called once "Saved" has been seen.
    var onSaved: () -> Void = {}

    init(
        label: String,
        symbol: String? = nil,
        leadingSymbol: String? = nil,
        leadingAsset: String? = nil,
        tone: Color = Theme.ink,
        ink: Color = .white,
        stretches: Bool = false,
        idleLine: String? = nil,
        savingLine: String = "Saving…",
        savedLabel: String = "Saved",
        savedLine: String = "All changes saved",
        instant: Bool = false,
        showsLine: Bool = true,
        compact: Bool = false,
        action: @escaping () async throws -> Void,
        onSaved: @escaping () -> Void = {}
    ) {
        self.label = label
        self.symbol = symbol
        self.leadingSymbol = leadingSymbol
        self.leadingAsset = leadingAsset
        self.tone = tone
        self.ink = ink
        self.stretches = stretches
        self.idleLine = idleLine
        self.savingLine = savingLine
        self.savedLabel = savedLabel
        self.savedLine = savedLine
        self.instant = instant
        self.showsLine = showsLine
        self.compact = compact
        self.action = action
        self.onSaved = onSaved
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.isEnabled) private var isEnabled
    /// On a photograph the button casts no coloured glow (a light fill's shadow reads as a halo on the dark).
    @Environment(\.photoTheme) private var photoTheme
    /// Off: no coloured glow under the button anywhere (the intro's sign-in buttons, 6 Dec).
    @Environment(\.buttonGlow) private var glows
    @State private var phase: Phase = .idle
    @State private var reason = ""
    @State private var shakes = 0

    private static let ok = Color(hex: 0x12A150)
    private static let err = Color(hex: 0xE5484D)
    private static let mute = Color(hex: 0x737270)
    private var height: CGFloat { compact ? 40 : 56 }
    /// The labels and the line under the button come in on this (they rise and settle).
    private static var settle: Animation { .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.46) }

    /// The words: on a photograph, a light (cream) button gets the photograph's deep shade, whatever was asked
    /// for, so its words never vanish as white on cream (5 Dec).
    private var inkShown: Color {
        if let photo = photoTheme, tone == photo.cream || tone == .white { return photo.deep }
        return ink
    }

    private var fill: Color {
        switch phase {
        case .success: Self.ok
        case .error: Self.err
        default: (photoTheme != nil && tone == .white) ? (photoTheme?.cream ?? tone) : tone
        }
    }

    private var text: String {
        switch phase {
        case .idle: label
        case .loading: ""
        case .success: savedLabel
        case .error: "Retry"
        }
    }

    private var line: String {
        switch phase {
        case .idle: idleLine ?? ""
        case .loading: savingLine
        case .success: savedLine
        case .error: reason
        }
    }

    /// Folding into the circle is quick and plain; opening out springs past and settles.
    private var widthSpring: Animation? {
        guard !reduced else { return nil }
        return phase == .loading
            ? .timingCurve(0.5, 0, 0.2, 1, duration: 0.32)
            : .timingCurve(0.3, 1.5, 0.4, 1, duration: 0.52)
    }

    var body: some View {
        VStack(spacing: 16) {
            Button(action: press) {
                face
            }
            .buttonStyle(Press())
            .allowsHitTesting(phase == .idle || phase == .error)
            .keyframeAnimator(initialValue: 0.0, trigger: shakes) { content, x in
                content.offset(x: reduced ? 0 : x)
            } keyframes: { _ in
                // x = 10·e^(−7.5t)·sin(2π·7t): hard at first, dying out over 0.6s.
                KeyframeTrack {
                    CubicKeyframe(7.6, duration: 0.036)
                    CubicKeyframe(-4.5, duration: 0.071)
                    CubicKeyframe(2.6, duration: 0.072)
                    CubicKeyframe(-1.5, duration: 0.071)
                    CubicKeyframe(0.9, duration: 0.071)
                    CubicKeyframe(-0.5, duration: 0.071)
                    CubicKeyframe(0, duration: 0.2)
                }
            }
            .accessibilityLabel(Text(phase == .loading ? "Saving" : text))

            if showsLine {
                hint
            }
        }
        .onChange(of: label) { _, _ in
            // A new idle label (the next step) clears any result.
            if phase != .loading { phase = .idle }
        }
    }

    // MARK: The button

    private var face: some View {
        HStack(spacing: 8) {
            if phase != .idle {
                icon
                    .frame(width: compact ? 18 : 24, height: compact ? 18 : 24)
            }
            if phase != .loading {
                HStack(spacing: 8) {
                    if phase == .idle, let leadingAsset {
                        Image(leadingAsset)
                            .resizable()
                            .scaledToFit()
                            .frame(width: compact ? 16 : 20, height: compact ? 16 : 20)
                            .accessibilityHidden(true)
                    }
                    if phase == .idle, let leadingSymbol {
                        Image(systemName: leadingSymbol)
                            .accessibilityHidden(true)
                    }
                    // One line, never broken or cut: the pill takes the label's width.
                    Text(text)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    if phase == .idle, let symbol {
                        Image(systemName: symbol)
                    }
                }
                .font(compact ? Typography.subtext : Typography.button)
                .id(text)
                .transition(reduced ? .opacity : .asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 12)).combined(with: .scale(scale: 0.9)),
                    removal: .opacity
                ))
            }
        }
        .foregroundStyle(phase == .idle || (phase == .loading && photoTheme != nil) ? inkShown : .white)
        .padding(.leading, phase == .loading ? 0 : (phase == .idle ? (compact ? 18 : 30) : (compact ? 14 : 20)))
        .padding(.trailing, phase == .loading ? 0 : (phase == .idle ? (compact ? 18 : 30) : (compact ? 18 : 26)))
        .frame(width: phase == .loading ? height : nil, height: height)
        .frame(maxWidth: stretches && phase != .loading ? .infinity : nil)
        .background(Capsule().fill(fill))
        .overlay(
            Capsule().strokeBorder(
                LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .top, endPoint: .center),
                lineWidth: 1
            )
        )
        .shadow(color: fill.opacity(photoTheme == nil && glows ? (compact ? 0.3 : 0.45) : 0), radius: compact ? 8 : 13, y: compact ? 7 : 12)
        .contentShape(Capsule())
        .animation(.easeInOut(duration: 0.26), value: fill)
        .animation(widthSpring, value: phase)
        .animation(reduced ? nil : .timingCurve(0.3, 1.5, 0.4, 1, duration: 0.52), value: label)
    }

    /// The ring (spinning while it waits), then the check or the retry arrow.
    private var icon: some View {
        ZStack {
            TimelineView(.animation(paused: phase != .loading)) { timeline in
                let turn = timeline.date.timeIntervalSinceReferenceDate / (reduced ? 1.6 : 0.76)
                Circle()
                    .trim(from: 0, to: phase == .loading ? 0.28 : 1)
                    .stroke(inkShown, style: StrokeStyle(lineWidth: 2.3, lineCap: .round))
                    .rotationEffect(.degrees(-90 + (phase == .loading ? (turn.truncatingRemainder(dividingBy: 1)) * 360 : 0)))
                    .padding(3)
                    .opacity(phase == .loading ? 1 : 0)
                    .animation(.easeOut(duration: 0.3), value: phase)
            }
            Check()
                .trim(from: 0, to: phase == .success ? 1 : 0)
                .stroke(.white, style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
                .animation(phase == .success ? .timingCurve(0.3, 0.7, 0.3, 1, duration: 0.32).delay(0.14) : nil, value: phase)
            Image(systemName: "arrow.counterclockwise")
                .font(Typography.subtext)
                .opacity(phase == .error ? 1 : 0)
                .scaleEffect(phase == .error ? 1 : 0.3)
                .rotationEffect(.degrees(phase == .error ? 0 : 90))
                .animation(phase == .error ? .timingCurve(0.3, 0.7, 0.3, 1, duration: 0.36).delay(0.22) : nil, value: phase)
        }
        .accessibilityHidden(true)
    }

    /// The line under the button: a dot (beating while it waits) and what's happening.
    private var hint: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(phase == .success ? Self.ok : phase == .error ? Self.err : phase == .loading ? tone : Color(hex: 0xC9C8C4))
                .frame(width: 6, height: 6)
                .phaseAnimator(phase == .loading && !reduced ? [false, true] : [false]) { dot, faded in
                    dot.opacity(faded ? 0.25 : 1).scaleEffect(faded ? 0.7 : 1)
                } animation: { _ in .easeInOut(duration: 0.7) }
            Text(line)
                .font(Typography.caption)
                .foregroundStyle(phase == .error ? Self.err : Self.mute)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .opacity(line.isEmpty ? 0 : 1)
        .frame(minHeight: 18)
        .id(phase)
        .transition(reduced ? .opacity : .opacity.combined(with: .offset(y: 7)).combined(with: .scale(scale: 0.96)))
        .animation(reduced ? nil : .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.42), value: phase)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    // MARK: Pressing

    private func press() {
        guard isEnabled, phase == .idle || phase == .error else { return }
        BoardSound.play(.asyncClick)
        if instant {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            Task { @MainActor in try? await action() }
            return
        }
        reason = ""
        withAnimation(Self.settle) { phase = .loading }
        Task { @MainActor in
            let started = Date.now
            var failure: Error?
            do { try await action() } catch { failure = error }
            // Long enough for the ring to be seen turning.
            let waited = Date.now.timeIntervalSince(started)
            if waited < 0.7 { try? await Task.sleep(for: .milliseconds(Int((0.7 - waited) * 1000))) }
            if let failure {
                reason = (failure as? LocalizedError)?.errorDescription ?? "Couldn't save. Nothing was lost."
                withAnimation(Self.settle) { phase = .error }
                shakes += 1
                BoardSound.play(.asyncError)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                UIAccessibility.post(notification: .announcement, argument: "Couldn't save. \(reason)")
            } else {
                withAnimation(Self.settle) { phase = .success }
                BoardSound.play(.asyncSaved)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                UIAccessibility.post(notification: .announcement, argument: savedLabel)
                try? await Task.sleep(for: .milliseconds(900))
                onSaved()
            }
        }
    }
}

/// Under a finger the button gives (to 94%, fast), and springs back.
private struct Press: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? 0.94 : 1)
            .animation(
                configuration.isPressed ? .easeOut(duration: 0.09) : .timingCurve(0.3, 1.7, 0.5, 1, duration: 0.22),
                value: configuration.isPressed
            )
    }
}

/// The check, drawn in a 20 × 20 box: m6.2 10.4 2.6 2.6 5-5.4.
private struct Check: Shape {
    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / 20
        var path = Path()
        path.move(to: CGPoint(x: 6.2 * k, y: 10.4 * k))
        path.addLine(to: CGPoint(x: 8.8 * k, y: 13 * k))
        path.addLine(to: CGPoint(x: 13.8 * k, y: 7.6 * k))
        return path
    }
}

extension EnvironmentValues {
    /// Whether an `AsyncButton` casts its coloured glow (on by default; off on a photograph regardless).
    @Entry var buttonGlow = true
}
