// Construct Design · runa. Its motion is tuned by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=runa

import SwiftData
import SwiftUI
import UIKit

/// The medicine vial: Construct Design's Rūna hero, its phone layout, reading the person's own prescriptions.
/// A person seen through thick coloured fog fills the screen; a white vial floats in front, leaning, with the
/// medicine's name printed in red down its side. Each medicine is one of Rūna's pillars: a glass pill along the top,
/// and at the foot its name and strength as the heavy two-line title, "01/06" and one sentence (the instructions, how
/// long, and the prescription it's from). Every 4 s the next medicine comes: the fog changes colour (orange, sage,
/// dusk blue, rose), the title scrambles, the barcode along the top fills as the clock, and the vial turns once
/// about its axis. Tap a pill or swipe across the vial to choose; the cycle waits 6 s after any touch.
/// Opened from the pills icon beside "Your Prescriptions". DESIGN.md › Documents › The medicine vial.
///
/// The fog and the vial are drawn, not the design's photographs (7 Dec, asked for: the colours are enough).
///
/// Kept from the design: the layers and what sits behind what, the fog's crossfade (1.5 s) and settle (5 s), the
/// colours following in 1.4 s, the scramble (42 ms glyphs, 560 ms), the vial's bob, lean, turn and full turn on
/// every change (1.25 s, ease-in-out cubic), the slow drift standing in for the pointer, the 4 s cycle and 6 s hold,
/// and the reduced-motion branch. Changed for the app: the type is the app's (`Typography`), the nav is the app's top
/// bar with the wordmark centred, the waitlist box and the edge links make way for the app's primary and secondary
/// buttons (Open prescription, Ask Care+), the floating notes are left out (as on the site's phone), and a haptic
/// tick stands in for the site's sound.
struct PrescriptionVialView: View {
    var onHome: () -> Void = {}
    var onUpload: () -> Void = {}
    var onOpen: (MedicalDocument) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openCare) private var openCare
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \MedicalDocument.createdAt, order: .reverse) private var allDocuments: [MedicalDocument]

    @State private var items: [RxVial.Item] = []
    @State private var prescriptions = 0
    @State private var loaded = false
    @State private var index = 0
    @State private var clock = RxClock()
    @State private var shown = false

    /// Seconds between changes, and how long the cycle waits after a touch.
    static let every: TimeInterval = 4
    static let hold: TimeInterval = 6

    /// The four moods, one per fog photograph: its tone and its deep colour.
    struct Mood { let tone: Color; let deep: Color }
    static let moods: [Mood] = [
        Mood(tone: Color(hex: 0xFF8A3D), deep: Color(hex: 0xB8270C)),
        Mood(tone: Color(hex: 0xA9C3A2), deep: Color(hex: 0x3F5446)),
        Mood(tone: Color(hex: 0x8FA6F0), deep: Color(hex: 0x1F2F72)),
        Mood(tone: Color(hex: 0xFF9AA8), deep: Color(hex: 0x9C1C3C)),
    ]
    /// The print on the vial.
    static let ink = Color(hex: 0xE1251B)
    /// For the top bar and the buttons: white words, the design's near-black for words on a white button.
    static let theme = PhotoTheme(image: "", deep: Color(hex: 0x111111), cream: .white, fallback: [Color(hex: 0x111111)])

    // No photographs (7 Dec, asked for): the fog is drawn in each mood's colours and the vial is drawn.
    @MainActor private static let grain: UIImage? = Bundle.main.url(forResource: "rx-grain", withExtension: "png")
        .flatMap { UIImage(contentsOfFile: $0.path(percentEncoded: false)) }

    private var mood: Mood { Self.moods[index % 4] }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion || !shown)) { timeline in
            let now = timeline.date
            let t = now.timeIntervalSinceReferenceDate
            // Nobody's pointer on a phone: the design's slow drift stands in for it.
            let sx = reduceMotion ? 0 : sin(t * 0.23) * 0.38
            let sy = reduceMotion ? 0 : cos(t * 0.17) * 0.26
            ZStack {
                GeometryReader { proxy in
                    scene(size: proxy.size, now: now, t: t, sx: sx, sy: sy)
                }
                .ignoresSafeArea()
                words(now: now)
            }
        }
        .background(Color(hex: 0x111111))
        .environment(\.photoTheme, Self.theme)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: signature, initial: true) { load() }
        .onAppear { shown = true }
        .onDisappear { shown = false }
        // The cycle: the next medicine every 4 s, waiting 6 s after a touch.
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard shown, !reduceMotion, items.count > 1 else { continue }
                if clock.due(at: .now, every: Self.every) { go(index + 1, byHand: false) }
            }
        }
        .sensoryFeedback(trigger: index) { _, _ in clock.byHandRecently ? SensoryFeedback.selection : nil }
    }

    /// What the medicines depend on, so they're worked out again only when a prescription changes.
    private var signature: [String] {
        allDocuments.filter { $0.kind == .prescription }.map {
            "\($0.syncID)|\($0.createdAt.timeIntervalSince1970)|\($0.isProcessing)|\($0.isSomeoneElse)|\($0.duplicateOf)|\($0.countsAnyway)|\($0.itemsJSON)|\($0.title)"
        }
    }

    private func load() {
        items = RxVial.items(in: allDocuments)
        prescriptions = RxVial.prescriptionCount(in: allDocuments)
        if index >= items.count { index = 0 }
        if !loaded {
            loaded = true
            clock.start()
        }
    }

    private func go(_ n: Int, byHand: Bool) {
        guard !items.isEmpty else { return }
        let next = ((n % items.count) + items.count) % items.count
        clock.changed(byHand: byHand, moved: next != index, hold: Self.hold)
        guard next != index else { return }
        if reduceMotion { index = next } else { withAnimation(nil) { index = next } }
    }

    // MARK: The scene (back to front)

    @ViewBuilder
    private func scene(size: CGSize, now: Date, t: Double, sx: Double, sy: Double) -> some View {
        ZStack(alignment: .topLeading) {
            // The ground: the mood's deep colour, behind everything while a picture loads.
            mood.deep
                .animation(reduceMotion ? nil : .easeInOut(duration: 1.4), value: index)
            fog(size: size, sx: sx, sy: sy)
            shade
            if let grain = Self.grain {
                Image(uiImage: grain)
                    .resizable(resizingMode: .tile)
                    .opacity(0.16)
                    .blendMode(.overlay)
                    .allowsHitTesting(false)
            }
            stage(size: size, now: now, t: t, sx: sx, sy: sy)
            swipeArea(size: size)
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
    }

    /// The fog: four photographs, one per mood, crossfading; 4% bigger than the screen on every side for the drift.
    private func fog(size: CGSize, sx: Double, sy: Double) -> some View {
        let w = size.width * 1.08, h = size.height * 1.08
        return ZStack {
            ForEach(0..<4, id: \.self) { n in
                let on = n == index % 4
                DrawnFog(mood: Self.moods[n])
                .frame(width: w, height: h)
                .clipped()
                .scaleEffect(on ? 1.03 : 1.1)
                .animation(reduceMotion ? nil : .timingCurve(0.2, 0.7, 0.2, 1, duration: 5), value: on)
                .opacity(on ? 1 : 0)
                .animation(reduceMotion ? nil : .timingCurve(0.4, 0, 0.2, 1, duration: 1.5), value: on)
            }
        }
        .frame(width: w, height: h)
        .offset(x: -size.width * 0.04 - CGFloat(sx) * w * 0.016, y: -size.height * 0.04 - CGFloat(sy) * h * 0.014)
        .allowsHitTesting(false)
    }

    /// The deep colour darkening behind the title (bottom left) and a faint top and bottom.
    private var shade: some View {
        ZStack {
            RadialGradient(colors: [mood.deep.opacity(0.34), .clear], center: UnitPoint(x: 0.18, y: 0.78), startRadius: 0, endRadius: 420)
            LinearGradient(stops: [.init(color: .black.opacity(0.08), location: 0), .init(color: .clear, location: 0.18),
                                   .init(color: .clear, location: 0.7), .init(color: .black.opacity(0.14), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 1.4), value: index)
        .allowsHitTesting(false)
    }

    /// The vial: top 21%, 46% of the height (the site's phone), with its glow behind; bob, lean and turn.
    private func stage(size: CGSize, now: Date, t: Double, sx: Double, sy: Double) -> some View {
        let h = size.height * 0.46
        let w = h * 205 / 1100
        let still = reduceMotion
        let bob = still ? 0 : sin(t * 0.9) * 1.6
        let lean = still ? 14 : 14 + sin(t * 0.5) * 3.2 + sx * 6
        let turn = still ? 0 : sin(t * 0.37) * 0.62 + sx * 0.35 + clock.spin(at: now)
        return ZStack {
            Ellipse()
                .fill(RadialGradient(stops: [.init(color: .white.opacity(0.34), location: 0),
                                             .init(color: mood.tone.opacity(0.3), location: 0.45 / 0.72),
                                             .init(color: .clear, location: 1)],
                                     center: .center, startRadius: 0, endRadius: w * 2.6))
                .frame(width: w * 5.2, height: h * 0.92)
                .blur(radius: 18)
                .offset(y: h * 0.02)
                .animation(still ? nil : .easeInOut(duration: 1.4), value: index)
            VialBody(width: w, height: h) {
                label(width: w, height: h, turn: turn)
            }
            .offset(x: CGFloat(sx * 26), y: CGFloat(bob * 6 + sy * 18))
            .rotationEffect(.degrees(lean))
        }
        .frame(width: w, height: h)
        .position(x: size.width / 2, y: size.height * 0.21 + h / 2)
        .opacity(loaded ? 1 : 0)
        .allowsHitTesting(false)
    }

    /// The print over the vial's body (6% in from the sides, 26% from the top, 5% from the bottom), its edges soft
    /// so it bends away: the name and strength in front, the strength, whether it's being taken and the date behind.
    private func label(width: CGFloat, height: CGFloat, turn: Double) -> some View {
        let lw = width * 0.88, lh = height * 0.69
        let item = items.isEmpty ? nil : items[index]
        return ZStack {
            printFace(lw: lw, lh: lh, angle: turn) {
                VStack(alignment: .leading, spacing: lw * 0.05) {
                    Text(item?.course.medicine.uppercased() ?? "NO MEDICINES")
                        .font(Typography.wordmark)
                        .lineLimit(1)
                        .minimumScaleFactor(0.2)
                        .frame(height: lw * 0.55, alignment: .leading)
                    Text(item.map { $0.course.strength.isEmpty ? "From your prescription" : $0.course.strength } ?? "Yet")
                        .font(Typography.eyebrow)
                        .eyebrowStyle()
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                }
            }
            printFace(lw: lw, lh: lh, angle: turn + .pi) {
                VStack(alignment: .center, spacing: lw * 0.03) {
                    ForEach(item?.back ?? [], id: \.self) { line in
                        Text(line)
                            .font(Typography.eyebrow)
                            .eyebrowStyle()
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                    }
                }
            }
        }
        .foregroundStyle(Self.ink)
        .frame(width: lw, height: lh)
        .clipped()
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.22),
                                   .init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .offset(y: height * (0.26 - 0.05) / 2)
    }

    /// One side of the print, reading bottom to top, moved round the cylinder: across by sin, narrowed by cos.
    private func printFace<Content: View>(lw: CGFloat, lh: CGFloat, angle: Double, @ViewBuilder _ content: () -> Content) -> some View {
        let c = cos(angle)
        return content()
            .frame(width: lh * 0.92, height: lw * 0.9, alignment: .center)
            .rotationEffect(.degrees(-90))
            .frame(width: lw, height: lh)
            .scaleEffect(x: max(0.02, c), y: 1)
            .offset(x: CGFloat(sin(angle)) * lw * 0.44)
            .opacity(min(1, max(0, c * 2.4 - 0.15)))
    }

    /// Swipe across the vial for the next or the last medicine.
    private func swipeArea(size: CGSize) -> some View {
        Color.clear
            .frame(width: size.width, height: size.height * 0.46)
            .contentShape(Rectangle())
            .offset(y: size.height * 0.21)
            .gesture(
                DragGesture(minimumDistance: 24)
                    .onEnded { drag in
                        if drag.translation.width < -40 { go(index + 1, byHand: true) }
                        else if drag.translation.width > 40 { go(index - 1, byHand: true) }
                    }
            )
    }

    // MARK: The words

    private func words(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ticks(fill: reduceMotion ? 0 : clock.fill(at: now, every: Self.every))
            TopBar(onBack: { dismiss() }, onHome: onHome)
                .overlay { mark }
                .padding(.top, 4)
            if items.count > 1 { pills.padding(.top, 30) }
            Spacer(minLength: 0)
            title(now: now)
                .padding(.horizontal, ScreenLayout.margin)
            side
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.top, 14)
            buttons
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.top, 22)
                .padding(.bottom, 12)
        }
        .foregroundStyle(.white)
        .opacity(loaded ? 1 : 0)
    }

    /// The barcode along the top: ticks of the light at 42%, and over them the same at full, filling from the left
    /// as the clock to the next medicine.
    private func ticks(fill: Double) -> some View {
        Canvas { context, size in
            var x: CGFloat = 0
            while x < size.width {
                for (dx, w) in [(0.0, 1.0), (4.0, 1.0), (7.0, 2.0), (12.0, 1.0)] {
                    context.fill(Path(CGRect(x: x + dx, y: 0, width: w, height: size.height)), with: .color(.white))
                }
                x += 15
            }
        }
        .frame(height: 13)
        .opacity(0.42)
        .overlay(alignment: .leading) {
            GeometryReader { proxy in
                Canvas { context, size in
                    var x: CGFloat = 0
                    while x < size.width {
                        for (dx, w) in [(0.0, 1.0), (4.0, 1.0), (7.0, 2.0), (12.0, 1.0)] {
                            context.fill(Path(CGRect(x: x + dx, y: 0, width: w, height: size.height)), with: .color(.white))
                        }
                        x += 15
                    }
                }
                .mask(alignment: .leading) { Rectangle().frame(width: proxy.size.width * CGFloat(fill)) }
            }
        }
        .accessibilityHidden(true)
    }

    /// The wordmark centred in the top bar, the arrow and the caption under it.
    private var mark: some View {
        VStack(spacing: 2) {
            Text("MEDICINES").font(Typography.button)
            Text("↓").font(Typography.caption).opacity(0.9)
            Text(caption).font(Typography.eyebrow).eyebrowStyle()
        }
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var caption: String {
        guard !items.isEmpty else { return "From your prescriptions" }
        let from = prescriptions == 1 ? "1 prescription" : "\(prescriptions) prescriptions"
        return "From \(from)"
    }

    /// The medicines as glass pills, centred when they fit, else scrolling (the chosen one kept in view).
    private var pills: some View {
        ScrollViewReader { reader in
            ViewThatFits(in: .horizontal) {
                pillRow.frame(maxWidth: .infinity)
                ScrollView(.horizontal) {
                    pillRow.padding(.horizontal, ScreenLayout.margin)
                }
                .scrollIndicators(.hidden)
            }
            .onChange(of: index) { _, now in
                guard items.indices.contains(now) else { return }
                withAnimation(.easeOut(duration: 0.45)) { reader.scrollTo(items[now].id, anchor: .center) }
            }
        }
    }

    private var pillRow: some View {
        HStack(spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.element.id) { n, item in
                let on = n == index
                Button { go(n, byHand: true) } label: {
                    Text(item.tab)
                        .font(Typography.eyebrow)
                        .eyebrowStyle()
                        .lineLimit(1)
                        .foregroundStyle(.white.opacity(on ? 1 : 0.72))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(.ultraThinMaterial.opacity(0.5), in: Capsule())
                        .background(Capsule().fill(.white.opacity(on ? 0.24 : 0.07)))
                        .overlay(Capsule().strokeBorder(.white.opacity(on ? 0.5 : 0.2), lineWidth: 1))
                        .overlay(alignment: .top) {
                            Capsule().fill(.white.opacity(on ? 0.45 : 0.16)).frame(height: 1).padding(.horizontal, 10).padding(.top, 1)
                        }
                        .animation(.easeOut(duration: 0.45), value: on)
                }
                .buttonStyle(RxPress())
                .id(item.id)
                .accessibilityLabel(item.course.name)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
    }

    /// The heavy two-line title: the medicine, then its strength; scrambling in on every change.
    private func title(now: Date) -> some View {
        let item = items.isEmpty ? nil : items[index]
        let since = reduceMotion ? 1 : now.timeIntervalSince(clock.changeAt)
        let a = item?.lineA ?? "NO MEDICINES"
        let b = item?.lineB ?? "YET"
        return VStack(alignment: .leading, spacing: -6) {
            Text(RxVial.scramble(a, since: since))
            if !b.isEmpty { Text(RxVial.scramble(b, since: since)) }
        }
        .font(Typography.wordmark)
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .shadow(color: mood.deep.opacity(0.35), radius: 15, y: 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item?.course.name ?? "No medicines yet")
        .accessibilityAddTraits(.isHeader)
    }

    /// "01/06" and the sentence beside it, the sentence fading up out of a blur on every change.
    private var side: some View {
        HStack(alignment: .top, spacing: 14) {
            if !items.isEmpty {
                Text(String(format: "%02d/%02d", index + 1, items.count))
                    .font(Typography.caption)
                    .padding(.top, 2)
            }
            ZStack(alignment: .topLeading) {
                Text(items.isEmpty ? "Medicines from your prescriptions show here once one has been read." : items[index].line)
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                    .id(index)
                    .transition(AsymmetricTransition(insertion: RxLineIn(), removal: IdentityTransition()))
            }
            .animation(reduceMotion ? nil : .timingCurve(0.2, 0.7, 0.2, 1, duration: 0.7), value: index)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The app's buttons: Open prescription the primary, Ask Care+ the secondary under it.
    @ViewBuilder
    private var buttons: some View {
        if loaded && items.isEmpty {
            AsyncButton(label: "Add a prescription", symbol: "arrow.right", tone: .white, stretches: true, instant: true, showsLine: false) {
                onUpload()
            }
        } else if loaded {
            VStack(spacing: 10) {
                AsyncButton(label: "Open prescription", symbol: "arrow.right", tone: .white, stretches: true, instant: true, showsLine: false) {
                    if let id = items[index].documentID, let document = allDocuments.first(where: { $0.syncID == id }) { onOpen(document) }
                }
                AsyncButton(label: "Ask Care+", leadingSymbol: "sparkles", tone: .white.opacity(0.12), ink: .white,
                            stretches: true, instant: true, showsLine: false, compact: true) {
                    openCare(RxVial.topic(items[index]))
                }
            }
        }
    }
}

/// The cycle's clock, read every frame (not observed): when the last change was, whether a touch is holding the
/// cycle, and the vial's full turn.
@MainActor
final class RxClock {
    private(set) var changeAt: Date = .distantPast
    private var cycleStart: Date = .now
    private var holdUntil: Date = .distantPast
    private var spinAt: Date = .distantPast
    private var touchedAt: Date = .distantPast

    func start() { cycleStart = .now }

    /// A new medicine (or the same one chosen again): the clock starts over; a touch holds the cycle.
    func changed(byHand: Bool, moved: Bool, hold: TimeInterval) {
        let now = Date.now
        if byHand {
            holdUntil = now.addingTimeInterval(hold)
            touchedAt = now
        }
        cycleStart = now
        if moved {
            changeAt = now
            spinAt = now
        }
    }

    var byHandRecently: Bool { Date.now.timeIntervalSince(touchedAt) < 0.3 }

    /// The clock only runs once a hold is over.
    private func elapsed(at now: Date) -> TimeInterval {
        guard now >= holdUntil else { return 0 }
        return now.timeIntervalSince(max(cycleStart, holdUntil))
    }

    func due(at now: Date, every: TimeInterval) -> Bool { elapsed(at: now) >= max(1.5, every) }

    func fill(at now: Date, every: TimeInterval) -> Double { min(1, elapsed(at: now) / max(1.5, every)) }

    /// One full turn in 1.25 s on every change, ease-in-out cubic.
    func spin(at now: Date) -> Double {
        let p = min(1, max(0, now.timeIntervalSince(spinAt) / 1.25))
        guard p < 1 else { return 0 }
        let eased = p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2
        return eased * .pi * 2
    }
}

/// The vial, drawn: a white satin body under a ribbed cap, with its print on top and its drop shadow.
private struct VialBody<Label: View>: View {
    let width: CGFloat
    let height: CGFloat
    @ViewBuilder let label: () -> Label

    var body: some View {
        ZStack {
            drawn
            label()
        }
        .frame(width: width, height: height)
        .compositingGroup()
        .shadow(color: .black.opacity(0.28), radius: 17, y: 26)
    }

    private var satin: LinearGradient {
        LinearGradient(stops: [.init(color: Color(white: 0.8), location: 0), .init(color: .white, location: 0.36),
                               .init(color: Color(white: 0.96), location: 0.62), .init(color: Color(white: 0.74), location: 1)],
                       startPoint: .leading, endPoint: .trailing)
    }

    private var drawn: some View {
        VStack(spacing: height * 0.006) {
            RoundedRectangle(cornerRadius: width * 0.1, style: .continuous)
                .fill(satin)
                .overlay {
                    HStack(spacing: 0) {
                        ForEach(0..<9, id: \.self) { _ in
                            Spacer(minLength: 0)
                            Rectangle().fill(.black.opacity(0.07)).frame(width: 1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, height * 0.012)
                }
                .frame(width: width, height: height * 0.2)
            UnevenRoundedRectangle(topLeadingRadius: width * 0.08, bottomLeadingRadius: width * 0.46,
                                   bottomTrailingRadius: width * 0.46, topTrailingRadius: width * 0.08, style: .continuous)
                .fill(satin)
                .frame(width: width * 0.94)
        }
    }
}

/// The fog, drawn: the mood's glow around a soft dark silhouette, out of focus.
private struct DrawnFog: View {
    let mood: PrescriptionVialView.Mood

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width, h = proxy.size.height
            ZStack {
                RadialGradient(colors: [mood.tone.mix(with: .white, by: 0.35), mood.tone, mood.deep],
                               center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: max(w, h) * 0.75)
                ZStack {
                    Ellipse().frame(width: w * 0.3, height: h * 0.17).position(x: w * 0.5, y: h * 0.47)
                    Capsule().frame(width: w * 0.86, height: h * 0.32).position(x: w * 0.5, y: h * 0.76)
                }
                .foregroundStyle(.black.opacity(0.3))
                .blur(radius: 40)
            }
        }
    }
}

/// The sentence comes in 6 pt below out of a 4 pt blur.
private struct RxLineIn: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .offset(y: phase.isIdentity ? 0 : 6)
            .blur(radius: phase.isIdentity ? 0 : 4)
    }
}

/// A pill pressed: a little smaller.
private struct RxPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.18), value: configuration.isPressed)
    }
}
