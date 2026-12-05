import SwiftUI
import UIKit

// Construct Design · confirm-pop, ported to SwiftUI. Its motion is tuned by hand: leave the physics.
// https://www.tobiadonadon.com/projects/construct/design?block=confirm-pop
//
// A destructive button that asks "are you sure?" by dividing in two. Press it and the pill pulls apart like a
// drop of liquid: a thread stretches between the halves, snaps, and you're holding two buttons, a pale "Keep"
// and a red "Delete". Keep (or wait 4 s: a darker wash drains off the red half as the clock) and they snap back
// into one. Delete and the red half swallows the other, says so, and the work runs. No dialog, no typing.
//
// The liquid is two capsules under a blur (7) and an alpha threshold, the design's goo filter; their colours
// are laid over the merged shape. The halves move on the design's spring (cubic-bezier .3, 1.65, .45, 1 over
// 0.62 s), the colours over 0.3 s; a pressed half squashes (0.94 × 0.9). Sounds: a pop as it divides
// (240 → 520Hz), a click as it closes (520 → 300Hz), a thud as it deletes (440 → 220Hz, then 180 → 90Hz).
//
// Veya Health's version: the app's type (`button`), the app's red and ink; `perform` is the real work (async,
// throwing): while it runs the merged red pill says `workingLabel`; when it worked it draws a check and says
// `doneLabel`; when it failed it goes back to rest and the error is a toast with "Try again". The design's
// self-play and demo reset are off. Reduced motion: the halves swap in place, no liquid.

struct ConfirmPop: View {
    var label: String
    var symbol: String = "trash"
    var confirmLabel: String = "Delete"
    var cancelLabel: String = "Keep"
    var workingLabel: String = "Deleting…"
    var doneLabel: String = "Deleted"
    var tone: Color = Color(hex: 0xE5484D)
    /// Seconds before an unanswered question closes itself.
    var timeout: Double = 4
    /// What the toast says if `perform` fails.
    var failure: String = "Couldn't delete"
    let perform: @MainActor () async throws -> Void
    var onCancel: () -> Void = {}

    private enum Phase { case rest, ask, working, done }
    private typealias Who = ConfirmPopWho

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var phase: Phase = .rest
    @State private var pressed: Who?
    @State private var clock: Double = 1
    @State private var closer: Task<Void, Never>?

    private static let spring = Animation.timingCurve(0.3, 1.65, 0.45, 1, duration: 0.62)
    private static let ink = Color(hex: 0x17181A)

    /// Where the two halves are, in hundredths of the stage's width, and their colours.
    private var layout: (ax: Double, aw: Double, bx: Double, bw: Double, ac: Color, bc: Color, split: Double) {
        switch phase {
        case .rest: (0, 64, 36, 64, Self.ink, Self.ink, 50)
        case .ask: (-10, 41, 44, 66, .white, tone, 37.5)
        case .working, .done: (30, 40, 2, 96, tone, tone, 100)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = min(310, max(216, geo.size.width * 0.56))
            let h = min(78, max(56, geo.size.width * 0.144))
            stage(w: w, h: h)
                .frame(maxWidth: .infinity)
        }
        .frame(height: 78)
        .accessibilityAction(.escape) { back(byUser: true) }
    }

    private func stage(w: CGFloat, h: CGFloat) -> some View {
        let l = layout
        let u = w / 100
        return ZStack(alignment: .topLeading) {
            liquid(w: w, h: h, l: l)
            // At rest: the one button.
            button(.main, x: 0, width: w, h: h, shown: phase == .rest) {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                    Text(label)
                }
                .foregroundStyle(.white)
            } action: { ask() }
            // Asked: the safe half, and the red one with its clock.
            button(.keep, x: l.ax * u, width: l.aw * u, h: h, shown: phase == .ask) {
                Text(cancelLabel).foregroundStyle(Self.ink)
            } action: { back(byUser: true) }
            // The clock: a darker wash that drains off the red half, toward its right end.
            Capsule()
                .fill(.black.opacity(0.11))
                .frame(width: max(0, l.bw * u * clock), height: h)
                .frame(width: max(1, l.bw * u), height: h, alignment: .trailing)
                .clipShape(Capsule())
                .offset(x: l.bx * u)
                .opacity(phase == .ask && !reduced ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            button(.yes, x: l.bx * u, width: l.bw * u, h: h, shown: phase == .ask) {
                Text(confirmLabel).foregroundStyle(.white)
            } action: { confirm() }
            // Done: it says so.
            HStack(spacing: 8) {
                if phase == .done {
                    Tick()
                        .trim(from: 0, to: phase == .done ? 1 : 0)
                        .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: 20, height: 20)
                        .transition(.opacity)
                }
                Text(phase == .done ? doneLabel : workingLabel)
            }
            .font(Typography.button)
            .foregroundStyle(.white)
            .frame(width: w, height: h)
            .opacity(phase == .working || phase == .done ? 1 : 0)
            .scaleEffect(phase == .working || phase == .done ? 1 : 0.8)
            .animation(.timingCurve(0.3, 1.65, 0.45, 1, duration: 0.5).delay(0.12), value: phase)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
        }
        .frame(width: w, height: h, alignment: .topLeading)
    }

    /// The two blobs under the goo: blur, then a hard alpha edge, so they pull apart with a thread.
    private func liquid(w: CGFloat, h: CGFloat, l: (ax: Double, aw: Double, bx: Double, bw: Double, ac: Color, bc: Color, split: Double)) -> some View {
        let u = w / 100
        let pad = w * 0.16
        let squashA: CGSize = pressed == .main || pressed == .keep ? (pressed == .main ? CGSize(width: 0.965, height: 0.9) : CGSize(width: 0.94, height: 0.9)) : CGSize(width: 1, height: 1)
        let squashB: CGSize = pressed == .main || pressed == .yes ? (pressed == .main ? CGSize(width: 0.965, height: 0.9) : CGSize(width: 0.94, height: 0.9)) : CGSize(width: 1, height: 1)
        let blobs = ZStack(alignment: .topLeading) {
            Capsule()
                .frame(width: max(1, l.aw * u), height: h)
                .scaleEffect(squashA)
                .offset(x: pad + l.ax * u)
            Capsule()
                .frame(width: max(1, l.bw * u), height: h)
                .scaleEffect(squashB)
                .offset(x: pad + l.bx * u)
        }
        .frame(width: w + pad * 2, height: h + 24, alignment: .leading)
        .animation(.timingCurve(0.3, 1.65, 0.45, 1, duration: 0.22), value: pressed)

        let colours = HStack(spacing: 0) {
            l.ac.frame(width: pad + l.split * u)
            l.bc
        }
        .frame(width: w + pad * 2, height: h + 24)
        .animation(.easeInOut(duration: 0.3), value: phase)

        return Group {
            if reduced {
                colours.mask(blobs)
            } else {
                colours.mask {
                    Canvas { ctx, size in
                        ctx.addFilter(.alphaThreshold(min: 10.0 / 24.0 + 0.01, color: .white))
                        ctx.addFilter(.blur(radius: 7))
                        ctx.drawLayer { layer in
                            if let shape = ctx.resolveSymbol(id: 0) {
                                layer.draw(shape, at: CGPoint(x: size.width / 2, y: size.height / 2))
                            }
                        }
                    } symbols: {
                        blobs.tag(0)
                    }
                }
            }
        }
        .frame(width: w + pad * 2, height: h + 24)
        .offset(x: -pad, y: -12)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func button<Label: View>(_ who: Who, x: CGFloat, width: CGFloat, h: CGFloat, shown: Bool,
                                     @ViewBuilder label: () -> Label, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label()
                .font(Typography.button)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: max(1, width), height: h)
                .contentShape(Capsule())
        }
        .buttonStyle(PressReport(who: who, pressed: $pressed))
        .offset(x: x)
        .opacity(shown ? 1 : 0)
        .scaleEffect(shown ? (pressed == who ? 0.95 : 1) : 0.8)
        .animation(shown ? .timingCurve(0.3, 1.65, 0.45, 1, duration: 0.5).delay(0.12) : .easeOut(duration: 0.16), value: shown)
        .animation(.timingCurve(0.3, 1.65, 0.45, 1, duration: 0.12), value: pressed)
        .allowsHitTesting(shown)
        .accessibilityHidden(!shown)
    }

    // MARK: The life of the question

    private func ask() {
        guard phase == .rest else { return }
        BoardSound.confirmPop(.ask)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(reduced ? .easeInOut(duration: 0.12) : Self.spring) { phase = .ask }
        // The clock drains off the red half, 0.3 s in; an unanswered question closes itself.
        clock = 1
        withAnimation(.linear(duration: timeout).delay(0.3)) { clock = 0 }
        closer?.cancel()
        closer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(timeout))
            guard !Task.isCancelled else { return }
            back(byUser: false)
        }
    }

    private func back(byUser: Bool) {
        guard phase == .ask else { return }
        closer?.cancel()
        withAnimation(reduced ? .easeInOut(duration: 0.12) : Self.spring) { phase = .rest }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { clock = 1 }
        if byUser {
            BoardSound.confirmPop(.back)
            onCancel()
        }
    }

    private func confirm() {
        guard phase == .ask else { return }
        closer?.cancel()
        BoardSound.confirmPop(.confirm)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        withAnimation(reduced ? .easeInOut(duration: 0.12) : Self.spring) { phase = .working }
        Task { @MainActor in
            do {
                try await perform()
                withAnimation(.timingCurve(0.5, 0, 0.2, 1, duration: 0.34).delay(0.22)) { phase = .done }
            } catch {
                withAnimation(reduced ? .easeInOut(duration: 0.12) : Self.spring) { phase = .rest }
                Toasts.shared.error(failure, SyncEngine.describe(error), id: "confirm-\(label)")
            }
        }
    }
}

enum ConfirmPopWho { case main, keep, yes }

/// Reports which half is under a finger, so its blob squashes with it.
private struct PressReport: ButtonStyle {
    let who: ConfirmPopWho
    @Binding var pressed: ConfirmPopWho?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, down in
                if down {
                    pressed = who
                } else if pressed == who {
                    pressed = nil
                }
            }
    }
}

/// The design's tick: M5 10.4 L8.6 14 L15 6.6 in 20 × 20.
private struct Tick: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 20
        var p = Path()
        p.move(to: CGPoint(x: 5 * k, y: 10.4 * k))
        p.addLine(to: CGPoint(x: 8.6 * k, y: 14 * k))
        p.addLine(to: CGPoint(x: 15 * k, y: 6.6 * k))
        return p
    }
}
