import Inject
import SwiftUI
import UIKit

/// The first thing anyone sees when nobody is signed in (first launch, and after signing out): Construct Design's
/// "kinra" screen, made Veya Health's. Three full-bleed photographs, each in its own light, with thin lines drawn
/// over them: All of you, connected (a hairline HUD of the Health Profile's readings), Gentle guidance (bars and
/// reminders sliding in), Less noise, more signal (contour lines and three plain signals). Swipe, or tap the dots
/// or "explore". At the bottom, on a soft violet flare, Get started is a swiper: slide the mark across and the
/// splash opens at its sign-in buttons. The design's assistant sheet and its self-playing demo are left out.
/// Its 393 × 852 layout is kept: what sits near the top is placed from the top, the words and buttons at the
/// bottom from the bottom, scaled to the screen's width. Its motion is tuned by hand: leave the physics.
/// See DESIGN.md › Intro.
struct IntroView: View {
    /// Get started is done: the swiper has turned into the sign-in buttons (5 Dec: on the intro itself, no
    /// separate sign-in screen).
    var onStart: () -> Void = {}
    /// Open at the sign-in buttons (signed out by the server, or a saved session opening).
    var startsAtSignIn = false
    /// A saved session is opening: "Opening your account…" in place of the buttons.
    var waiting = false
    var onApple: () -> Void = {}
    var onGoogle: () -> Void = {}
    /// Debug builds only: the seeded demo account.
    var onDemo: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl
    /// Where the carousel is. It only ever moves by one, forwards or back, round and round; the page shown is
    /// its remainder, so the last page slides on to the first as any other does.
    @State private var position = 0
    private var page: Int { Self.wrap(position) }
    private static func wrap(_ value: Int) -> Int { ((value % 3) + 3) % 3 }
    /// A finger is down on the pages (it resets by itself if the touch is cancelled).
    @GestureState private var holding = false
    /// The last turn was the person's own: the next one by itself waits longer.
    @State private var patient = false
    /// How many times each page has come in, so its drawings start again each time.
    @State private var came = [1, 0, 0]
    @State private var drag: CGFloat = 0
    @State private var dragging = false
    /// Guidance's reminders: a new one slides in every 3.4s while it's up.
    @State private var notes = 0
    @State private var tick = 0
    /// Someone is sliding Get started: the pages hold still meanwhile.
    @State private var swiping = false
    /// A document opened from the line above the dots.
    @State private var legal: LegalDocument?
    /// Get started has been slid: Apple and Google in its place, the footers and dots gone.
    @State private var signingIn = false

    private static let titles = ["All of you, connected", "Gentle guidance", "Less noise, more signal"]

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let k = IntroGeometry(size: size)
            ZStack {
                Color(hex: 0x0B0E15)
                // The page and its two neighbours, as slots on a ring: with three pages each is on screen once.
                ForEach([position - 1, position, position + 1], id: \.self) { slot in
                    pageView(Self.wrap(slot), k: k)
                        .frame(width: size.width, height: size.height)
                        .clipped()
                        .offset(x: CGFloat(slot - position) * size.width + drag)
                        .transition(.identity)
                        .accessibilityHidden(slot != position)
                }

                if !signingIn {
                    dots(k: k)
                        .transition(.opacity)
                }
                // The violet flare is Get started's light: it goes with it (6 Dec), the sign-in buttons have none.
                if !signingIn {
                    IntroFlare()
                        .position(x: size.width / 2, y: k.bottom(760))
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
                if signingIn {
                    signIn
                        .padding(.horizontal, 24)
                        .padding(.bottom, (852 - 790) * k.scale)
                        .frame(width: size.width, height: size.height, alignment: .bottom)
                        .transition(.opacity.combined(with: .offset(y: 16)))
                } else {
                    startButton
                        .position(x: size.width / 2, y: k.bottom(762))
                        .transition(.opacity)
                }
                consent(k: k)
                // Mute / unmute the music, top right: the same place as on onboarding's screens.
                SoundToggle()
                    .position(x: size.width - 24 - 22, y: k.top(104) + 22)
            }
            .contentShape(Rectangle())
            // The swipe, and with it a plain touch (no distance needed), which holds the pages while it's down.
            .gesture(swipe(width: size.width).simultaneously(with: DragGesture(minimumDistance: 0).updating($holding) { _, state, _ in state = true }))
        }
        .ignoresSafeArea()
        // Get started is a sideways slide close to the home indicator: the first swipe there is the app's.
        .defersSystemGestures(on: .bottom)
        .sheet(item: $legal) { LegalView(document: $0) }
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .task(id: notesRunning) {
            guard notesRunning else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.4))
                if Task.isCancelled { return }
                notes += 1
            }
        }
        // The pages turn by themselves, round and round, while the intro is up: 5.5s on a page (10s after the
        // person's own turn). Any turn starts the wait again; a finger on the pages or on Get started holds it.
        // Not under Reduce Motion, VoiceOver or Switch Control, and not while the app isn't in front.
        .task(id: autoKey) {
            guard autoTurning else { return }
            try? await Task.sleep(for: .seconds(patient ? 10 : 5.5))
            guard !Task.isCancelled, autoTurning else { return }
            step(1, quiet: true)
        }
        // A touch that ended without the swipe hearing of it (a call, Control Centre): put the pages back.
        .onChange(of: holding) { _, down in
            guard !down else { return }
            Task { @MainActor in
                guard dragging, !holding else { return }
                dragging = false
                withAnimation(reduceMotion ? nil : IntroGeometry.slide) { drag = 0 }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active, dragging || drag != 0 else { return }
            dragging = false
            drag = 0
        }
        .sensoryFeedback(.selection, trigger: tick)
        .onAppear { if startsAtSignIn { signingIn = true } }
        .enableInjection()
    }

    private var live: Bool { scenePhase == .active && !reduceMotion }
    private var notesRunning: Bool { live && page == 1 }
    private var autoTurning: Bool { live && !voiceOver && !switchControl && !dragging && !holding && !swiping }
    private var autoKey: String { "\(position)-\(autoTurning)" }

    // MARK: Pages

    @ViewBuilder private func pageView(_ i: Int, k: IntroGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            IntroPhoto(index: i, active: live && i == page)
            IntroShade(index: i)
            switch i {
            case 0: connected(k)
            case 1: guidance(k)
            default: signal(k)
            }
        }
    }

    /// All of you, connected: the Health Profile's readings in hairlines, the Veya mark linked to a watch and a
    /// report, and the title in the middle.
    private func connected(_ k: IntroGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            IntroHUD(k: k, live: live && page == 0)
                .id(came[0])
            VStack(spacing: 14) {
                linkRow
                title("All of you, connected", alignment: .center)
            }
            .frame(width: k.size.width)
            .background {
                Ellipse()
                    .fill(RadialGradient(colors: [Color(hex: 0x1C1410).opacity(0.34), Color(hex: 0x1C1410).opacity(0.16), .clear], center: .center, startRadius: 0, endRadius: 170))
                    .padding(.horizontal, 30)
                    .padding(.vertical, -40)
            }
            .position(x: k.size.width / 2, y: k.top(k.compact ? 300 : 392))
            foot("Every record, read together", "Labs, prescriptions, medicines, sleep, steps and symptoms, read as one Health Profile.", k: k, right: 128)
        }
    }

    /// Gentle guidance: a week's sleep as bars, and the app's reminders sliding in one after another.
    private func guidance(_ k: IntroGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            // Right-aligned, ending short of the mute button (top right).
            title("Gentle guidance", alignment: .trailing)
                .frame(width: k.size.width - 48 - 56, alignment: .trailing)
                .position(x: (k.size.width - 56) / 2, y: k.top(120))
            IntroBars(live: live && page == 1)
                .id(came[1])
                .frame(width: 110, height: 96, alignment: .topLeading)
                .position(x: k.x(28) + 55, y: k.top(244))
            IntroNotes(step: notes, compact: k.compact)
                .frame(width: k.size.width - 44, height: 200, alignment: .top)
                .position(x: k.size.width / 2, y: k.top(k.compact ? 300 : 380) + 100)
            foot("Guided with care", "Reminders and next steps from Care+, in plain words. Never pushy.", k: k, right: 120)
            Button {
                go(2)
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "arrow.up.right")
                        .font(Typography.subtext)
                    Text("explore")
                        .font(Typography.caption)
                }
                .foregroundStyle(.white)
                .frame(width: 82, height: 82)
                .background(
                    Circle().fill(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                )
                .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1))
            }
            .buttonStyle(IntroPressStyle(scale: 0.93))
            .accessibilityLabel("Explore: next page")
            .position(x: k.size.width - 22 - 41, y: k.bottom(639))
            .opacity(signingIn ? 0 : 1)
            .allowsHitTesting(!signingIn)
        }
    }

    /// Less noise, more signal: lines flowing round the body and three plain signals.
    private func signal(_ k: IntroGeometry) -> some View {
        ZStack(alignment: .topLeading) {
            IntroFlow(live: live && page == 2)
                .frame(width: 393, height: 420)
                .scaleEffect(k.scale, anchor: .topLeading)
                .frame(width: k.size.width, height: 420 * k.scale, alignment: .topLeading)
                .offset(y: k.top(196))
                .allowsHitTesting(false)
            title("Less noise, more signal", alignment: .leading)
                .frame(width: k.size.width - 48, alignment: .leading)
                .position(x: k.size.width / 2, y: k.top(118))
            IntroTags(k: k, live: live && page == 2)
                .id(came[2])
            foot("Know what to do next", "Care+ turns your records into a few clear steps, so you know what your body needs next.", k: k, right: 120)
        }
    }

    // MARK: Pieces

    /// The title (5 Dec, late): the name, VEYA HEALTH in `heading` (a step under the titles' `title`), white, and under it the page's line as its
    /// subtext in `cardTitle` at 72% white ("All of you, connected").
    private func title(_ line: String, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 6) {
            Text("VEYA HEALTH")
                .font(Typography.heading)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityLabel("Veya Health")
            Text(line)
                .font(Typography.cardTitle)
                .foregroundStyle(.white.opacity(0.72))
                .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(alignment == .center ? .center : alignment == .trailing ? .trailing : .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// The footer: a short heading and one line under it, anchored to the bottom.
    @ViewBuilder private func foot(_ heading: String, _ line: String, k: IntroGeometry, right: CGFloat) -> some View {
        if !signingIn { footer(heading, line, k: k, right: right).transition(.opacity) }
    }

    private func footer(_ heading: String, _ line: String, k: IntroGeometry, right: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(heading)
                .font(Typography.subtext)
                .foregroundStyle(.white)
            Text(line)
                .font(Typography.subtext)
                .foregroundStyle(.white.opacity(0.55))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: k.size.width - 24 - right, alignment: .leading)
        .position(x: 24 + (k.size.width - 24 - right) / 2, y: k.bottom(648))
    }

    /// The Veya mark (the pixel eyes on a white disc) linked to a watch and a report.
    private var linkRow: some View {
        HStack(spacing: -5) {
            IntroMark(size: 30)
                .zIndex(2)
            IntroGhost(symbol: "applewatch", delay: 0)
            IntroGhost(symbol: "doc.text", delay: 0.5)
        }
        .accessibilityHidden(true)
    }

    /// The medical disclaimer and the terms, on every page under Get started (5 Dec: here rather than a screen of
    /// their own in onboarding). Getting started agrees to them; each link opens its document.
    private func consent(k: IntroGeometry) -> some View {
        Text(Self.consentText)
            .font(Typography.caption)
            .foregroundStyle(.white.opacity(0.6))
            .tint(.white)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: k.size.width - 48)
            .environment(\.openURL, OpenURLAction { url in
                if let document = LegalDocument(rawValue: url.host() ?? "") { legal = document }
                return .handled
            })
            .position(x: k.size.width / 2, y: k.bottom(812))
    }

    private static var consentText: AttributedString {
        func link(_ title: String, _ document: LegalDocument) -> AttributedString {
            var part = AttributedString(title)
            part.link = URL(string: "veyahealth-legal://\(document.rawValue)")
            part.underlineStyle = Text.LineStyle.single
            part.foregroundColor = Color.white.opacity(0.85)
            return part
        }
        var text = AttributedString("Veya Health doesn't diagnose. By getting started you agree to our ")
        text += link("Terms", .terms)
        text += AttributedString(", ")
        text += link("Privacy Policy", .privacy)
        text += AttributedString(" and ")
        text += link("Medical Disclaimer", .disclaimer)
        text += AttributedString(".")
        return text
    }

    private func dots(k: IntroGeometry) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Button {
                    go(i)
                } label: {
                    Capsule()
                        .fill(.white.opacity(i == page ? 1 : 0.4))
                        .frame(width: i == page ? 14 : 5, height: 5)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Self.titles[i])
                .accessibilityAddTraits(i == page ? .isSelected : [])
            }
        }
        .animation(.spring(duration: 0.4, bounce: 0.3), value: page)
        .position(x: k.size.width / 2, y: k.bottom(716))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pages")
        .accessibilityAdjustableAction { direction in
            step(direction == .increment ? 1 : -1, quiet: false)
        }
    }

    /// Get started, on the flare: a swiper. Slide the mark across the dark glass pill to start (or tap it).
    /// Done, it turns into the sign-in buttons where it was.
    private var startButton: some View {
        IntroSwiper(onStart: {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.12)) { signingIn = true }
            onStart()
        }, onBusy: { swiping = $0 })
    }

    /// Sign in with Apple and Google (and the demo account in debug builds), or "Opening your account…" while a
    /// saved session opens.
    @ViewBuilder private var signIn: some View {
        if waiting {
            HStack(spacing: 10) {
                ProgressView().tint(.white)
                Text("Opening your account…")
                    .font(Typography.subtext)
                    .foregroundStyle(.white.opacity(0.8))
            }
            .frame(height: 56)
            .accessibilityElement(children: .combine)
        } else {
            VStack(spacing: 12) {
                // Above the buttons, not below: below, the consent line sits over it and takes its taps.
                #if DEBUG
                Button(action: onDemo) {
                    Text("Use the demo account")
                        .font(Typography.subtext)
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                #endif
                SignInButtons(onApple: onApple, onGoogle: onGoogle)
                    .environment(\.buttonGlow, false)
            }
        }
    }

    // MARK: Paging

    /// One page on (1) or back (-1), round the ring. `quiet`: a turn by itself, with no tick or haptic.
    private func step(_ delta: Int, quiet: Bool) {
        guard delta != 0 else { return }
        let next = Self.wrap(page + delta)
        came[next] += 1
        if !quiet {
            BoardSound.storyPage(next)
            tick += 1
        }
        patient = !quiet
        withAnimation(reduceMotion ? nil : IntroGeometry.slide) {
            position += delta
            drag = 0
        }
    }

    /// To a page by its number (a dot, "explore"): the short way round, so it's always one slide.
    private func go(_ to: Int) {
        var delta = Self.wrap(to) - page
        if delta == 2 { delta = -1 } else if delta == -2 { delta = 1 }
        step(delta, quiet: false)
    }

    /// A sideways swipe: the page and its neighbour follow the finger; 70pt or a quick flick turns the page,
    /// either way round the ring.
    private func swipe(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                let dx = value.translation.width
                if !dragging {
                    guard abs(dx) > abs(value.translation.height) else { return }
                    dragging = true
                }
                drag = max(-width, min(width, dx))
            }
            .onEnded { value in
                guard dragging else { return }
                dragging = false
                let dx = value.translation.width
                let fast = abs(value.velocity.width) > 450
                if dx < -70 || (fast && dx < -24) {
                    step(1, quiet: false)
                } else if dx > 70 || (fast && dx > 24) {
                    step(-1, quiet: false)
                } else {
                    withAnimation(reduceMotion ? nil : IntroGeometry.slide) { drag = 0 }
                }
            }
    }
}

// MARK: - Geometry

/// The design's 393 × 852 screen, scaled to the width: `top(y)` places from the top, `bottom(y)` keeps the
/// distance to the bottom the design has, so the footer, the dots and the button sit right on any iPhone.
struct IntroGeometry {
    let size: CGSize
    var scale: CGFloat { size.width / 393 }
    /// Shorter screens (iPhone SE): some drawings are left out so nothing overlaps.
    var compact: Bool { size.height / max(size.width, 1) < 2.0 }
    func x(_ v: CGFloat) -> CGFloat { v * scale }
    func top(_ y: CGFloat) -> CGFloat { y * scale }
    func bottom(_ y: CGFloat) -> CGFloat { size.height - (852 - y) * scale }
    /// The design's page slide: 0.7s on (.22, .94, .26, 1).
    static var slide: Animation { .timingCurve(0.22, 0.94, 0.26, 1, duration: 0.7) }
}

// MARK: - Photo, shade, mark

/// The page's photograph (Assets › Intro, from `client/scripts/intro-art.sh`), drifting and scaling between 1.04
/// and 1.08 over 14 to 16s. Without the photographs, each page's light as a gradient.
private struct IntroPhoto: View {
    let index: Int
    let active: Bool

    private static let names = ["IntroConnected", "IntroGuidance", "IntroSignal"]
    private static let periods: [Double] = [14, 16, 15]
    private static let grounds: [[UInt32]] = [
        [0xE4CDB0, 0xB58663, 0x6B4129, 0x1E140F],
        [0xA9D3F2, 0x6CA6DB, 0x3D6E9E, 0x13233A],
        [0xEDB28C, 0xC66C47, 0x7E3520, 0x241009],
    ]

    var body: some View {
        TimelineView(.animation(paused: !active)) { context in
            let period = Self.periods[index]
            let t = context.date.timeIntervalSinceReferenceDate / period
            // An ease-in-out there and back, as `alternate` plays it (the middle page the other way round).
            let wave = (1 - cos(t * .pi)) / 2
            let p = index == 1 ? 1 - wave : wave
            let scale: CGFloat = 1.04 + 0.04 * p
            let dx: CGFloat = -4 + 9 * p
            let dy: CGFloat = -6 * p
            picture
                .scaleEffect(scale)
                .offset(x: dx, y: dy)
        }
    }

    @ViewBuilder private var picture: some View {
        if let image = UIImage(named: Self.names[index]) {
            GeometryReader { geo in
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
            }
            .accessibilityHidden(true)
        } else {
            LinearGradient(colors: Self.grounds[index].map { Color(hex: $0) }, startPoint: .top, endPoint: .bottom)
                .overlay(
                    RadialGradient(colors: [.white.opacity(0.22), .clear], center: UnitPoint(x: 0.55, y: 0.38), startRadius: 0, endRadius: 260)
                )
        }
    }
}

/// Dark at the very top for the status bar, and from 56% down to near black, so the words and the button read.
private struct IntroShade: View {
    let index: Int

    var body: some View {
        let edge = index == 1 ? Color(hex: 0x080B12) : Color(hex: 0x090B11)
        let tint = index == 1 ? Color(red: 10 / 255, green: 14 / 255, blue: 22 / 255) : Color(red: 10 / 255, green: 12 / 255, blue: 18 / 255)
        ZStack {
            LinearGradient(stops: [
                .init(color: tint.opacity(index == 1 ? 0.08 : 0.26), location: 0),
                .init(color: tint.opacity(0), location: 0.13),
            ], startPoint: .top, endPoint: .bottom)
            LinearGradient(stops: [
                .init(color: tint.opacity(0), location: index == 1 ? 0.58 : 0.56),
                .init(color: tint.opacity(index == 1 ? 0.4 : 0.42), location: 0.72),
                .init(color: edge.opacity(index == 1 ? 0.9 : 0.88), location: 0.9),
                .init(color: edge, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .allowsHitTesting(false)
    }
}

/// The Veya mark for the intro: the pixel eyes, in My Health's purple, on a white disc.
private struct IntroMark: View {
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(.white)
            .frame(width: size, height: size)
            .overlay {
                PixelEyes(accent: Theme.Card.myHealth, cell: size / 26)
                    .allowsHitTesting(false)
            }
            .accessibilityHidden(true)
    }
}

/// An outlined device chip beside the mark, nudging sideways and back (3.6s).
private struct IntroGhost: View {
    let symbol: String
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = (context.date.timeIntervalSinceReferenceDate - delay) / 3.6
            let p = (1 - cos(t * 2 * .pi)) / 2
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(.white.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.6), lineWidth: 1.2))
                .frame(width: 26, height: 26)
                .overlay {
                    Image(systemName: symbol)
                        .font(Typography.caption)
                        .foregroundStyle(.white.opacity(0.8))
                }
                .offset(x: reduceMotion ? 0 : 3 * p)
                .opacity(reduceMotion ? 1 : 0.75 + 0.25 * p)
        }
    }
}

private struct IntroPressStyle: ButtonStyle {
    let scale: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}

// MARK: - All of you, connected: the HUD

/// The Health Profile's readings in 1.1pt hairlines: the four sources running into the TODAY dial, a long arc
/// past it, the resting heart rate ring, the sleep ring, and the score over its rule. The strokes draw
/// themselves in (1.6s on (.45, .05, .2, 1), 0.15 to 0.55s apart), then breathe; the dial pings every 3.2s; the
/// heart rate ticks every 1.3s and the score counts up. Sample readings, as the screen describes the app.
private struct IntroHUD: View {
    let k: IntroGeometry
    let live: Bool

    @State private var drawn = false
    @State private var heart = 58
    @State private var score = 64

    private var line: Color { .white.opacity(0.78) }
    private var label: Color { .white.opacity(0.62) }

    var body: some View {
        TimelineView(.animation(paused: !live)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            ZStack(alignment: .topLeading) {
                dial(now)
                heartRing(now)
                if !k.compact {
                    sleepRing(now)
                    scoreRule
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard live else {
                drawn = true
                score = 72
                return
            }
            drawn = true
            Task { @MainActor in
                for value in 65...72 {
                    try? await Task.sleep(for: .milliseconds(90))
                    score = value
                }
            }
        }
        .task(id: live) {
            guard live else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.3))
                if Task.isCancelled { return }
                let r = Double.random(in: 0...1)
                heart = r > 0.7 ? 59 : r > 0.55 ? 57 : 58
            }
        }
    }

    private func breathe(_ now: Double, delay: Double) -> Double {
        guard live else { return 1 }
        let t = (now - delay) / 4.2
        return 1 - 0.45 * (1 - cos(t * 2 * .pi)) / 2
    }

    private func draw(_ delay: Double, duration: Double = 1.6) -> Animation? {
        live ? .timingCurve(0.45, 0.05, 0.2, 1, duration: duration).delay(delay) : nil
    }

    private func path(_ build: (inout Path) -> Void) -> Path {
        var p = Path()
        build(&p)
        return p.applying(CGAffineTransform(scaleX: k.scale, y: k.scale))
    }

    private func text(_ s: String, _ font: Font, _ color: Color, x: CGFloat, y: CGFloat, anchor: UnitPoint = .center) -> some View {
        Text(s)
            .font(font)
            .tracking(0.4)
            .foregroundStyle(color)
            .fixedSize()
            .frame(width: 0, height: 0, alignment: Alignment(horizontal: anchor == .leading ? .leading : anchor == .trailing ? .trailing : .center, vertical: .center))
            .position(x: k.x(x), y: k.top(y))
    }

    /// TODAY: the four sources feeding a dial, with a long arc sweeping past it.
    private func dial(_ now: Double) -> some View {
        let sources = ["LABS", "MEDS", "SLEEP", "NOTES"]
        let ping = live ? ((now - 1.2).truncatingRemainder(dividingBy: 3.2) + 3.2).truncatingRemainder(dividingBy: 3.2) / 3.2 : 1
        let pingK = min(1, ping / 0.7)
        return ZStack(alignment: .topLeading) {
            Group {
                path { $0.move(to: CGPoint(x: 0, y: 170)); $0.addLine(to: CGPoint(x: 52, y: 170)) }
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(line, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                    .animation(draw(0.15), value: drawn)
                path { $0.move(to: CGPoint(x: 104, y: 34)); $0.addCurve(to: CGPoint(x: 34, y: 316), control1: CGPoint(x: 170, y: 86), control2: CGPoint(x: 182, y: 236)) }
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(line, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                    .animation(draw(0.55, duration: 2.1), value: drawn)
                Circle()
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(line, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                    .rotationEffect(.degrees(180))
                    .frame(width: k.x(88), height: k.x(88))
                    .position(x: k.x(96), y: k.top(170))
                    .animation(draw(0.35), value: drawn)
                ForEach(0..<4, id: \.self) { i in
                    let y = CGFloat(86 + i * 56)
                    ZStack(alignment: .topLeading) {
                        Circle().fill(.white.opacity(0.6)).frame(width: 2.2, height: 2.2).position(x: k.x(12), y: k.top(y))
                        text(sources[i], Typography.eyebrow, label, x: 20, y: y, anchor: .leading)
                    }
                    .opacity(drawn ? 1 : 0)
                    .animation(live ? .easeOut(duration: 0.8).delay(0.3 + Double(i) * 0.12) : nil, value: drawn)
                }
            }
            .opacity(breathe(now, delay: 2))
            text("TODAY", Typography.eyebrow, label, x: 96, y: 170)
                .opacity(drawn ? 1 : 0)
                .animation(live ? .easeOut(duration: 0.8).delay(0.6) : nil, value: drawn)
            Circle()
                .stroke(.white.opacity(0.35), lineWidth: 1)
                .frame(width: k.x(88), height: k.x(88))
                .scaleEffect(live ? 1 + 0.32 * pingK : 1)
                .opacity(live ? 0.7 * (1 - pingK) : 0)
                .position(x: k.x(96), y: k.top(170))
        }
    }

    /// Resting heart rate: a dotted track and the arc to it, the figure in the middle.
    private func heartRing(_ now: Double) -> some View {
        ZStack(alignment: .topLeading) {
            Group {
                Circle()
                    .stroke(.white.opacity(0.42), style: StrokeStyle(lineWidth: 3, dash: [0.9, 3.3]))
                    .frame(width: k.x(54), height: k.x(54))
                    .position(x: k.x(336), y: k.top(176))
                Circle()
                    .trim(from: 0, to: drawn ? 0.72 : 0)
                    .stroke(line, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: k.x(54), height: k.x(54))
                    .position(x: k.x(336), y: k.top(176))
                    .animation(draw(0.35), value: drawn)
                path { $0.move(to: CGPoint(x: 356, y: 148)); $0.addLine(to: CGPoint(x: 364, y: 140)) }
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(line, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                    .animation(draw(0.15), value: drawn)
            }
            .opacity(breathe(now, delay: 2.8))
            text("\(heart)", Typography.numeral(22), .white, x: 336, y: 177)
                .contentTransition(.numericText())
                .animation(.snappy, value: heart)
            text("RESTING BPM", Typography.eyebrow, label, x: 336, y: 218)
                .opacity(drawn ? 1 : 0)
                .animation(live ? .easeOut(duration: 0.8).delay(0.6) : nil, value: drawn)
        }
    }

    /// Last night's sleep: a 290° arc with a crosshair, and the hours beside it.
    private func sleepRing(_ now: Double) -> some View {
        ZStack(alignment: .topLeading) {
            Group {
                Circle()
                    .trim(from: 0, to: drawn ? 0.8 : 0)
                    .stroke(line, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                    .rotationEffect(.degrees(-30))
                    .frame(width: k.x(54), height: k.x(54))
                    .position(x: k.x(330), y: k.top(582))
                    .animation(draw(0.55, duration: 2.1), value: drawn)
                path {
                    $0.move(to: CGPoint(x: 290, y: 582)); $0.addLine(to: CGPoint(x: 310, y: 582))
                    $0.move(to: CGPoint(x: 350, y: 582)); $0.addLine(to: CGPoint(x: 368, y: 582))
                }
                .trim(from: 0, to: drawn ? 1 : 0)
                .stroke(line, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
                .animation(draw(0.15), value: drawn)
            }
            .opacity(breathe(now, delay: 3.4))
            text("SLEEP", Typography.eyebrow, label, x: 282, y: 630, anchor: .leading)
                .opacity(drawn ? 1 : 0)
                .animation(live ? .easeOut(duration: 0.8).delay(0.6) : nil, value: drawn)
            text("7:12", Typography.caption, .white.opacity(0.85), x: 368, y: 630, anchor: .trailing)
        }
    }

    /// The Health Profile's score over its rule, counting up as the page comes in.
    private var scoreRule: some View {
        ZStack(alignment: .topLeading) {
            text("\(score)", Typography.numeral(28), .white, x: 282, y: 684, anchor: .leading)
                .contentTransition(.numericText())
            text("/100", Typography.eyebrow, label, x: 330, y: 688, anchor: .leading)
            path {
                $0.move(to: CGPoint(x: 282, y: 708)); $0.addLine(to: CGPoint(x: 372, y: 708))
                $0.move(to: CGPoint(x: 318, y: 703)); $0.addLine(to: CGPoint(x: 318, y: 713))
            }
            .trim(from: 0, to: drawn ? 1 : 0)
            .stroke(line, style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
            .animation(draw(0.35), value: drawn)
            text("HEALTH SCORE", Typography.eyebrow, label, x: 282, y: 726, anchor: .leading)
                .opacity(drawn ? 1 : 0)
                .animation(live ? .easeOut(duration: 0.8).delay(0.6) : nil, value: drawn)
        }
    }
}

// MARK: - Gentle guidance

/// Sleep for three days as rounded white bars on translucent tracks, growing in with a springy 1.1s.
private struct IntroBars: View {
    let live: Bool
    @State private var grown = false
    private static let days: [(String, CGFloat)] = [("Mon", 0.82), ("Tue", 0.52), ("Wed", 0.9)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(Self.days.enumerated()), id: \.offset) { i, day in
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white.opacity(0.22))
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.white)
                            .scaleEffect(x: 1, y: grown ? day.1 : 0.04, anchor: .bottom)
                            .animation(live ? .spring(duration: 1.1, bounce: 0.35).delay(0.15 + Double(i) * 0.12) : nil, value: grown)
                    }
                    .frame(width: 22, height: 64)
                }
            }
            Text("Sleep · Mon Tue Wed")
                .font(Typography.caption)
                .foregroundStyle(.white.opacity(0.55))
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep this week: Monday good, Tuesday shorter, Wednesday the best")
        .onAppear { grown = true }
    }
}

/// The app's own reminders on glass, a new one sliding in from the top every 3.4s and pushing the other down;
/// the oldest fades away.
private struct IntroNotes: View {
    let step: Int
    let compact: Bool

    private struct Note: Identifiable {
        let symbol: String
        let title: String
        let line: String
        let time: String
        var id: String { title }
    }

    private static let notes = [
        Note(symbol: "pills.fill", title: "Atorvastatin 10 mg\nat 9:00 PM.", line: "A reminder. Tap to log it.", time: "20:55"),
        Note(symbol: "doc.text.fill", title: "Your lab report\nhas been read.", line: "ALT is above range. Care+ explains.", time: "12:23"),
        Note(symbol: "drop.fill", title: "Two more glasses\nbefore the evening.", line: "Water is on track today.", time: "16:40"),
        Note(symbol: "moon.fill", title: "Seven hours and twelve\nminutes of sleep.", line: "Longer than your usual.", time: "07:10"),
    ]

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(Array(Self.notes.enumerated()), id: \.element.id) { i, note in
                let slot = (i + step) % Self.notes.count
                card(note)
                    .offset(y: slot == 0 ? 0 : slot == 1 ? 92 : slot == 2 ? 150 : -46)
                    .scaleEffect(slot >= 2 ? (slot == 2 ? 0.92 : 0.94) : 1)
                    .opacity(slot == 0 || (slot == 1 && !compact) ? 1 : 0)
                    .zIndex(slot == 0 ? 2 : slot == 1 ? 1 : 0)
                    .transaction { t in
                        // The one coming back round jumps above the stack unseen; the rest glide.
                        t.animation = slot == 3 ? nil : .timingCurve(0.22, 1, 0.3, 1, duration: 0.8)
                    }
                    .accessibilityHidden(slot > (compact ? 0 : 1))
            }
        }
    }

    private func card(_ note: Note) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Circle()
                .fill(Color(hex: 0x10141B))
                .frame(width: 30, height: 30)
                .overlay {
                    Image(systemName: note.symbol)
                        .font(Typography.caption)
                        .foregroundStyle(.white)
                }
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 6) {
                Text(note.title)
                    .font(Typography.subtext)
                    .foregroundStyle(.white)
                    .lineSpacing(-1)
                    .padding(.trailing, 40)
                    .fixedSize(horizontal: false, vertical: true)
                Text(note.line)
                    .font(Typography.caption)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 14)
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .frame(height: 82, alignment: .top)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topTrailing) {
            Text(note.time)
                .font(Typography.caption)
                .foregroundStyle(.white.opacity(0.7))
                .padding(.top, 13)
                .padding(.trailing, 16)
        }
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 232 / 255, green: 238 / 255, blue: 244 / 255).opacity(0.34), Color(red: 214 / 255, green: 224 / 255, blue: 234 / 255).opacity(0.2)], startPoint: .top, endPoint: .bottom))
                .background(.ultraThinMaterial.opacity(0.35), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        )
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 1))
        .shadow(color: Color(red: 5 / 255, green: 10 / 255, blue: 20 / 255).opacity(0.45), radius: 15, y: 10)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Less noise, more signal

/// Contour lines round the body, as the design draws them: two streams of rippling vertical lines, warped rings
/// breathing out from the hip, three long curves tying them together. One canvas, one loop, this page only.
private struct IntroFlow: View {
    let live: Bool

    var body: some View {
        TimelineView(.animation(paused: !live)) { context in
            let t = live ? context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000) : 2.2
            Canvas { g, _ in
                Self.draw(&g, t: t)
            }
        }
        .accessibilityHidden(true)
    }

    private static func warm(_ a: Double, _ g: Double = 236, _ b: Double = 224) -> Color {
        Color(red: 1, green: g / 255, blue: b / 255).opacity(a)
    }

    private static func draw(_ g: inout GraphicsContext, t: Double) {
        func stream(_ x0: Double, _ n: Int, _ gap: Double, _ dir: Double) {
            for i in 0..<n {
                let a = 0.16 + 0.24 * sin(Double(i) / Double(n - 1) * .pi)
                var p = Path()
                var y: Double = 30
                while y <= 380 {
                    let env = sin((y - 30) / 350 * .pi)
                    let ripple: Double = 14 * sin(y * 0.022 + t * 0.9 + Double(i) * 0.35) + 8 * sin(y * 0.05 - t * 0.6)
                    let x: Double = x0 + Double(i) * gap + dir * env * ripple
                    if y == 30 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
                    y += 6
                }
                g.stroke(p, with: .color(warm(a)), lineWidth: 0.8)
            }
        }
        stream(52, 6, 9, 1)
        stream(298, 7, 9, -1)
        let cx: Double = 200
        let cy: Double = 182
        for k in 0..<9 {
            let r: Double = (Double(k) * 11 + t * 9).truncatingRemainder(dividingBy: 99) + 6
            let fade: Double = min(1, r / 24) * max(0, 1 - r / 105)
            var p = Path()
            for s in 0...64 {
                let th: Double = Double(s) / 64 * .pi * 2
                let rr: Double = r * (1 + 0.12 * sin(3 * th + t * 0.8 + Double(k) * 0.4) + 0.06 * sin(5 * th - t))
                let point = CGPoint(x: cx + cos(th) * rr * 1.08, y: cy + sin(th) * rr * 0.86)
                if s == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
            p.closeSubpath()
            g.stroke(p, with: .color(warm(0.5 * fade, 232, 218)), lineWidth: 0.8)
        }
        for j in 0..<3 {
            let jd = Double(j)
            var p = Path()
            p.move(to: CGPoint(x: 70, y: 120 + jd * 40))
            p.addCurve(to: CGPoint(x: cx, y: cy + (jd - 1) * 30),
                       control1: CGPoint(x: 130, y: 100 + jd * 40 + 20 * sin(t + jd)),
                       control2: CGPoint(x: 160, y: 170 + 18 * cos(t * 0.8 + jd)))
            p.addCurve(to: CGPoint(x: 330, y: 110 + jd * 46),
                       control1: CGPoint(x: 250, y: 200 + jd * 26),
                       control2: CGPoint(x: 290, y: 150 + 22 * sin(t * 0.7 + jd)))
            g.stroke(p, with: .color(warm(0.22)), lineWidth: 0.8)
        }
    }
}

/// Three plain signals drifting over the lines, each with a pulsing dot under it.
private struct IntroTags: View {
    let k: IntroGeometry
    let live: Bool
    @State private var shown = false

    private struct Tag {
        let text: String
        let x: CGFloat
        let y: CGFloat
        let trailing: Bool
        let dot: CGFloat
        let period: Double
        let phase: Double
        let pulse: Double
    }

    private var tags: [Tag] {
        var all = [
            Tag(text: "rest more tonight", x: 24, y: 238, trailing: true, dot: -26, period: 7, phase: 2, pulse: 0),
            Tag(text: "LDL is improving", x: 22, y: 322, trailing: false, dot: 20, period: 8, phase: 5, pulse: 0.8),
        ]
        if !k.compact {
            all.append(Tag(text: "ask your doctor", x: 28, y: 474, trailing: true, dot: 0, period: 6.4, phase: 1, pulse: 1.6))
        }
        return all
    }

    var body: some View {
        TimelineView(.animation(paused: !live)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            ZStack(alignment: .topLeading) {
                ForEach(Array(tags.enumerated()), id: \.offset) { i, tag in
                    let p = live ? (1 - cos((now + tag.phase) / tag.period * .pi)) / 2 : 0.5
                    let pulse = live ? (((now - tag.pulse).truncatingRemainder(dividingBy: 2.4)) + 2.4).truncatingRemainder(dividingBy: 2.4) / 2.4 : 1
                    let pk = min(1, pulse / 0.8)
                    VStack(spacing: 22) {
                        Text(tag.text)
                            .font(Typography.caption)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(red: 1, green: 232 / 255, blue: 220 / 255).opacity(0.24), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color(red: 1, green: 240 / 255, blue: 232 / 255).opacity(0.16), lineWidth: 1))
                            .fixedSize()
                        Circle()
                            .fill(.white)
                            .frame(width: 7, height: 7)
                            .overlay {
                                Circle()
                                    .stroke(.white.opacity(0.7), lineWidth: 1)
                                    .frame(width: 19, height: 19)
                                    .scaleEffect(live ? 0.4 + 1.3 * pk : 1)
                                    .opacity(live ? 0.9 * (1 - pk) : 0)
                            }
                            .offset(x: tag.dot)
                    }
                    .offset(x: 4 * p, y: -5 + 11 * p)
                    .opacity(shown ? 1 : 0)
                    .animation(live ? .easeOut(duration: 0.9).delay(0.4 + Double(i) * 0.2) : nil, value: shown)
                    .fixedSize()
                    .frame(width: k.size.width - k.x(tag.x) * 2, alignment: tag.trailing ? .trailing : .leading)
                    .position(x: k.size.width / 2, y: k.top(tag.y) + 22)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Signals: rest more tonight, LDL is improving, ask your doctor")
        .onAppear { shown = true }
    }
}

// MARK: - Get started, as a swiper

/// The dark glass pill with the mark at its left, made a swiper: drag the mark to the right end and the intro
/// goes on to sign-in. It follows the finger; "Get started" fades as it goes and a violet trail fills behind it;
/// past three quarters (or a quick flick) it runs to the end with a success tap, otherwise it springs back.
/// Left alone, a soft light runs along the words and the chevrons breathe, so it reads as something to slide.
/// The slide can start anywhere on the pill; a tap nudges the mark once, as a hint. VoiceOver: a button.
private struct IntroSwiper: View {
    let onStart: () -> Void
    /// Told when a finger is on the mark (and when it lets go), so the pages don't turn meanwhile.
    var onBusy: (Bool) -> Void = { _ in }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var offset: CGFloat = 0
    @State private var done = false
    @State private var armed = false
    @State private var finished = 0
    @State private var busy = false
    @Environment(\.scenePhase) private var scenePhase
    /// A finger is on the pill (it resets by itself if the touch is cancelled).
    @GestureState private var touching = false

    private static let width: CGFloat = 252
    private static let height: CGFloat = 60
    private static let inset: CGFloat = 7
    private static let knob: CGFloat = 46
    private static var travel: CGFloat { width - inset * 2 - knob }
    private var progress: CGFloat { min(1, max(0, offset / Self.travel)) }
    private let ink = Color(hex: 0xE9EEF6)
    private let violet = Color(hex: 0x9A6BFF)

    var body: some View {
        ZStack(alignment: .leading) {
            // The trail: violet light filling from the left to the mark.
            Capsule()
                .fill(LinearGradient(colors: [violet.opacity(0.05), violet.opacity(0.45)], startPoint: .leading, endPoint: .trailing))
                .frame(width: Self.inset + Self.knob + offset + Self.inset, height: Self.height)
                .opacity(offset > 1 ? 1 : 0)

            label
                .padding(.leading, Self.inset + Self.knob + 16)
                .padding(.trailing, 22)
                .opacity(Double(max(0, 1 - progress * 1.6)))

            IntroMark(size: Self.knob)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                .scaleEffect(armed ? 1.06 : 1)
                .offset(x: Self.inset + offset)
        }
        .frame(width: Self.width, height: Self.height)
        .background(
            Capsule().fill(LinearGradient(colors: [Color(red: 40 / 255, green: 46 / 255, blue: 58 / 255).opacity(0.82), Color(red: 24 / 255, green: 28 / 255, blue: 37 / 255).opacity(0.9)], startPoint: .top, endPoint: .bottom))
        )
        .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.6), radius: 15, y: 10)
        // The whole pill takes the slide (and wins over the pages' swipe under it); a tap on it is the hint.
        .contentShape(Capsule())
        .highPriorityGesture(drag)
        // A touch that ended without the slide hearing of it (a call, Control Centre), or the app leaving the
        // front mid-slide: the mark springs back and the pages are let go.
        .onChange(of: touching) { _, down in
            guard !down else { return }
            Task { @MainActor in
                guard busy, !touching else { return }
                letGo()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active, busy || (offset != 0 && !done) { letGo() }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: armed)
        .sensoryFeedback(.success, trigger: finished)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Get started")
        .accessibilityHint("Swipe right, or double-tap, to sign in")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { finish() }
    }

    /// "Get started" with a soft light running along it, and three chevrons breathing towards the end.
    private var label: some View {
        TimelineView(.animation(paused: reduceMotion || offset > 0)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            let sweep = reduceMotion ? 2 : (now.truncatingRemainder(dividingBy: 2.6)) / 2.6 * 2.2 - 0.6
            HStack(spacing: 0) {
                Text("Get started")
                    .font(Typography.button)
                    .foregroundStyle(ink.opacity(0.78))
                    .overlay {
                        LinearGradient(stops: [
                            .init(color: .clear, location: max(0, sweep - 0.25)),
                            .init(color: .white, location: min(1, max(0, sweep))),
                            .init(color: .clear, location: min(1, sweep + 0.25)),
                        ], startPoint: .leading, endPoint: .trailing)
                        .mask(Text("Get started").font(Typography.button))
                    }
                    .lineLimit(1)
                Spacer(minLength: 8)
                HStack(spacing: -4) {
                    ForEach(0..<3, id: \.self) { i in
                        let wave = reduceMotion ? 0.6 : 0.25 + 0.75 * max(0, sin((now * 2.4) - Double(i) * 0.7))
                        Image(systemName: "chevron.right")
                            .font(Typography.caption)
                            .foregroundStyle(ink.opacity(wave))
                    }
                }
            }
        }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touching) { _, state, _ in state = true }
            .onChanged { value in
                guard !done else { return }
                if !busy {
                    busy = true
                    onBusy(true)
                }
                let x = min(Self.travel, max(0, value.translation.width))
                offset = x
                let over = x / Self.travel > 0.75
                if over != armed { armed = over }
            }
            .onEnded { value in
                busy = false
                onBusy(false)
                guard !done else { return }
                let flick = value.predictedEndTranslation.width - value.translation.width > 120
                if progress > 0.75 || (flick && progress > 0.3) {
                    finish()
                } else if abs(value.translation.width) < 6, abs(value.translation.height) < 6 {
                    // A tap, not a slide: show that it moves.
                    armed = false
                    hint()
                } else {
                    armed = false
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.35)) { offset = 0 }
                }
            }
    }

    /// Back to the start, with the pages free to turn again (a slide that was cut short).
    private func letGo() {
        busy = false
        onBusy(false)
        guard !done else { return }
        armed = false
        withAnimation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.35)) { offset = 0 }
    }

    private func finish() {
        guard !done else { return }
        done = true
        armed = true
        finished += 1
        withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0)) { offset = Self.travel }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 220))
            onStart()
        }
    }

    /// A tap on the mark: it slides a little way and back, to show it moves.
    private func hint() {
        guard !done, !reduceMotion else { return }
        withAnimation(.spring(duration: 0.3, bounce: 0)) { offset = 34 }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(260))
            withAnimation(.spring(duration: 0.5, bounce: 0.45)) { offset = 0 }
        }
    }
}

// MARK: - The flare

/// The soft light behind Get started: two tilted ellipses that sway about ten degrees and breathe, over a wide
/// glow, in a violet near My Health's purple.
struct IntroFlare: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let f1 = Color(hex: 0xE0B8FF)
    private let f2 = Color(hex: 0x9A6BFF)
    private let f3 = Color(hex: 0x5A2DFF)

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let now = context.date.timeIntervalSinceReferenceDate
            let a = reduceMotion ? 0.5 : (1 - cos(now / 7 * .pi)) / 2
            let b = reduceMotion ? 0.5 : (1 - cos(now / 5.2 * .pi)) / 2
            let c = reduceMotion ? 0.5 : (1 - cos(now / 3.8 * .pi)) / 2
            ZStack {
                Ellipse()
                    .fill(RadialGradient(colors: [f3.opacity(0.85), f3.opacity(0.38), .clear], center: .center, startRadius: 0, endRadius: 145))
                    .frame(width: 130, height: 290)
                    .scaleEffect(x: 0.94 + 0.1 * a, y: 0.9 + 0.16 * a, anchor: UnitPoint(x: 0.5, y: 0.94))
                    .rotationEffect(.degrees(36 + 10 * a), anchor: UnitPoint(x: 0.5, y: 0.94))
                    .opacity(0.62)
                    .offset(x: -5, y: -105)
                Ellipse()
                    .fill(RadialGradient(colors: [f1, f2, f2.opacity(0.3), .clear], center: .center, startRadius: 0, endRadius: 95))
                    .frame(width: 84, height: 190)
                    .scaleEffect(0.92 + 0.13 * b, anchor: UnitPoint(x: 0.5, y: 0.96))
                    .rotationEffect(.degrees(28 + 12 * b), anchor: UnitPoint(x: 0.5, y: 0.96))
                    .offset(x: -54 + 8 * b, y: -55 - 14 * b)
                    .opacity(0.72 + 0.23 * b)
                Ellipse()
                    .fill(RadialGradient(colors: [f2.opacity(0.8), .clear], center: .center, startRadius: 0, endRadius: 115))
                    .frame(width: 230, height: 96)
                    .scaleEffect(x: 0.9 + 0.16 * c, y: 0.8 + 0.3 * c)
                    .opacity(0.5 + 0.35 * c)
                    .offset(x: -35, y: 12)
            }
            .blendMode(.plusLighter)
        }
        .frame(width: 1, height: 1)
        .accessibilityHidden(true)
    }
}

#Preview {
    IntroView(onStart: {})
}
