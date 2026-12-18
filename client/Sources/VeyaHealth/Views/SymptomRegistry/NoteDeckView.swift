import SwiftUI

// Construct Design · torus (the aura deck), ported from Finance's AuraDeck and fitted to Veya Health: the
// cards are your symptom notes on their own paper, right on the registry. Its motion is tuned by hand:
// leave the springs and the poses.

/// Your notes as a deck, filling the Symptom Registry under its chips (no scrolling): a loose pile you flick through (up and down), a
/// hand you fan out (then flick sideways), and the front note lifting up large when you tap it, with its
/// category, date and full text under it. Under the deck: fan / gather on the left, "Open note" in the
/// front note's paper colour, and + to add a note. When the notes change (search, a category) it deals
/// again from the newest. The deck itself is `CardDeck`, shared with Choose Your Challenge.
struct NoteDeck: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let notes: [SymptomNote]
    let onOpen: (SymptomNote) -> Void
    let onAdd: () -> Void

    init(notes: [SymptomNote], onOpen: @escaping (SymptomNote) -> Void, onAdd: @escaping () -> Void) {
        self.notes = notes
        self.onOpen = onOpen
        self.onAdd = onAdd
    }

    var body: some View {
        CardDeck(
            items: notes,
            key: { $0.syncID },
            cardHeight: { note in
                let box = note.style.viewBox
                return 300 * Double(box.height / max(1, box.width))
            },
            glow: { $0.style.paperColor },
            words: CardDeckWords(title: "Your notes", one: "note", many: "notes"),
            action: CardDeckAction(title: { _ in "Open note" }, short: "Open note", ink: Theme.noteInk, label: "Open this note", perform: onOpen),
            add: CardDeckAdd(label: "Add symptom", perform: onAdd),
            describe: { note in "\(note.category.title), \(NoteDates.short(note.createdAt)). \(note.text)" },
            card: { note, _ in
                NoteCanvas(style: note.style, font: note.font, text: note.text)
            },
            info: { note in
                HStack(spacing: 10) {
                    SymptomTag(category: note.category)
                    Text(CycleCache.dated(NoteDates.short(note.createdAt), note.createdAt))
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
            },
            panel: { note in
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        SymptomTag(category: note.category)
                        Spacer(minLength: 4)
                        Text(CycleCache.dated(NoteDates.short(note.createdAt), note.createdAt))
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(note.text)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .adaptiveGlass(radius: 22)
            }
        )
    }
}

/// What the deck calls its cards, for its buttons and VoiceOver.
struct CardDeckWords {
    var title: String
    var one: String
    var many: String
}

/// The pill under the deck, in the front card's colour.
struct CardDeckAction<Item> {
    /// The label for the front card ("Set up Quit Alcohol").
    var title: (Item) -> String
    /// A shorter label for when the long one doesn't fit on one line.
    var short: String
    /// The label's and the pulse strip's colour.
    var ink: Color
    var label: String
    var perform: (Item) -> Void
}

/// The + on the right of the bar.
struct CardDeckAdd {
    var label: String
    var perform: () -> Void
}

/// Construct Design · torus (the aura deck): a loose pile you flick through (up and down), a hand you fan
/// out (then flick sideways), and the front card lifting up large when you tap it, with a panel under it.
/// Under the deck: the cards' ticks, a line about the front card, then fan / gather on the left, a pill in
/// the front card's colour, and an optional +. When the cards change it deals again from the first.
/// Its motion is tuned by hand: leave the springs and the poses.
struct CardDeck<Item, Card: View, Info: View, Panel: View>: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let items: [Item]
    let key: (Item) -> String
    /// A card's height when it's 300 wide.
    let cardHeight: (Item) -> Double
    let glow: (Item) -> Color
    let words: CardDeckWords
    let action: CardDeckAction<Item>
    let add: CardDeckAdd?
    let describe: (Item) -> String
    let card: (Item, Bool) -> Card
    let info: (Item) -> Info
    let panel: (Item) -> Panel

    init(
        items: [Item],
        key: @escaping (Item) -> String,
        cardHeight: @escaping (Item) -> Double,
        glow: @escaping (Item) -> Color,
        words: CardDeckWords,
        action: CardDeckAction<Item>,
        add: CardDeckAdd? = nil,
        describe: @escaping (Item) -> String,
        @ViewBuilder card: @escaping (Item, Bool) -> Card,
        @ViewBuilder info: @escaping (Item) -> Info,
        @ViewBuilder panel: @escaping (Item) -> Panel
    ) {
        self.items = items
        self.key = key
        self.cardHeight = cardHeight
        self.glow = glow
        self.words = words
        self.action = action
        self.add = add
        self.describe = describe
        self.card = card
        self.info = info
        self.panel = panel
    }

    @Environment(\.accessibilityReduceMotion) private var reduced

    @State private var pos = NoteSpring(k: 150, c: 19)
    @State private var spread = NoteSpring(k: 170, c: 19)
    @State private var opening = NoteSpring(k: 120, c: 22) // critically damped: no overshoot when it lifts
    @State private var fanned = false
    @State private var openIndex = 0
    @State private var focus = 0
    @State private var dragging = false
    @State private var dragFrom = 0.0
    @State private var openCount = 0
    @State private var pickCount = 0
    @State private var started = false
    /// The clock runs only while something is moving, so a resting deck costs nothing.
    @State private var animating = false
    @State private var rest: Task<Void, Never>?

    // The design's numbers.
    private static var cardW: Double { 300 }
    private static var tilt: [Double] { [-3.2, 2.6, -2.2, 3.4, -2.8, 2.1] }
    private static var shift: [Double] { [-9, 8, -6, 10, -8, 6] }

    private var isOpen: Bool { opening.target > 0.5 }
    private var front: Item { items[min(focus, items.count - 1)] }
    private var dealKey: [String] { items.map(key) }

    private func cardH(_ i: Int) -> Double { cardHeight(items[i]) }

    /// The tallest card, which the deck makes room for (300 for notes).
    private var room: Double { max(300, items.map(cardHeight).max() ?? 300) }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(paused: !animating)) { timeline in
                if items.isEmpty {
                    Color.clear
                } else {
                    stage(size: geo.size, t: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        // It takes all the room it's given, so the bar sits at the bottom of the screen.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sensoryFeedback(.selection, trigger: focus)
        .sensoryFeedback(.impact(weight: .light), trigger: openCount)
        .sensoryFeedback(.success, trigger: pickCount)
        .onAppear(perform: start)
        .onChange(of: dealKey) { deal() }
        .onDisappear { rest?.cancel() }
        .accessibilityElement(children: .contain)
    }

    // MARK: Stage

    private func stage(size: CGSize, t: Double) -> some View {
        let p = pos.value(t), s = spread.value(t), o = clamp(opening.value(t), 0, 1)
        let cy = pileY(size)
        let fade = max(0, 1 - o * 2.5)
        let pill = glow(front)
        let low = p - lerp(1.8, 4.8, s), high = p + lerp(3.4, 4.8, s)
        let window = items.indices.filter { (Double($0) >= low && Double($0) <= high) || ($0 == openIndex && o > 0.001) }
        let lifted = openPose(openIndex, size: size)
        return ZStack(alignment: .topLeading) {
            ambient(pill: pill, cy: cy, size: size, fade: 1 - o)

            ZStack(alignment: .topLeading) {
                ForEach(window, id: \.self) { i in
                    place(i, pose: pose(i, p: p, s: s, o: o, size: size), lift: i == openIndex ? o : 0)
                }
            }
            .frame(width: size.width, height: max(0, size.height - 70))
            .clipped()
            .contentShape(Rectangle())
            .gesture(stageGesture(size: size))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(deckLabel)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: move(to: focus + 1)
                case .decrement: move(to: focus - 1)
                @unknown default: break
                }
            }
            .accessibilityAction(named: isOpen ? "Put it back" : "Lift it up") {
                if isOpen { close() } else { open(focus) }
            }

            read
                .frame(width: size.width - 2 * ScreenLayout.margin, alignment: .leading)
                .position(x: size.width / 2, y: size.height - 104)
                .opacity(fade)
                .allowsHitTesting(false)

            // Under the lifted card: its panel.
            panel(items[min(openIndex, items.count - 1)])
                .frame(width: size.width - 48, alignment: .leading)
                .padding(.top, lifted.y + lifted.h * lifted.scale / 2 + 14)
                .padding(.leading, 24)
                .opacity(clamp(o * 2.5 - 1.5, 0, 1))
                .offset(y: 16 * (1 - o))
                .allowsHitTesting(false)

            bar(pill: pill)
                .frame(width: size.width - 2 * ScreenLayout.margin + 16)
                .position(x: size.width / 2, y: size.height - 30)
        }
        .frame(width: size.width, height: size.height)
    }

    /// The light the front card throws on the sky behind it.
    private func ambient(pill: Color, cy: Double, size: CGSize, fade: Double) -> some View {
        SoftGlow(color: pill, rect: CGRect(x: 80, y: 80, width: 380, height: 460), blur: 80)
            .frame(width: 540, height: 620)
            // Kept faint: a hint of the card's colour on the sky, not a halo.
            .opacity(0.2 * fade)
            .position(x: size.width / 2, y: cy + 12)
            .animation(.easeInOut(duration: 0.8), value: pill)
            .allowsHitTesting(false)
    }

    // MARK: A card

    private func place(_ i: Int, pose: CardPose, lift: Double) -> some View {
        card(items[i], i == focus)
            .frame(width: Self.cardW, height: pose.h)
            // Further back is a little darker, as if in the pile's shade.
            .brightness(-pose.dim * 0.35)
            .saturation(1 - pose.dim * 0.4)
            .background {
                // The card's shadow, as a soft gradient rather than a live shadow.
                SoftGlow(color: (photoTheme?.deep ?? Theme.ink), rect: CGRect(x: 20, y: 20, width: Self.cardW * 0.8, height: pose.h * 0.18), blur: 22)
                    .frame(width: Self.cardW * 0.8 + 40, height: pose.h * 0.18 + 40)
                    .offset(y: pose.h * 0.42)
                    .opacity(0.24 * (1 - lift))
            }
            .scaleEffect(pose.scale)
            .rotationEffect(.degrees(pose.rotation))
            .position(x: pose.x, y: pose.y)
            .opacity(pose.opacity)
            .zIndex(pose.z)
    }

    // MARK: Reading line, bar

    /// A tick per card (the front one tall), the count, and the line about the front card.
    private var read: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 5) {
                if items.count <= 30 {
                    ForEach(items.indices, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 1)
                            .fill(i == focus ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.cream ?? Theme.ink).opacity(0.25))
                            .frame(width: 1.5, height: i == focus ? 14 : 7)
                    }
                }
                Text(String(format: "%02d / %02d", focus + 1, items.count))
                    .font(Typography.caption)
                    .monospacedDigit()
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .padding(.leading, 6)
            }
            .frame(height: 14, alignment: .bottom)
            .animation(.spring(response: 0.38, dampingFraction: 0.8), value: focus)

            info(front)
                .id(key(front))
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
                .animation(.spring(response: 0.38, dampingFraction: 0.8), value: focus)
        }
    }

    private func bar(pill: Color) -> some View {
        let icon: DeckIcon.Kind = isOpen ? .close : fanned ? .stack : .fan
        let title = action.title(isOpen ? items[min(openIndex, items.count - 1)] : front)
        return HStack {
            Button { isOpen ? close() : toggleFan() } label: {
                DeckIcon(kind: icon)
                    .frame(width: 52, height: 52)
                    .adaptiveGlass(radius: 26)
            }
            .buttonStyle(DeckPress())
            .accessibilityLabel(isOpen ? "Put the \(words.one) back" : fanned ? "Gather the \(words.many)" : "Fan the \(words.many) out")

            Spacer(minLength: 8)

            Button(action: pickFront) {
                HStack(spacing: 12) {
                    // One line, never cut: the short label when the long one doesn't fit.
                    ViewThatFits(in: .horizontal) {
                        Text(title).fixedSize()
                        Text(action.short).fixedSize()
                    }
                    .font(Typography.subtext)
                    .contentTransition(.opacity)
                    PulseStrip(fast: isOpen, ink: action.ink)
                        .frame(width: 60, height: 25)
                }
                .foregroundStyle(action.ink)
                .padding(.leading, 22)
                .padding(.trailing, 20)
                .frame(minWidth: 150, maxWidth: add == nil ? .infinity : nil, minHeight: 52)
                .background(Capsule().fill(pill))
                .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .clear], startPoint: .top, endPoint: .center), lineWidth: 1.5))
                .background {
                    SoftGlow(color: pill, rect: CGRect(x: 24, y: 24, width: 150, height: 52), blur: 24)
                        .frame(width: 198, height: 100)
                        // No glow on a photograph.
                        .opacity(photoTheme == nil ? 0.3 : 0)
                        .allowsHitTesting(false)
                }
                .shadow(color: (photoTheme?.deep ?? Theme.ink).opacity(0.12), radius: 8, y: 5)
                .animation(.easeInOut(duration: 0.8), value: pill)
                .animation(.easeInOut(duration: 0.25), value: title)
            }
            .buttonStyle(DeckPress())
            .accessibilityLabel(action.label)

            if let add {
                Spacer(minLength: 8)
                CircleIconButton(systemName: "plus", label: add.label, action: add.perform)
            }
        }
    }

    // MARK: Poses

    struct CardPose {
        var x, y, scale, rotation, w, h, dim, opacity, z: Double
    }

    /// How much the cards shrink so the whole deck fits the room it has (1 on a tall phone).
    private func fit(_ size: CGSize) -> Double {
        clamp((size.height - 190) / (room + 60), 0.55, 1)
    }

    /// The front card's centre: high enough that it, the line under it and the bar all show.
    private func pileY(_ size: CGSize) -> Double {
        size.height - 135 - fit(size) * room / 2
    }

    /// Where the lifted card sits: at the top of the deck, upright, as big as fits.
    private func openPose(_ i: Int, size: CGSize) -> (y: Double, h: Double, scale: Double) {
        let h = cardH(min(i, items.count - 1))
        let scale = min((size.width - 40) / Self.cardW, (size.height * 0.48) / h)
        let y = 16 + h * scale / 2
        return (y, h, scale)
    }

    /// Where card i sits for a deck position p, a spread s (0 pile, 1 fan) and an open amount o.
    private func pose(_ i: Int, p: Double, s: Double, o: Double, size: CGSize) -> CardPose {
        let rel = Double(i) - p
        let back = max(0, rel), gone = max(0, -rel), near = min(1, abs(rel))
        // The design's numbers, scaled by k so the deck fits the room it has.
        let k = fit(size)
        let cx = size.width / 2, cy = pileY(size), pivot = cy + 310 * k
        let tilt = Self.tilt[i % 6], shift = Self.shift[i % 6]
        let h = cardH(i)

        // The pile.
        let sx = cx + shift * near * k
        let sy = cy + (-66 * back + 5 * back * back) * k + gone * 620
        let ss = (1 - 0.075 * back) * k
        let sr = tilt * near + gone * 9
        let sdim = min(0.17 * back, 0.6)
        let sop = clamp(3 - back, 0, 1) * clamp(1.6 - gone, 0, 1)

        // The hand.
        let ang = rel * 14 * .pi / 180
        let lift = max(0, 1 - abs(rel))
        let rc = (330 + 34 * lift) * k
        let fx = cx + rc * sin(ang), fy = pivot - rc * cos(ang)
        let fs = (0.68 + 0.12 * lift) * k
        let fdim = min(0.12 * abs(rel), 0.5)
        let fop = clamp(4.5 - abs(rel), 0, 1)

        var pose = CardPose(x: lerp(sx, fx, s), y: lerp(sy, fy, s), scale: lerp(ss, fs, s),
                            rotation: lerp(sr, rel * 14, s), w: Self.cardW, h: h,
                            dim: lerp(sdim, fdim, s), opacity: lerp(sop, fop, s),
                            z: lerp(-rel, -abs(rel), s))
        if i == openIndex && o > 0.001 {
            let lifted = openPose(i, size: size)
            pose.x = lerp(pose.x, cx, o)
            pose.y = lerp(pose.y, lifted.y, o)
            pose.scale = lerp(pose.scale, lifted.scale, o)
            pose.rotation = lerp(pose.rotation, 0, o)
            pose.dim = lerp(pose.dim, 0, o)
            pose.opacity = max(pose.opacity, min(1, o * 3))
            pose.z = 1000
        } else if o > 0.001 {
            pose.opacity *= max(0, 1 - o)
        }
        return pose
    }

    // MARK: Gestures

    private func stageGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard !isOpen else { return }
                let t = NoteDeckClock.now()
                if !dragging {
                    dragging = true
                    kick()
                    let here = pos.value(t)
                    pos.hold(here, at: t)
                    dragFrom = here
                }
                guard hypot(value.translation.width, value.translation.height) > 6 else { return }
                let last = Double(items.count - 1)
                var raw = dragFrom + (fanned ? -value.translation.width / 104 : value.translation.height / 250)
                if raw < 0 { raw *= 0.35 } else if raw > last { raw = last + (raw - last) * 0.35 }
                pos.hold(raw, at: t)
                let r = Int(clamp(raw.rounded(), 0, last))
                if r != focus {
                    focus = r
                    BoardSound.deckCard(r)
                }
            }
            .onEnded { value in
                defer {
                    dragging = false
                    kick()
                }
                let still = hypot(value.translation.width, value.translation.height) <= 6
                if isOpen {
                    if still {
                        // On the lifted card: what its pill does (on a phone the pill is below the fold, and a second
                        // tap on the card used to put it back, 18 Dec). Anywhere else puts it back, as before.
                        let lifted = openPose(openIndex, size: size)
                        let onCard = abs(Double(value.location.x) - Double(size.width) / 2) <= Self.cardW * lifted.scale / 2
                            && abs(Double(value.location.y) - lifted.y) <= lifted.h * lifted.scale / 2
                        if onCard { pickFront() } else { close() }
                    }
                    return
                }
                if still {
                    tap(at: value.location, size: size)
                    return
                }
                let v = clamp(fanned ? -value.velocity.width / 104 : value.velocity.height / 250, -14, 14)
                let current = pos.value(NoteDeckClock.now())
                move(to: Int((current + clamp(v * 0.2, -2.6, 2.6)).rounded()), velocity: v)
            }
    }

    /// A tap on the front card lifts it; a tap on any other brings it forward.
    private func tap(at point: CGPoint, size: CGSize) {
        let t = NoteDeckClock.now()
        let p = pos.value(t), s = spread.value(t), o = clamp(opening.value(t), 0, 1)
        let hits = items.indices
            .map { ($0, pose($0, p: p, s: s, o: o, size: size)) }
            .filter { $0.1.opacity > 0.3 }
            .sorted { $0.1.z > $1.1.z }
        for (i, hit) in hits {
            let a = -hit.rotation * .pi / 180
            let dx = Double(point.x) - hit.x, dy = Double(point.y) - hit.y
            let lx = dx * cos(a) - dy * sin(a), ly = dx * sin(a) + dy * cos(a)
            if abs(lx) <= hit.w * hit.scale / 2 && abs(ly) <= hit.h * hit.scale / 2 {
                if i != focus { move(to: i) } else { open(i) }
                return
            }
        }
    }

    // MARK: Actions

    /// Runs the clock for as long as the springs need to settle.
    private func kick() {
        animating = true
        rest?.cancel()
        rest = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled, !dragging else { return }
            animating = false
        }
    }

    private func start() {
        guard !started, !items.isEmpty else { return }
        started = true
        deal()
    }

    /// The cards rise into the pile, the first in front.
    private func deal() {
        guard !items.isEmpty else { return }
        let t = NoteDeckClock.now()
        focus = 0
        opening.hold(0, at: t)
        if reduced {
            pos.hold(0, at: t)
        } else {
            pos.hold(-1.4, at: t)
            pos.go(0, at: t)
        }
        kick()
    }

    private func move(to index: Int, velocity: Double? = nil) {
        let target = Int(clamp(Double(index), 0, Double(items.count - 1)))
        let t = NoteDeckClock.now()
        if reduced { pos.hold(Double(target), at: t) } else { pos.go(Double(target), at: t, velocity: velocity) }
        if target != focus {
            focus = target
            BoardSound.deckCard(target)
        }
        kick()
    }

    private func toggleFan() {
        fanned.toggle()
        let t = NoteDeckClock.now()
        if reduced { spread.hold(fanned ? 1 : 0, at: t) } else { spread.go(fanned ? 1 : 0, at: t) }
        BoardSound.play(fanned ? .deckFan : .deckGather)
        kick()
    }

    private func open(_ i: Int) {
        openIndex = i
        let t = NoteDeckClock.now()
        if reduced { opening.hold(1, at: t) } else { opening.go(1, at: t) }
        openCount += 1
        BoardSound.play(.deckOpen)
        kick()
    }

    private func close() {
        let t = NoteDeckClock.now()
        if reduced { opening.hold(0, at: t) } else { opening.go(0, at: t) }
        BoardSound.play(.deckClose)
        kick()
    }

    private func pickFront() {
        pickCount += 1
        BoardSound.play(.deckPick)
        action.perform(isOpen ? items[min(openIndex, items.count - 1)] : front)
    }

    private var deckLabel: String {
        "\(words.title). \(words.one.capitalized) \(focus + 1) of \(items.count): \(describe(front))"
    }
}

enum NoteDeckClock {
    static func now() -> Double { Date().timeIntervalSinceReferenceDate }
}

// MARK: - Springs

/// A damped spring solved in closed form, so a value can be read at any moment without stepping.
struct NoteSpring {
    let k: Double
    let c: Double
    var x0 = 0.0, v0 = 0.0, target = 0.0, t0 = 0.0

    init(k: Double, c: Double) {
        self.k = k
        self.c = c
    }

    func state(_ t: Double) -> (x: Double, v: Double) {
        let tau = max(0, t - t0)
        let w = sqrt(k), z = min(0.999, c / (2 * w)), wd = w * sqrt(1 - z * z)
        let a = x0 - target, b = (v0 + z * w * a) / wd
        let e = exp(-z * w * tau), cs = cos(wd * tau), sn = sin(wd * tau)
        let x = target + e * (a * cs + b * sn)
        let v = e * (-z * w * (a * cs + b * sn) + wd * (b * cs - a * sn))
        return (x, v)
    }

    func value(_ t: Double) -> Double { state(t).x }

    /// Springs towards a new target from wherever it is now, keeping its speed (or the one given).
    mutating func go(_ to: Double, at t: Double, velocity: Double? = nil) {
        let now = state(t)
        x0 = now.x
        v0 = velocity ?? now.v
        target = to
        t0 = t
    }

    /// Stands still at a value (while a finger holds it).
    mutating func hold(_ x: Double, at t: Double) {
        x0 = x
        v0 = 0
        target = x
        t0 = t
    }
}

private func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
private func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(hi, max(lo, x)) }

// MARK: - Bits

/// A blurred ellipse without a blur: an elliptical gradient that follows a real blur's fall-off (an
/// error function, sampled finely), so there are no rings at its edges.
private struct SoftGlow: View {
    let color: Color
    let rect: CGRect
    let blur: Double

    var body: some View {
        let sigma = max(1, blur / 2)
        let r = max(1, Double(rect.width + rect.height) / 4)
        let reach = r + 2.8 * sigma
        let count = 24
        let stops = (0...count).map { k -> Gradient.Stop in
            let at = Double(k) / Double(count)
            let v = k == count ? 0 : 0.5 * erfc((at * reach - r) / (sigma * 2.0.squareRoot()))
            return .init(color: color.opacity(max(0, min(1, v))), location: at)
        }
        Ellipse()
            .fill(EllipticalGradient(stops: stops))
            .frame(width: rect.width * reach / r, height: rect.height * reach / r)
            .position(x: rect.midX, y: rect.midY)
            .allowsHitTesting(false)
    }
}

/// The pill's strip: 12 × 5 dots with a pulse scrolling through, 7 columns a second (12 when lifted).
/// It keeps its own clock, so the deck can rest while the strip still pulses.
private struct PulseStrip: View {
    let fast: Bool
    var ink: Color = Theme.noteInk
    @Environment(\.accessibilityReduceMotion) private var reduced

    nonisolated private static let beat = [2, 2, 2, 2, 2, 1, 0, 4, 3, 2, 2, 2]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduced)) { timeline in
            strip(t: reduced ? 0 : timeline.date.timeIntervalSinceReferenceDate)
        }
        .accessibilityHidden(true)
    }

    private func strip(t: Double) -> some View {
        Canvas { context, size in
            let cols = 12, rows = 5
            let px = size.width / Double(cols), py = size.height / Double(rows)
            let d = min(px, py) * 0.68
            let step = Int(t * (fast ? 12 : 7))
            for c in 0..<cols {
                let row = Self.beat[(c + step) % Self.beat.count]
                for r in 0..<rows {
                    let rect = CGRect(x: Double(c) * px + (px - d) / 2, y: Double(r) * py + (py - d) / 2, width: d, height: d)
                    context.fill(Path(ellipseIn: rect), with: .color(ink.opacity(r == row ? 0.85 : 0.16)))
                }
            }
        }
    }
}

/// The left button's three faces: fan out, gather, put back.
private struct DeckIcon: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    enum Kind { case fan, stack, close }
    let kind: Kind

    var body: some View {
        ZStack {
            fan.opacity(kind == .fan ? 1 : 0).scaleEffect(kind == .fan ? 1 : 0.4).rotationEffect(.degrees(kind == .fan ? 0 : -40))
            stack.opacity(kind == .stack ? 1 : 0).scaleEffect(kind == .stack ? 1 : 0.4).rotationEffect(.degrees(kind == .stack ? 0 : -40))
            Image(systemName: "xmark")
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .opacity(kind == .close ? 1 : 0).scaleEffect(kind == .close ? 1 : 0.4).rotationEffect(.degrees(kind == .close ? 0 : -40))
        }
        .frame(width: 24, height: 24)
        .animation(.spring(response: 0.38, dampingFraction: 0.8), value: kind)
    }

    private var fan: some View {
        let card = RoundedRectangle(cornerRadius: 2.1, style: .continuous)
        let pivot = UnitPoint(x: 0.5, y: (21 - 4.6) / 11.4)
        return ZStack {
            card.fill((photoTheme?.cream ?? Theme.ink).opacity(0.4)).frame(width: 7.2, height: 11.4).rotationEffect(.degrees(-27), anchor: pivot)
            card.fill((photoTheme?.cream ?? Theme.ink).opacity(0.4)).frame(width: 7.2, height: 11.4).rotationEffect(.degrees(27), anchor: pivot)
            card.fill((photoTheme?.cream ?? Theme.ink)).frame(width: 7.2, height: 11.4)
                .overlay(card.stroke(.white, lineWidth: 1.5).padding(-0.75))
                .offset(y: -0.6)
        }
        .offset(y: -2)
    }

    private var stack: some View {
        VStack(spacing: 1.4) {
            Capsule().fill((photoTheme?.cream ?? Theme.ink)).frame(width: 7, height: 1.6)
            Capsule().fill((photoTheme?.cream ?? Theme.ink)).frame(width: 9.4, height: 1.6)
            RoundedRectangle(cornerRadius: 2.4, style: .continuous).fill((photoTheme?.cream ?? Theme.ink)).frame(width: 12, height: 9)
        }
    }
}

/// Glass buttons and the pill give a little when pressed.
private struct DeckPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.38, dampingFraction: 0.8), value: configuration.isPressed)
    }
}

// MARK: - Picking a note

/// Add Symptom's "Pick a note": the twelve blank notes as the deck's fanned hand (as on the registry), the
/// chosen one upright in the middle and the rest tilting away round a pivot below. Flick sideways or tap
/// a note to bring it forward; the springs, the paper tick and the glow in the chosen paper's colour are
/// the deck's. Under it, a tick per note and the count.
struct NoteStylePicker: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @Binding var styleID: Int?
    let font: NoteFont

    init(styleID: Binding<Int?>, font: NoteFont) {
        _styleID = styleID
        self.font = font
    }

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var pos = NoteSpring(k: 150, c: 19)
    @State private var dragging = false
    @State private var dragFrom = 0.0
    @State private var placed = false
    @State private var animating = false
    @State private var rest: Task<Void, Never>?

    private static let cardW = 300.0
    private static let k = 0.92
    private static let height: CGFloat = 330
    private var styles: [NoteStyle] { NoteStyle.all }
    private var focus: Int { styles.firstIndex { $0.id == (styleID ?? 2) } ?? 0 }

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                TimelineView(.animation(paused: !animating)) { timeline in
                    hand(size: geo.size, t: timeline.date.timeIntervalSinceReferenceDate)
                }
            }
            .frame(height: Self.height)
            // Not clipped (5 Dec): a clip drew a hard line across the fan where the notes ran past its frame.
            .zIndex(0)

            ticks
                .zIndex(1)
        }
        .sensoryFeedback(.selection, trigger: styleID)
        .onAppear {
            guard !placed else { return }
            placed = true
            pos.hold(Double(focus), at: Self.now())
        }
        .onDisappear { rest?.cancel() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Note, \(styles[focus].name), \(focus + 1) of \(styles.count)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: move(to: focus + 1)
            case .decrement: move(to: focus - 1)
            @unknown default: break
            }
        }
    }

    private func hand(size: CGSize, t: Double) -> some View {
        let p = pos.value(t)
        let window = styles.indices.filter { abs(Double($0) - p) <= 4.6 }
        let pill = styles[focus].paperColor
        return ZStack(alignment: .topLeading) {
            SoftGlow(color: pill, rect: CGRect(x: 60, y: 60, width: 300, height: 260), blur: 70)
                .frame(width: 420, height: 380)
                // No glow on a photograph.
                .opacity(photoTheme == nil ? 0.2 : 0)
                .position(x: size.width / 2, y: Self.height * 0.5)
                .animation(.easeInOut(duration: 0.8), value: pill)
                .allowsHitTesting(false)
            ForEach(window, id: \.self) { i in
                let at = place(i, p: p, size: size)
                NoteCanvas(style: styles[i], font: font, text: "How are you feeling today?")
                    .frame(width: Self.cardW)
                    .brightness(-at.dim * 0.35)
                    .saturation(1 - at.dim * 0.4)
                    .background {
                        SoftGlow(color: (photoTheme?.deep ?? Theme.ink), rect: CGRect(x: 20, y: 20, width: Self.cardW * 0.8, height: at.h * 0.18), blur: 22)
                            .frame(width: Self.cardW * 0.8 + 40, height: at.h * 0.18 + 40)
                            .offset(y: at.h * 0.42)
                            .opacity(0.24)
                    }
                    .scaleEffect(at.scale)
                    .rotationEffect(.degrees(at.rotation))
                    .position(x: at.x, y: at.y)
                    .opacity(at.opacity)
                    .zIndex(at.z)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        // Simultaneous, so the page still scrolls; only sideways drags turn the hand.
        .simultaneousGesture(drag(size: size))
    }

    private struct Pose {
        var x, y, scale, rotation, h, dim, opacity, z: Double
    }

    /// The deck's hand: 14° apart round a pivot below, the front note lifted and a little bigger.
    private func place(_ i: Int, p: Double, size: CGSize) -> Pose {
        let rel = Double(i) - p
        let lift = max(0, 1 - abs(rel))
        let box = styles[i].viewBox
        let h = Self.cardW * Double(box.height / max(1, box.width))
        let rc = (330 + 34 * lift) * Self.k
        let cy = Double(Self.height) * 0.5
        let pivot = cy + 364 * Self.k
        let ang = rel * 14 * .pi / 180
        return Pose(
            x: Double(size.width) / 2 + rc * sin(ang),
            y: pivot - rc * cos(ang),
            scale: (0.68 + 0.12 * lift) * Self.k,
            rotation: rel * 14,
            h: h,
            dim: min(0.12 * abs(rel), 0.5),
            opacity: clamp(4.5 - abs(rel), 0, 1),
            z: -abs(rel)
        )
    }

    private func drag(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let t = Self.now()
                if !dragging {
                    dragging = true
                    kick()
                    let here = pos.value(t)
                    pos.hold(here, at: t)
                    dragFrom = here
                }
                // Up and down belongs to the page.
                guard abs(value.translation.width) > 6, abs(value.translation.width) > abs(value.translation.height) else { return }
                let last = Double(styles.count - 1)
                var raw = dragFrom - value.translation.width / 104
                if raw < 0 { raw *= 0.35 } else if raw > last { raw = last + (raw - last) * 0.35 }
                pos.hold(raw, at: t)
                let r = Int(clamp(raw.rounded(), 0, last))
                if r != focus {
                    styleID = styles[r].id
                    BoardSound.deckCard(r)
                }
            }
            .onEnded { value in
                defer {
                    dragging = false
                    kick()
                }
                if hypot(value.translation.width, value.translation.height) <= 6 {
                    tap(at: value.location, size: size)
                    return
                }
                guard abs(value.translation.width) > abs(value.translation.height) else {
                    move(to: focus)
                    return
                }
                let v = clamp(-value.velocity.width / 104, -14, 14)
                let current = pos.value(Self.now())
                move(to: Int((current + clamp(v * 0.2, -2.6, 2.6)).rounded()), velocity: v)
            }
    }

    /// A tap on a note brings it to the middle.
    private func tap(at point: CGPoint, size: CGSize) {
        let p = pos.value(Self.now())
        let hits = styles.indices
            .map { ($0, place($0, p: p, size: size)) }
            .filter { $0.1.opacity > 0.3 }
            .sorted { $0.1.z > $1.1.z }
        for (i, hit) in hits {
            let a = -hit.rotation * .pi / 180
            let dx = Double(point.x) - hit.x, dy = Double(point.y) - hit.y
            let lx = dx * cos(a) - dy * sin(a), ly = dx * sin(a) + dy * cos(a)
            if abs(lx) <= Self.cardW * hit.scale / 2 && abs(ly) <= hit.h * hit.scale / 2 {
                move(to: i)
                return
            }
        }
    }

    private func move(to index: Int, velocity: Double? = nil) {
        let target = Int(clamp(Double(index), 0, Double(styles.count - 1)))
        let t = Self.now()
        if reduced { pos.hold(Double(target), at: t) } else { pos.go(Double(target), at: t, velocity: velocity) }
        if target != focus {
            styleID = styles[target].id
            BoardSound.deckCard(target)
        }
        kick()
    }

    private func kick() {
        animating = true
        rest?.cancel()
        rest = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled, !dragging else { return }
            animating = false
        }
    }

    private static func now() -> Double { Date().timeIntervalSinceReferenceDate }

    /// A tick per note (the chosen one tall) and the count, as on the registry's deck.
    private var ticks: some View {
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(styles.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i == focus ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.cream ?? Theme.ink).opacity(0.25))
                    .frame(width: 1.5, height: i == focus ? 14 : 7)
            }
            Text(String(format: "%02d / %02d", focus + 1, styles.count))
                .font(Typography.caption)
                .monospacedDigit()
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .padding(.leading, 6)
        }
        .frame(height: 14, alignment: .bottom)
        .frame(maxWidth: .infinity)
        .animation(.spring(response: 0.38, dampingFraction: 0.8), value: focus)
        .accessibilityHidden(true)
    }
}
