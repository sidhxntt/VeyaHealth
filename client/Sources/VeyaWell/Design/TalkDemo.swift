import SwiftUI

// Construct Design · talk-box's demo, ported to SwiftUI. Its timing is tuned by hand: leave it.

/// What the talk box plays by itself, about the person's own health: a request types onto the screen (the grill runs as a meter while it
/// "hears" it), the send key goes down, and the screen answers by assembling a tiny app in six strokes
/// (a list, a ring, a split, a calendar), ticks its own boxes, then clears for the next one. The requests
/// and their apps come from `asks` (Care+ builds them from the records), or `starter` until there are any.
/// type (46 ms a letter) → 0.62 s → send (0.38 s) → build (1.65 s) → show (2.1 s) → clear (0.44 s).
@MainActor @Observable
final class TalkDemo {
    enum Phase { case type, send, build, show, clear }
    enum Kind { case list, ring, split, month }

    /// A line of a tiny app: a list item, a row of a split, a record source.
    struct Row {
        var label: String
        var value = ""
        /// How full its bar is (the split).
        var fraction = 1.0
        var color: Color?
        /// Ticks itself once the app is shown.
        var ticked = false
        /// Struck through, with `note` at its end (the list's last line in the reference).
        var struck = false
        var note = ""
    }

    /// A request and the tiny app it gets back, made from the person's own records (see `CareChatView`).
    struct Ask {
        let say: String
        let kind: Kind
        var title = ""
        var sub = ""
        var rows: [Row] = []
        /// The ring: the big number, the line under it, how many of 8 segments are lit, the button.
        var big = ""
        var unit = ""
        var filled = 0
        var action = ""
        /// The calendar: which of its 28 cells (four weeks from a Monday) are marked.
        var marks: [Int] = []
        var foot = ""
        var footSub = ""
    }

    /// Until there are records: what Care+ can use once there are.
    nonisolated static let starter: [Ask] = [
        Ask(say: "What can Care+ help me with?", kind: .list, title: "Your Health Profile", sub: "Start with one of these", rows: [
            Row(label: "Write a symptom note"),
            Row(label: "Scan a lab report"),
            Row(label: "Add a medicine"),
            Row(label: "Connect Apple Health"),
        ]),
    ]

    /// The requests it plays, in turn.
    var asks: [Ask] = TalkDemo.starter

    var idx = 0
    var phase: Phase = .type
    var typed = 0
    /// Bumped as each app is shown: the grill sends a ring.
    var shown = 0

    var ask: Ask { asks.isEmpty ? Self.starter[0] : asks[idx % asks.count] }
    /// Typing a spoken request: the grill is a meter and the white key is down.
    var hearing: Bool { phase == .type && typed < ask.say.count }
    var label: String {
        switch phase {
        case .type: hearing ? "Listening" : "Tap to type"
        case .send, .build: "Building"
        case .show: "Built in 4 seconds"
        case .clear: "Tap to type"
        }
    }

    /// Plays until the task is cancelled; starts each time on a fresh request.
    func play() async {
        typed = 0
        phase = .type
        while !Task.isCancelled {
            let full = ask.say.count
            while typed < full {
                guard await wait(46) else { return }
                typed += 1
            }
            guard await wait(620) else { return }
            phase = .send
            guard await wait(380) else { return }
            phase = .build
            guard await wait(1650) else { return }
            shown += 1
            phase = .show
            guard await wait(2100) else { return }
            phase = .clear
            guard await wait(440) else { return }
            idx += 1
            typed = 0
            phase = .type
        }
    }

    /// Back to a clean screen for when it next plays.
    func stop() {
        if phase != .type || typed > 0 { idx += 1 }
        typed = 0
        phase = .type
    }

    private func wait(_ ms: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(ms))
        return !Task.isCancelled
    }
}

/// The demo on the talk box's screen: the request typing in, then the app it gets back.
struct TalkDemoScreen: View {
    let demo: TalkDemo
    let tone: Color

    var body: some View {
        ZStack {
            say
                .padding(.horizontal, 22)
            TalkMiniApp(ask: demo.ask, phase: demo.phase, tone: tone)
                .id(demo.idx)
                .frame(width: 264, height: 232)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example: \(demo.ask.say)")
    }

    /// The request, typing in with a caret in the body's colour (it blinks unless it's being heard).
    private var say: some View {
        let words = demo.ask.say
        let shown = min(demo.typed, words.count)
        let away = demo.phase != .type
        return TimelineView(.periodic(from: .now, by: 0.5)) { timeline in
            let blink = Int(timeline.date.timeIntervalSinceReferenceDate * 2).isMultiple(of: 2)
            let caret = demo.hearing || blink
            (Text(String(words.prefix(shown)))
                + Text("\u{258F}").foregroundStyle(caret ? tone : .clear)
                + Text(String(words.dropFirst(shown))).foregroundStyle(.clear))
                .font(Typography.cardTitle)
                .kerning(-0.6)
                .foregroundStyle(TalkInk.mid)
                .multilineTextAlignment(.center)
                .lineSpacing(1)
                .fixedSize(horizontal: false, vertical: true)
        }
        .animation(away ? .easeIn(duration: 0.26) : .easeInOut(duration: 0.3)) { $0.opacity(away ? 0 : 1) }
        .animation(away ? .timingCurve(0.5, 0, 0.8, 0.4, duration: 0.34) : .timingCurve(0.3, 1.3, 0.5, 1, duration: 0.5)) {
            $0.scaleEffect(away ? 0.94 : 1).offset(y: away ? -16 : 0)
        }
    }
}

/// The reference's screen colours.
enum TalkInk {
    static let ink = Theme.ink
    static let mid = Color(hex: 0x8A8580)
    static let soft = Color(hex: 0xD6D0C8)
    static let off = Color(hex: 0xE4DFD8)
    static let line = Theme.ink.opacity(0.1)
    static let box = Color(hex: 0xCFC8BF)
    static let struck = Color(hex: 0xA9A39C)
    static let tag = Color(hex: 0xA09A93)
}

/// One of the four tiny apps, drawn in a 264 × 232 box. Six groups come in one after another while it
/// builds (210 ms apart, rising 9pt on an overshooting curve), and a few marks tick themselves once it's
/// shown (380 ms apart).
private struct TalkMiniApp: View {
    let ask: TalkDemo.Ask
    let phase: TalkDemo.Phase
    let tone: Color

    private var built: Bool { phase == .build || phase == .show }
    private var shown: Bool { phase == .show }
    private typealias K = TalkInk

    var body: some View {
        let clearing = phase == .clear
        Group {
            switch ask.kind {
            case .list: list
            case .ring: ring
            case .split: split
            case .month: month
            }
        }
        .frame(width: 264, height: 232)
        .animation(.easeInOut(duration: 0.3)) { $0.opacity(clearing ? 0 : 1) }
        .animation(.easeInOut(duration: 0.4)) { $0.offset(y: clearing ? -10 : 0) }
    }

    // MARK: The four apps

    private var list: some View {
        let rows = Array(ask.rows.prefix(4))
        let ticked = rows.indices.filter { rows[$0].ticked }
        return ZStack {
            group(0) {
                RoundedRectangle(cornerRadius: 15, style: .continuous).fill(.white).frame(width: 264, height: 46).position(x: 132, y: 23)
                Circle().fill(tone).frame(width: 18, height: 18).position(x: 24, y: 23)
                lead(Text(ask.title).font(Typography.subtext).foregroundStyle(K.ink), x: 44, y: 15, width: 210)
                lead(Text(ask.sub).font(Typography.caption).foregroundStyle(K.mid), x: 44, y: 32, width: 210)
            }
            ForEach(rows.indices, id: \.self) { n in
                let y = 73 + 42 * CGFloat(n)
                let row = rows[n]
                group(Double(n + 1)) {
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(.white)
                        .overlay(RoundedRectangle(cornerRadius: 7.5, style: .continuous).strokeBorder(K.box, lineWidth: 1.5))
                        .frame(width: 22, height: 22).position(x: 14, y: y)
                    lead(Text(row.label).font(Typography.subtext).fontWeight(.medium)
                        .foregroundStyle(row.struck ? K.struck : K.ink)
                        .strikethrough(row.struck, color: K.struck), x: 38, y: y, width: row.note.isEmpty ? 222 : 150)
                    if !row.note.isEmpty {
                        trail(Text(row.note.uppercased()).font(Typography.eyebrow).kerning(0.7).foregroundStyle(K.tag), right: 264, y: y)
                    }
                }
            }
            ForEach(Array(ticked.enumerated()), id: \.offset) { j, n in
                tick(Double(j), x: 14, y: 73 + 42 * CGFloat(n)) {
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(tone)
                        .overlay(Image(systemName: "checkmark").font(Typography.caption).fontWeight(.heavy).foregroundStyle(.white))
                        .frame(width: 22, height: 22)
                }
            }
            group(5) { Rectangle().fill(K.line).frame(width: 264, height: 1).position(x: 132, y: 228.5) }
        }
    }

    private var ring: some View {
        let filled = max(0, min(8, ask.filled))
        let d = 2 * 0.21 + 0.12
        return ZStack {
            group(0) { mid(Text(ask.title).font(Typography.subtext).foregroundStyle(K.ink), x: 132, y: 8) }
            group(1) { Circle().stroke(K.off, lineWidth: 13).frame(width: 116, height: 116).position(x: 132, y: 92) }
            Circle()
                .trim(from: 0, to: built ? CGFloat(filled) / 8 : 0)
                .stroke(tone, style: StrokeStyle(lineWidth: 13, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 116, height: 116)
                .opacity(built ? 1 : 0)
                .animation(built ? .timingCurve(0.3, 0.9, 0.3, 1, duration: 0.9).delay(d) : nil, value: built)
                .position(x: 132, y: 92)
            group(3) {
                // Inside the ring (about 100pt across): the number, then its line, both kept to 84pt.
                Text(ask.big).font(Typography.numeral(40)).foregroundStyle(K.ink)
                    .lineLimit(1).minimumScaleFactor(0.6).frame(width: 84).position(x: 132, y: 84)
                Text(ask.unit).font(Typography.caption).foregroundStyle(K.mid)
                    .lineLimit(1).minimumScaleFactor(0.8).frame(width: 84).position(x: 132, y: 113)
            }
            group(4) {
                ForEach(0..<8, id: \.self) { n in
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(n < filled - 1 ? tone : K.off)
                        .frame(width: 18, height: 24).position(x: 41 + 26 * CGFloat(n), y: 178)
                }
            }
            if filled > 0 {
                tick(1, x: 41 + 26 * CGFloat(filled - 1), y: 178) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tone).frame(width: 18, height: 24)
                }
            }
            if !ask.action.isEmpty {
                group(5) {
                    Capsule().fill(K.ink).frame(width: 150, height: 30).position(x: 132, y: 217)
                    mid(Text(ask.action).font(Typography.caption).fontWeight(.semibold).foregroundStyle(.white), x: 132, y: 217)
                }
            }
        }
    }

    private var split: some View {
        let rows = Array(ask.rows.prefix(4))
        let dots: [Color] = [K.ink, K.mid, K.soft, tone]
        return ZStack {
            group(0) {
                lead(Text(ask.title).font(Typography.subtext).foregroundStyle(K.ink), x: 0, y: 9, width: 190)
                trail(Text(ask.sub).font(Typography.subtext).foregroundStyle(K.ink), right: 264, y: 9)
                Rectangle().fill(K.line).frame(width: 264, height: 1).position(x: 132, y: 26.5)
            }
            ForEach(rows.indices, id: \.self) { n in
                let y = 58 + 47 * CGFloat(n)
                let row = rows[n]
                let dot = row.color ?? dots[n % dots.count]
                group(Double(n + 1)) {
                    Circle().fill(dot).frame(width: 30, height: 30).position(x: 16, y: y)
                    mid(Text(String(row.label.prefix(1))).font(Typography.caption).fontWeight(.bold).foregroundStyle(.white), x: 16, y: y)
                    lead(Text(row.label).font(Typography.subtext).fontWeight(.medium).foregroundStyle(K.ink), x: 42, y: y - 9, width: 170)
                    Capsule().fill(K.off).frame(width: 150, height: 6).position(x: 117, y: y + 8)
                    trail(Text(row.value).font(Typography.subtext).fontWeight(.medium).foregroundStyle(K.ink), right: 264, y: y)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { j, row in
                let delay = Double(j) * 0.38 + 0.32
                let width = 150 * max(0.04, min(1, row.fraction))
                Capsule().fill(row.color ?? (j == rows.count - 1 ? tone : K.ink))
                    .frame(width: width, height: 6)
                    .animation(shown ? .timingCurve(0.3, 1, 0.4, 1, duration: 0.6).delay(delay) : .easeInOut(duration: 0.12)) {
                        $0.scaleEffect(x: shown ? 1 : 0.001, y: 1, anchor: .leading)
                    }
                    .position(x: 42 + width / 2, y: 58 + 47 * CGFloat(j) + 8)
            }
            group(5) { Rectangle().fill(K.line).frame(width: 264, height: 1).position(x: 132, y: 228.5) }
        }
    }

    private var month: some View {
        let days = ["M", "T", "W", "T", "F", "S", "S"]
        let marks = ask.marks.filter { (0..<28).contains($0) }
        // The reference staggers its 8 marks 0.45 apart; more marks share the same time.
        let step = marks.count > 8 ? 0.45 * 8 / Double(marks.count) : 0.45
        return ZStack {
            group(0) {
                lead(Text(ask.title).font(Typography.subtext).foregroundStyle(K.ink), x: 4, y: 9, width: 150)
                trail(Text(ask.sub).font(Typography.caption).foregroundStyle(K.mid), right: 260, y: 9)
                ForEach(0..<7, id: \.self) { c in
                    mid(Text(days[c]).font(Typography.eyebrow).foregroundStyle(K.tag), x: 18 + 38 * CGFloat(c), y: 32)
                }
            }
            ForEach(0..<4, id: \.self) { r in
                group(Double(r + 1)) {
                    ForEach(0..<7, id: \.self) { c in
                        RoundedRectangle(cornerRadius: 9, style: .continuous).fill(K.off)
                            .frame(width: 28, height: 28).position(x: 18 + 38 * CGFloat(c), y: 60 + 34 * CGFloat(r))
                    }
                }
            }
            ForEach(Array(marks.enumerated()), id: \.offset) { j, d in
                tick(Double(j) * step, x: 18 + 38 * CGFloat(d % 7), y: 60 + 34 * CGFloat(d / 7)) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(tone)
                        .overlay(Circle().fill(.white).frame(width: 6.4, height: 6.4))
                        .frame(width: 28, height: 28)
                }
            }
            group(5) {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white).frame(width: 264, height: 38).position(x: 132, y: 211)
                Circle().fill(tone).frame(width: 10, height: 10).position(x: 20, y: 211)
                lead(Text(ask.foot).font(Typography.subtext).foregroundStyle(K.ink), x: 34, y: 211, width: 140)
                trail(Text(ask.footSub).font(Typography.caption).foregroundStyle(K.mid), right: 250, y: 211)
            }
        }
    }

    // MARK: Building blocks

    /// A group that comes in while it builds: opacity .3 s, a 9pt rise over .55 s, 210 ms apart.
    private func group<C: View>(_ i: Double, @ViewBuilder _ content: () -> C) -> some View {
        let on = built
        let d = i * 0.21 + 0.12
        return ZStack { content() }
            .frame(width: 264, height: 232)
            .animation(on ? .easeInOut(duration: 0.3).delay(d) : .easeInOut(duration: 0.16)) { $0.opacity(on ? 1 : 0) }
            .animation(on ? .timingCurve(0.3, 1.45, 0.5, 1, duration: 0.55).delay(d) : .easeInOut(duration: 0.16)) {
                $0.offset(y: on ? 0 : 9)
            }
    }

    /// A mark that ticks itself once the app is shown: it pops from 40% on a springy curve, 380 ms apart.
    private func tick<C: View>(_ j: Double, x: CGFloat, y: CGFloat, @ViewBuilder _ mark: () -> C) -> some View {
        let on = shown
        let d = j * 0.38 + 0.32
        return mark()
            .animation(on ? .easeInOut(duration: 0.16).delay(d) : .easeInOut(duration: 0.12)) { $0.opacity(on ? 1 : 0) }
            .animation(on ? .timingCurve(0.3, 1.6, 0.5, 1, duration: 0.42).delay(d) : .easeInOut(duration: 0.12)) {
                $0.scaleEffect(on ? 1 : 0.4)
            }
            .position(x: x, y: y)
    }

    private func lead<V: View>(_ v: V, x: CGFloat, y: CGFloat, width: CGFloat) -> some View {
        v.lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: width, alignment: .leading)
            .position(x: x + width / 2, y: y)
    }

    private func trail<V: View>(_ v: V, right: CGFloat, y: CGFloat, width: CGFloat = 90) -> some View {
        v.lineLimit(1).minimumScaleFactor(0.7)
            .frame(width: width, alignment: .trailing)
            .position(x: right - width / 2, y: y)
    }

    private func mid<V: View>(_ v: V, x: CGFloat, y: CGFloat, width: CGFloat = 240) -> some View {
        v.lineLimit(1).minimumScaleFactor(0.7).frame(width: width).position(x: x, y: y)
    }
}
