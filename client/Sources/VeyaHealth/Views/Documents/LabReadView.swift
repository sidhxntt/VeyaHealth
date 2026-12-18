// Construct Design · kin. Its motion is tuned by hand: leave the physics. https://www.tobiadonadon.com/projects/construct/design?block=kin

import SwiftData
import SwiftUI
import UIKit

/// The lab tube: the website's Health Profile section (Construct Design · kin, `web/components/Kin.tsx`), its phone
/// layout, reading the person's own lab results. A tube of blood stands on the right; each test is a tick on the
/// scale beside it (red when it's outside its range). A beam of light stands on the tube where the reading is, and
/// the result rides beside it: the test, its value and unit, where it sits in the report's range, the result before
/// it and the report it's from. Drag along the tube to read; left alone, the beam glides between the results worth
/// a look. Opened from the arrow beside "Your Lab Reports". DESIGN.md › Documents › The lab tube.
///
/// Kept from the design: the photograph, the beam, the scale, the reading's place and type sizes, its motion (the
/// beam eased 0.16 a frame to the finger and 0.045 when touring, a rest of 3.4 s, the value's flip, the range
/// knob's overshoot) and the landing (the photo settling up from dark, the title rising out of a blur). Changed for
/// the app: a haptic tick per result read under the finger in place of the site's sound, the strip's range bar and
/// status moved into the reading, and the app's own buttons at the foot: Open report and Ask Care+.
struct LabReadView: View {
    var onHome: () -> Void = {}
    var onUpload: () -> Void = {}
    var onOpen: (MedicalDocument) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openCare) private var openCare
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \MedicalDocument.createdAt, order: .reverse) private var allDocuments: [MedicalDocument]

    @State private var markers: [LabRead.Marker] = []
    @State private var tour: [Int] = []
    @State private var reports = 0
    @State private var loaded = false
    @State private var landed = false
    @State private var shown = false
    @State private var motion = LabReadMotion()
    /// Where the finger last put the beam (0 top, 1 bottom): the beam itself with Reduce Motion.
    @State private var target: Double = 0.5
    /// The top of the buttons and the bottom of the words above, on screen: the reading stays between them.
    @State private var buttonsTop: CGFloat = .infinity
    @State private var wordsBottom: CGFloat = 0
    @State private var readingHeight: CGFloat = 180

    // The design's colours.
    static let ink = Color(hex: 0x05080C)
    static let fg = Color(hex: 0xEEF2F6)
    static let dim = Color(red: 222 / 255, green: 230 / 255, blue: 238 / 255).opacity(0.62)
    static let red = Color(hex: 0xFF3347)
    /// The photograph's colours for the bar and the glass.
    static let theme = PhotoTheme(image: "", deep: ink, cream: fg, fallback: [ink])

    /// Where the blood sits in the photograph (image pixels): the website's `TALL`.
    private enum Photo {
        static let w = 1024.0, h = 1536.0, a0 = 652.0, a1 = 1300.0, c = 643.0, t = 130.0
    }

    /// The photograph, read once.
    @MainActor private static let photo: UIImage? = Bundle.main.url(forResource: "lab-tube", withExtension: "webp")
        .flatMap { UIImage(contentsOfFile: $0.path(percentEncoded: false)) }

    /// The blood's track on screen: from `a0` to `a1` down the tube, its centre `c` across, `t` thick.
    private struct Fit {
        let a0: CGFloat, a1: CGFloat, c: CGFloat, t: CGFloat
        /// The photograph's scale and where its top left corner sits.
        let s: CGFloat, ox: CGFloat, oy: CGFloat
        var length: CGFloat { a1 - a0 }
    }

    /// The photograph's scale: under cover-fit, so the tube is a little shorter and its cap clears the words
    /// (7 Dec, asked for). It stands on the bottom edge, or higher when the blood would run under the buttons;
    /// its top and bottom fade into the dark.
    private static let shrink = 0.85

    /// `floor`: the top of the buttons on screen; the blood ends 20 pt above it.
    private static func fit(_ size: CGSize, floor: CGFloat) -> Fit {
        let s = max(size.width / Photo.w, size.height / Photo.h) * shrink
        // Towards the right side (7 Dec, asked for): the scale's ticks end 20 pt from the edge, the photograph
        // still covering the width.
        let ticks = 14 + 24 + 20 + Photo.t * s / 2
        let ox = min(0, max(size.width - Photo.w * s, size.width - ticks - Photo.c * s))
        let oy = min(size.height - Photo.h * s, floor - 20 - Photo.a1 * s)
        return Fit(a0: oy + Photo.a0 * s, a1: oy + Photo.a1 * s, c: ox + Photo.c * s, t: Photo.t * s, s: s, ox: ox, oy: oy)
    }

    var body: some View {
        ZStack {
            GeometryReader { proxy in
                let size = proxy.size
                let fit = Self.fit(size, floor: buttonsTop.isFinite ? buttonsTop : size.height - 150)
                TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion || !shown || markers.count < 2)) { timeline in
                    let p = reduceMotion || markers.count < 2 ? target : motion.advance(to: timeline.date, tour: tour, count: markers.count)
                    stage(p: p, fit: fit, size: size)
                }
                .coordinateSpace(.named(Self.space))
            }
            .ignoresSafeArea()

            words
        }
        .background(Self.ink)
        .environment(\.photoTheme, Self.theme)
        .environment(\.colorScheme, .dark)
        .preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: signature, initial: true) { load() }
        .task {
            // The landing starts once the first frame is up (kn-settle, kn-in).
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(40)) }
            landed = true
        }
        .onAppear { shown = true }
        .onDisappear { shown = false }
    }

    private static let space = "labTube"

    /// What the reading depends on, so it's worked out again only when a report changes.
    private var signature: [String] {
        allDocuments.filter { $0.kind == .labReport }.map {
            "\($0.syncID)|\($0.createdAt.timeIntervalSince1970)|\($0.isProcessing)|\($0.isSomeoneElse)|\($0.duplicateOf)|\($0.countsAnyway)|\($0.resultsJSON)"
        }
    }

    private func load() {
        let next = LabRead.markers(in: allDocuments)
        let first = markers.isEmpty
        markers = next
        tour = LabRead.tour(next)
        reports = LabRead.reportCount(in: allDocuments)
        if first || !loaded {
            let start = tour.first ?? 0
            let p = next.count > 1 ? Double(start) / Double(next.count - 1) : 0.5
            target = p
            motion.reset(to: p)
        }
        loaded = true
    }

    // MARK: The tube

    @ViewBuilder
    private func stage(p: Double, fit: Fit, size: CGSize) -> some View {
        let beam = fit.a0 + CGFloat(p) * fit.length
        let count = markers.count
        let index = count > 1 ? min(count - 1, max(0, Int((p * Double(count - 1)).rounded()))) : 0
        ZStack(alignment: .topLeading) {
            photograph(fit: fit, size: size)
            if loaded { beamView(fit: fit).offset(x: fit.c - fit.t * 0.85, y: beam - 75) }
            shade
            if !markers.isEmpty {
                scale(fit: fit, index: index)
                reading(markers[index], index: index, fit: fit, beam: beam)
            }
            track(fit: fit, size: size, index: index)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        // A tick under the finger, a firmer one on a result outside its range (the site's sound, as a haptic).
        .sensoryFeedback(trigger: index) { _, new in
            guard motion.touchedRecently, markers.indices.contains(new) else { return nil }
            return markers[new].flagged ? .impact(weight: .medium, intensity: 0.7) : .selection
        }
    }

    @ViewBuilder
    private func photograph(fit: Fit, size: CGSize) -> some View {
        // An overlay, so the photograph (wider than the screen) never changes the layer's size: it sits exactly
        // where `fit` put it, under the beam, the ticks and the reading.
        Self.ink
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .topLeading) {
                if let photo = Self.photo {
                    Image(uiImage: photo)
                        .resizable()
                        .frame(width: Photo.w * fit.s, height: Photo.h * fit.s)
                        .mask {
                            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                                   .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                           startPoint: .top, endPoint: .bottom)
                        }
                        .offset(x: fit.ox, y: fit.oy)
                }
            }
        .clipped()
        // kn-settle: the photograph comes up out of the dark.
        .overlay(Self.ink.opacity(landed ? 0 : 0.6))
        .opacity(landed ? 1 : 0)
        .animation(reduceMotion ? nil : .timingCurve(0.2, 0.7, 0.2, 1, duration: 2.2), value: landed)
        .accessibilityHidden(true)
    }

    /// A cold line of light across the tube, screen-blended so the blood glows where it passes.
    private func beamView(fit: Fit) -> some View {
        ZStack {
            EllipticalGradient(
                stops: [
                    .init(color: Color(red: 1, green: 120 / 255, blue: 130 / 255).opacity(0.55), location: 0),
                    .init(color: Color(red: 1, green: 40 / 255, blue: 70 / 255).opacity(0.22), location: 0.45),
                    .init(color: .clear, location: 1),
                ],
                center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5
            )
            Rectangle().fill(Color.white.opacity(0.85)).frame(height: 1)
        }
        .frame(width: fit.t * 1.7, height: 150)
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.22),
                                   .init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .blendMode(.screen)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var shade: some View {
        LinearGradient(stops: [.init(color: Self.ink.opacity(0.55), location: 0), .init(color: Self.ink.opacity(0), location: 0.24),
                               .init(color: Self.ink.opacity(0), location: 0.72), .init(color: Self.ink.opacity(0.7), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// One tick per test beside the tube, the ones outside their range in red; the one being read long and bright.
    private func scale(fit: Fit, index: Int) -> some View {
        let left = fit.c + fit.t * 0.5 + 14
        let count = markers.count
        return ZStack(alignment: .topLeading) {
            ForEach(Array(markers.enumerated()), id: \.element.id) { n, marker in
                let on = n == index
                let y = fit.a0 + (count > 1 ? CGFloat(n) / CGFloat(count - 1) : 0.5) * fit.length
                let width: CGFloat = on ? 24 : marker.flagged ? 13 : 9
                let height: CGFloat = on ? 2 : 1
                Rectangle()
                    .fill(marker.flagged ? Self.red : on ? Color.white : Color(red: 222 / 255, green: 230 / 255, blue: 238 / 255).opacity(0.34))
                    .frame(width: width, height: height)
                    .offset(x: left, y: y - height / 2)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.45), value: index)
        .opacity(landed ? 1 : 0)
        .animation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 1.2).delay(0.4), value: landed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The reading, beside the tube where the beam stands.
    private func reading(_ m: LabRead.Marker, index: Int, fit: Fit, beam: CGFloat) -> some View {
        let margin = ScreenLayout.margin
        let right = fit.c - fit.t * 0.5 - 16
        let width = max(120, right - margin)
        let top = max(wordsBottom + 12, min(beam - 58, buttonsTop - 14 - readingHeight))
        return VStack(alignment: .trailing, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(String(format: "%03d", index + 1)).foregroundStyle(Self.fg)
                Text("/ \(markers.count)")
                Text(m.panel)
                    .font(Typography.eyebrow)
                    .eyebrowStyle()
                    .padding(.leading, 6)
                    .lineLimit(1)
            }
            .font(Typography.caption)
            .foregroundStyle(Self.dim)

            Text(m.test)
                .font(Typography.subtext)
                .foregroundStyle(m.flagged ? Self.red : Self.fg)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .padding(.top, 4)
                .padding(.bottom, 2)

            ZStack(alignment: .trailing) {
                Text(m.number)
                    .font(Typography.numeral(52))
                    .foregroundStyle(Self.fg)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .shadow(color: Self.ink.opacity(0.45), radius: 15, y: 2)
                    .id(index)
                    .transition(AsymmetricTransition(insertion: LabFlip(), removal: IdentityTransition()))
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.35), value: index)

            if !m.unit.isEmpty {
                Text(m.unit)
                    .font(Typography.caption)
                    .foregroundStyle(Self.dim)
                    .padding(.top, 6)
            }

            rangeBar(m, index: index)
                .padding(.top, 14)

            HStack(spacing: 6) {
                Circle()
                    .fill(m.flagged ? Self.red : Self.fg)
                    .frame(width: 7, height: 7)
                    .background(Circle().fill(Self.red.opacity(m.flagged ? 0.18 : 0)).frame(width: 15, height: 15))
                Text(m.status).foregroundStyle(m.flagged ? Self.red : Self.fg)
                Text("·")
                Text(m.rangeLine).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(Typography.caption)
            .foregroundStyle(Self.dim)
            .padding(.top, 10)

            Text(m.note)
                .font(Typography.caption)
                .foregroundStyle(Self.fg)
                .padding(.top, 6)
            Text("\(m.report) · \(m.date.formatted(.dateTime.day().month(.abbreviated).year()))")
                .font(Typography.caption)
                .foregroundStyle(Self.dim)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.top, 3)
        }
        .frame(width: width, alignment: .trailing)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { readingHeight = $0 }
        .offset(x: right - width, y: top)
        .opacity(landed ? 1 : 0)
        .animation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 1.2).delay(0.5), value: landed)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The report's range as a band on a short track, and the result as a knob on it (the site's strip).
    private func rangeBar(_ m: LabRead.Marker, index: Int) -> some View {
        let width: CGFloat = 132
        let light = Color(red: 222 / 255, green: 230 / 255, blue: 238 / 255)
        // The knob stays wholly on the track, at either end too.
        let at = 6 + CGFloat(m.position(m.value)) * (width - 12)
        let from = m.position(m.low ?? m.scale.lowerBound), to = m.position(m.high ?? m.scale.upperBound)
        let tint = m.flagged ? Self.red : Self.fg
        return ZStack(alignment: .leading) {
            Capsule()
                .fill(light.opacity(0.14))
                .frame(width: width, height: 4)
            if m.hasRange {
                Capsule()
                    .fill(light.opacity(0.42))
                    .frame(width: max(4, CGFloat(to - from) * width), height: 4)
                    .offset(x: CGFloat(from) * width)
                    .animation(reduceMotion ? nil : .timingCurve(0.5, 0, 0.2, 1, duration: 0.6), value: index)
            }
            // The result: a small dot of its colour (red out of range, the light in range) with a fine ring of the
            // light and a soft halo of its colour; no dark ring (it read as a black blot on the blue).
            Circle()
                .fill(tint)
                .frame(width: 10, height: 10)
                .overlay(Circle().strokeBorder(Color.white.opacity(m.flagged ? 0.85 : 0), lineWidth: 1.5).frame(width: 13, height: 13))
                .background(Circle().fill(tint.opacity(0.2)).frame(width: 22, height: 22))
                .shadow(color: Self.ink.opacity(0.35), radius: 3, y: 1)
                .frame(width: 22, height: 22)
                .offset(x: at - 11)
                .animation(reduceMotion ? nil : .timingCurve(0.34, 1.5, 0.5, 1, duration: 0.75).delay(0.06), value: index)
        }
        .frame(width: width, height: 22, alignment: .leading)
    }

    /// Where the finger reads: a band across the screen over the tube's length. Also the one accessible element:
    /// swipe up or down to step through the results.
    @ViewBuilder
    private func track(fit: Fit, size: CGSize, index: Int) -> some View {
        if markers.count > 1 {
            let m = markers[index]
            Color.clear
                .frame(width: size.width, height: fit.length + 48)
                .contentShape(Rectangle())
                .offset(y: fit.a0 - 24)
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                        .onChanged { drag in read(at: drag.location.y, fit: fit) }
                )
                .accessibilityElement()
                .accessibilityLabel("Lab results, \(index + 1) of \(markers.count)")
                .accessibilityValue("\(m.test), \(m.number) \(m.unit), \(m.status). \(m.rangeLine). \(m.note). From \(m.report).")
                .accessibilityHint("Swipe up or down to read the next result.")
                .accessibilityAdjustableAction { direction in
                    step(direction == .increment ? 1 : -1, from: index)
                }
        }
    }

    private func read(at y: CGFloat, fit: Fit) {
        var t = Double((y - fit.a0) / max(fit.length, 1))
        t = min(1, max(0, t))
        if reduceMotion { t = (t * Double(markers.count - 1)).rounded() / Double(markers.count - 1) }
        motion.touch(t)
        target = t
    }

    private func step(_ delta: Int, from index: Int) {
        let count = markers.count
        guard count > 1 else { return }
        let n = min(count - 1, max(0, index + delta))
        let t = Double(n) / Double(count - 1)
        motion.touch(t)
        target = t
    }

    // MARK: The words

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            TopBar(onBack: { dismiss() }, onHome: onHome)
            VStack(alignment: .leading, spacing: 0) {
                Text("A full read")
                    .foregroundStyle(Self.fg)
                    .landing(landed, delay: 0, still: reduceMotion)
                Text("of your labs.")
                    .foregroundStyle(Color(red: 222 / 255, green: 230 / 255, blue: 238 / 255).opacity(0.42))
                    .landing(landed, delay: 0.1, still: reduceMotion)
            }
            .font(Typography.title)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, 8)
            .padding(.horizontal, ScreenLayout.margin)

            Text(subline)
                .font(Typography.subtext)
                .foregroundStyle(Self.dim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .padding(.horizontal, ScreenLayout.margin)
                .landing(landed, delay: 0.25, still: reduceMotion)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { wordsBottom = $0 }

            Spacer(minLength: 0)

            buttons
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { buttonsTop = $0 }
                .landing(landed, delay: 0.35, still: reduceMotion)
                .padding(.bottom, 12)
        }
    }

    private var subline: String {
        guard loaded else { return " " }
        if markers.isEmpty {
            return "No results to read yet. Once a lab report's numbers are read, each test stands on this tube."
        }
        let tests = markers.count == 1 ? "1 test" : "\(markers.count) tests"
        let from = reports == 1 ? "1 report" : "\(reports) reports"
        return "\(tests) from \(from), each at its latest result. Drag along the tube to read them one by one."
    }

    /// The app's buttons (`AsyncButton`): Open report the primary (cream, deep words), Ask Care+ the secondary.
    @ViewBuilder
    private var buttons: some View {
        if loaded && markers.isEmpty {
            AsyncButton(label: "Add a lab report", symbol: "arrow.right", tone: Self.fg, stretches: true, instant: true, showsLine: false) {
                onUpload()
            }
            .padding(.horizontal, ScreenLayout.margin)
        } else if loaded {
            // Primary and secondary, as the app's empty states: the cream button the full width, and under it
            // the compact glass one (the photograph's light at 12%, words in the light).
            VStack(spacing: 10) {
                AsyncButton(label: "Open report", symbol: "arrow.right", tone: Self.fg, stretches: true, instant: true, showsLine: false) {
                    openReport()
                }
                AsyncButton(label: "Ask Care+", leadingSymbol: "sparkles", tone: Self.fg.opacity(0.12), ink: Self.fg,
                            stretches: true, instant: true, showsLine: false, compact: true) {
                    if let marker = motionMarker { openCare(.labTrend(marker.trend)) }
                }
            }
            .padding(.horizontal, ScreenLayout.margin)
        }
    }

    /// The result the beam is on right now (it glides on its own, so read it from the motion, not the last drag).
    private var motionMarker: LabRead.Marker? {
        guard !markers.isEmpty else { return nil }
        let count = markers.count
        let p = reduceMotion || count < 2 ? target : motion.p
        return markers[count > 1 ? min(count - 1, max(0, Int((p * Double(count - 1)).rounded()))) : 0]
    }

    private func reportFor(_ marker: LabRead.Marker?) -> MedicalDocument? {
        guard let id = marker?.documentID else { return nil }
        return allDocuments.first { $0.syncID == id }
    }

    private func openReport() {
        if let document = reportFor(motionMarker) { onOpen(document) }
    }
}

/// The beam's motion, worked out frame by frame (the site's `frame()`): eased toward the finger, or touring the
/// results worth a look when left alone. Not observed: the timeline redraws every frame anyway.
@MainActor
final class LabReadMotion {
    private(set) var p: Double = 0.5
    private var target: Double = 0.5
    private var manual: Date = .distantPast
    private var rest: Date = .now
    private var stop = 0
    private var last: Date?

    /// The beam at a place, still; the first rest is longer.
    func reset(to position: Double) {
        p = position
        target = position
        stop = 0
        last = nil
        rest = Date.now.addingTimeInterval(1.8)
    }

    /// The finger put the beam here.
    func touch(_ position: Double) {
        target = position
        manual = .now
    }

    /// Read in the last moment: the haptics follow the finger, not the tour.
    var touchedRecently: Bool { Date.now.timeIntervalSince(manual) < 0.4 }

    func advance(to now: Date, tour: [Int], count: Int) -> Double {
        let dt = min(0.1, max(0, now.timeIntervalSince(last ?? now)))
        last = now
        let human = now.timeIntervalSince(manual) < 2.6
        if !human, tour.count > 1, count > 1, now.timeIntervalSince(rest) > 3.4 {
            stop = (stop + 1) % tour.count
            target = Double(tour[stop]) / Double(count - 1)
            rest = now.addingTimeInterval(1.4) // the glide itself takes about 1.4 s
        }
        // The site's 0.16 and 0.045 a frame, at 60 frames a second whatever the rate.
        let k = human ? 0.16 : 0.045
        p += (target - p) * (1 - pow(1 - k, dt * 60))
        if abs(target - p) < 0.0004 { p = target }
        return p
    }
}

/// kn-flip: the new value comes in from a little below and half seen.
private struct LabFlip: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0.55)
            .offset(y: phase.isIdentity ? 0 : 8)
    }
}

private extension View {
    /// kn-in: up out of a blur.
    func landing(_ landed: Bool, delay: Double, still: Bool) -> some View {
        opacity(landed ? 1 : 0)
            .offset(y: landed ? 0 : 22)
            .blur(radius: landed ? 0 : 6)
            .animation(still ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 1.2).delay(delay), value: landed)
    }
}
