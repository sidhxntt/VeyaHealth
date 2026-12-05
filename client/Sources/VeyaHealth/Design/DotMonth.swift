import SwiftUI

// Construct Design · dot-month, ported to SwiftUI as Veya Health's calendar. Its motion is tuned by hand: leave
// the physics. https://www.tobiadonadon.com/projects/construct/design?block=dot-month
//
// A month you read at a glance: the day huge and heavy, and the month as big round dots (Veya Health writes each
// day's number in its dot). Black is a day that
// has something in it (or the day you've picked), the accent is today (it breathes), grey is any other day,
// a faint ring is a day of another month. Pick a dot: the dots ripple out from it (each 46ms later per cell
// of distance, shrinking to 70% and back over 0.62s) and the figure rolls to that day (the old figure leaves
// upward as the new one rises, 0.56s), the weekday under it in the accent. It's a real calendar: any month.
//
// Veya Health's version: the app's type (`display` black for the figure, `subtext` for the month and year,
// `eyebrow` for the weekday and the week letters), the app's colours passed in, and the month and year
// stepped with small arrows under the year (a picker needs to reach other months; the design shows one).
// Each day's look can be given (Women's Health colours its dots by the cycle); days can be shut (out of a
// picker's range: they show as faint rings). No self-play. Reduced motion: no ripple, roll or breathing.
//
// `DotMonth` is the calendar; `DotDatePicker` picks a date with it (inline); `DotDateField` is a form row
// that opens one. They replace every date picker in the app (not the time pickers).

/// How one day's dot looks.
struct DotLook {
    /// The dot's fill; nil for the design's grey.
    var fill: Color?
    /// A dashed ring in this colour (Women's Health's expected period).
    var dashed: Color?
    /// A small mark under the dot (something logged that day).
    var mark: Color?
    /// The day's number; by default ink on grey, white on a colour, the page's colour on ink.
    var number: Color?

    static let grey = DotLook()
}

struct DotMonth: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    /// Any day of the month shown.
    let month: Date
    /// The picked day (drawn black with a ring), if it's in this month.
    var selected: Date?
    var accent: Color
    var ink: Color = Theme.ink
    /// On a photograph the default ink becomes its light, so the figure, the month, the arrows and the days read on the dark.
    private var inkOn: Color { ink == Theme.ink ? (photoTheme?.cream ?? ink) : ink }
    /// Each day's look; by default the picked day is black and the rest grey.
    var look: ((Date) -> DotLook)? = nil
    /// Days that can be picked; the rest are faint rings.
    var isOpen: (Date) -> Bool = { _ in true }
    let onPick: (Date) -> Void
    /// Step the month (−1, +1), and the year; nil hides the arrows.
    var onMonth: ((Int) -> Void)? = nil
    var onYear: ((Int) -> Void)? = nil
    /// Years the year can be set to straight from its menu (a date of birth is decades back); empty: no menu.
    var years: [Int] = []
    var onSetYear: ((Int) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.self) private var environment
    @State private var rippleAt: Date?
    @State private var rippleFrom = 0
    @State private var breathe = false
    @State private var width: CGFloat = 0
    @State private var natural: CGSize = .zero

    private static let cal = Calendar.current
    private static let dot: CGFloat = 28
    private static let gap: CGFloat = 4
    private static let letters = ["M", "T", "W", "T", "F", "S", "S"]

    // MARK: The month's shape

    private var first: Date { Self.cal.dateInterval(of: .month, for: month)?.start ?? month }
    private var days: Int { Self.cal.range(of: .day, in: .month, for: first)?.count ?? 30 }
    /// Rings leading the month, Monday first.
    private var lead: Int { (Self.cal.component(.weekday, from: first) + 5) % 7 }
    private var cells: Int { Int((Double(lead + days) / 7).rounded(.up)) * 7 }

    private func date(_ day: Int) -> Date { Self.cal.date(byAdding: .day, value: day - 1, to: first) ?? first }

    private var todayDay: Int? {
        Self.cal.isDate(.now, equalTo: first, toGranularity: .month) ? Self.cal.component(.day, from: .now) : nil
    }

    private var selectedDay: Int? {
        guard let selected, Self.cal.isDate(selected, equalTo: first, toGranularity: .month) else { return nil }
        return Self.cal.component(.day, from: selected)
    }

    /// The day the figure shows: the picked one, else today, else the 1st.
    private var shown: Int { selectedDay ?? todayDay ?? 1 }

    var body: some View {
        let fit: CGFloat = width > 0 && natural.width > 0 ? min(1, width / natural.width) : 1
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: max(1, natural.height * fit))
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: .topLeading) {
                content
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { natural = $0 }
                    .scaleEffect(fit, anchor: .topLeading)
            }
            .onAppear {
                guard !reduced else { return }
                withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: false)) { breathe = true }
            }
    }

    private var content: some View {
        HStack(alignment: .bottom, spacing: 26) {
            dateColumn
            grid
        }
        .foregroundStyle(inkOn)
    }

    // MARK: The day, huge

    private var dateColumn: some View {
        let col = (shown + lead - 1) % 7
        let weekday = Self.cal.weekdaySymbols[(col + 1) % 7]
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                roll(shown / 10, slot: 0)
                roll(shown % 10, slot: 1)
            }
            .font(Typography.display)
            .tracking(-3)
            .monospacedDigit()
            .padding(.leading, -4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(weekday) \(shown) \(first.formatted(.dateTime.month(.wide).year()))")
            VStack(alignment: .leading, spacing: 1) {
                Text(first.formatted(.dateTime.month(.wide)).uppercased())
                    .font(Typography.subtext)
                yearLabel
                ZStack(alignment: .leading) {
                    Text(weekday)
                        .font(Typography.eyebrow)
                        .eyebrowStyle()
                        .foregroundStyle(accent)
                        .id(weekday)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity))
                }
                .animation(reduced ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.45), value: weekday)
                .padding(.top, 9)
            }
            .padding(.top, 12)
            if onMonth != nil || onYear != nil { arrows.padding(.top, 12) }
        }
        .frame(width: 128, alignment: .leading)
    }

    /// The year; a menu of years when it can be set straight.
    @ViewBuilder
    private var yearLabel: some View {
        let year = Self.cal.component(.year, from: first)
        let text = Text(first.formatted(.dateTime.year()))
            .font(Typography.subtext)
        if let onSetYear, !years.isEmpty {
            Menu {
                ForEach(years, id: \.self) { y in
                    Button { onSetYear(y) } label: {
                        if y == year { Label(String(y), systemImage: "checkmark") } else { Text(String(y)) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    text
                    Image(systemName: "chevron.up.chevron.down")
                        .font(Typography.caption)
                }
                .opacity(0.6)
                .frame(minHeight: 30, alignment: .leading)
                .contentShape(Rectangle())
            }
            .tint(inkOn)
            .accessibilityLabel("Year \(String(year))")
            .accessibilityHint("Pick a year")
        } else {
            text.opacity(0.5)
        }
    }

    /// One figure of the day: the old one leaves upward (−104%) as the new one rises from below (+104%) into
    /// its place, 0.56s on the design's cubic-bezier(.3, .86, .3, 1); the figure is 0.78em tall and clipped.
    private func roll(_ value: Int, slot: Int) -> some View {
        ZStack {
            Text("\(value)")
                .id("\(slot)-\(value)")
                .transition(reduced ? .identity : .asymmetric(insertion: .offset(y: 72), removal: .offset(y: -72)))
        }
        .frame(height: 69)
        .clipped()
        .animation(reduced ? nil : .timingCurve(0.3, 0.86, 0.3, 1, duration: 0.56), value: value)
    }

    private var arrows: some View {
        HStack(spacing: 6) {
            if let onYear { step("chevron.left.2", "Previous year") { onYear(-1) } }
            if let onMonth {
                step("chevron.left", "Previous month") { onMonth(-1) }
                step("chevron.right", "Next month") { onMonth(1) }
            }
            if let onYear { step("chevron.right.2", "Next year") { onYear(1) } }
        }
    }

    private func step(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.caption)
                .fontWeight(.bold)
                .frame(width: 26, height: 26)
                .background(inkOn.opacity(0.08), in: Circle())
                .frame(width: 30, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(label)
    }

    // MARK: The dots

    private var grid: some View {
        let col = (shown + lead - 1) % 7
        let rows = cells / 7
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: Self.gap) {
                ForEach(0..<7, id: \.self) { i in
                    Text(Self.letters[i])
                        .font(Typography.eyebrow)
                        .frame(width: Self.dot)
                        .opacity(i == col ? 1 : 0.42)
                        .foregroundStyle(i == col ? accent : inkOn)
                        .animation(.easeInOut(duration: 0.3), value: col)
                }
            }
            .accessibilityHidden(true)
            TimelineView(.animation(paused: rippleAt == nil)) { context in
                let t = rippleAt.map { context.date.timeIntervalSince($0) } ?? 10
                VStack(spacing: Self.gap) {
                    ForEach(0..<rows, id: \.self) { r in
                        HStack(spacing: Self.gap) {
                            ForEach(0..<7, id: \.self) { c in
                                cell(r * 7 + c, t: t)
                            }
                        }
                    }
                }
            }
        }
    }

    /// The ripple from a pick: 1 → 0.7 by 34% → 1 over 0.62s, the design's cubic-bezier(.3, 1.3, .5, 1), each
    /// dot 46ms later per cell of distance from the one picked.
    private func ripple(_ i: Int, t: Double) -> CGFloat {
        guard !reduced else { return 1 }
        let dist = hypot(Double(i % 7 - rippleFrom % 7), Double(i / 7 - rippleFrom / 7))
        let p = (t - dist * 0.046) / 0.62
        guard p > 0, p < 1 else { return 1 }
        if p < 0.34 { return 1 - 0.3 * Self.bezier(p / 0.34) }
        return 0.7 + 0.3 * Self.bezier((p - 0.34) / 0.66)
    }

    private static func bezier(_ x: Double) -> Double {
        func at(_ t: Double, _ a: Double, _ b: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
        }
        var lo = 0.0
        var hi = 1.0
        for _ in 0..<18 {
            let mid = (lo + hi) / 2
            if at(mid, 0.3, 0.5) < x { lo = mid } else { hi = mid }
        }
        return at((lo + hi) / 2, 1.3, 1)
    }

    @ViewBuilder
    private func cell(_ i: Int, t: Double) -> some View {
        let day = i - lead + 1
        let scale = ripple(i, t: t)
        if day < 1 || day > days {
            ring.scaleEffect(scale)
        } else {
            let d = date(day)
            let open = isOpen(d)
            if !open {
                shut(look?(d), day: day)
                    .scaleEffect(scale)
                    .accessibilityElement()
                    .accessibilityLabel("\(d.formatted(.dateTime.weekday(.wide).day().month(.wide))), not available")
            } else {
                Button { pick(day, index: i) } label: {
                    dotFace(day: day, date: d)
                        .scaleEffect(scale)
                }
                .buttonStyle(DotPress())
                .accessibilityLabel("\(d.formatted(.dateTime.weekday(.wide).day().month(.wide)))\(day == todayDay ? ", today" : "")")
                .accessibilityAddTraits(day == selectedDay ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    /// A day of another month, or one that can't be picked.
    private var ring: some View {
        Circle()
            .fill(inkOn.opacity(0.03))
            .overlay(Circle().strokeBorder(inkOn.opacity(0.09), lineWidth: 1.5))
            .frame(width: Self.dot, height: Self.dot)
            .accessibilityHidden(true)
    }

    /// A day that can't be picked: a faint ring, or its look faded (a future day can still be expected).
    @ViewBuilder
    private func shut(_ l: DotLook?, day: Int) -> some View {
        ZStack {
            if let l, l.fill != nil || l.dashed != nil {
                Circle().fill((l.fill ?? inkOn.opacity(0.03)).opacity(l.fill == nil ? 1 : 0.45))
                if let dashed = l.dashed {
                    Circle().strokeBorder(dashed, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                }
            } else {
                ring
            }
            numeral(day, inkOn.opacity(0.3))
        }
        .frame(width: Self.dot, height: Self.dot)
    }

    /// The day's number in its dot.
    private func numeral(_ day: Int, _ color: Color) -> some View {
        Text("\(day)")
            .font(Typography.caption)
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }

    /// The colour for a number on the ink: dark when the ink is light (the night), else white.
    private var paper: Color {
        let c = inkOn.resolve(in: environment)
        let light = 0.2126 * c.red + 0.7152 * c.green + 0.0722 * c.blue > 0.4
        return light ? Color(hex: 0x111216) : .white
    }

    private func dotFace(day: Int, date d: Date) -> some View {
        let isToday = day == todayDay
        let isPicked = day == selectedDay
        let l = look?(d) ?? (isPicked ? DotLook(fill: inkOn) : .grey)
        let fill: Color = isToday && l.fill == nil ? accent : (l.fill ?? inkOn.opacity(0.2))
        return ZStack {
            if isToday && !reduced {
                // Today breathes: a ring of its colour swelling out and fading, every 1.3s each way.
                Circle()
                    .fill(accent.opacity(breathe ? 0 : 0.36))
                    .frame(width: Self.dot + (breathe ? 10 : 0), height: Self.dot + (breathe ? 10 : 0))
            }
            Circle().fill(fill)
            if let dashed = l.dashed {
                Circle().strokeBorder(dashed, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            }
            if isPicked {
                Circle()
                    .stroke(inkOn, lineWidth: 1.5)
                    .frame(width: Self.dot + 7, height: Self.dot + 7)
            }
            numeral(day, l.number ?? (l.fill == nil ? (isToday ? (photoTheme?.deep ?? .white) : inkOn) : (l.fill == inkOn ? paper : .white)))
            if let mark = l.mark {
                Circle().fill(mark).frame(width: 4, height: 4).offset(y: Self.dot / 2 + 4)
            }
        }
        .frame(width: Self.dot, height: Self.dot)
        .animation(.easeInOut(duration: 0.45), value: isPicked)
    }

    private func pick(_ day: Int, index: Int) {
        BoardSound.dotTick(today: day == todayDay)
        UISelectionFeedbackGenerator().selectionChanged()
        rippleFrom = index
        rippleAt = .now
        let started = rippleAt
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            if rippleAt == started { rippleAt = nil }
        }
        onPick(date(day))
    }
}

/// Under a finger a dot shrinks to 84% (the design's :active).
private struct DotPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.84 : 1)
            .animation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.3), value: configuration.isPressed)
    }
}

// MARK: - Picking a date

/// A date picked on the dot month, inline: the picked day black and ringed, today in the accent, days outside
/// the range faint rings; the arrows step the month and the year (never past the range).
struct DotDatePicker: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @Binding var selection: Date
    let range: ClosedRange<Date>
    var accent: Color
    var ink: Color = Theme.ink
    /// Whether the selection is drawn (false until someone picks: nothing is picked for them).
    var showsSelection: Bool = true
    var onPick: (Date) -> Void = { _ in }

    @State private var month: Date

    init(selection: Binding<Date>, in range: ClosedRange<Date> = Date.distantPast...Date.distantFuture,
         accent: Color, ink: Color = Theme.ink, showsSelection: Bool = true, onPick: @escaping (Date) -> Void = { _ in }) {
        _selection = selection
        self.range = range
        self.accent = accent
        self.ink = ink
        self.showsSelection = showsSelection
        self.onPick = onPick
        let start = min(max(selection.wrappedValue, range.lowerBound), range.upperBound)
        _month = State(initialValue: Calendar.current.dateInterval(of: .month, for: start)?.start ?? start)
    }

    var body: some View {
        let cal = Calendar.current
        DotMonth(
            month: month,
            selected: showsSelection ? selection : nil,
            accent: accent,
            ink: ink,
            isOpen: { day in
                let start = cal.startOfDay(for: day)
                return start <= range.upperBound && (cal.date(byAdding: .day, value: 1, to: start) ?? start) > range.lowerBound
            },
            onPick: { day in
                // Keep the time of day the old value had (only the date changes).
                let parts = cal.dateComponents([.hour, .minute], from: selection)
                let picked = cal.date(bySettingHour: parts.hour ?? 12, minute: parts.minute ?? 0, second: 0, of: day) ?? day
                selection = min(max(picked, range.lowerBound), range.upperBound)
                onPick(selection)
            },
            onMonth: { step(.month, $0) },
            onYear: { step(.year, $0) },
            years: years,
            onSetYear: { y in
                let cal = Calendar.current
                var parts = cal.dateComponents([.month], from: month)
                parts.year = y
                parts.day = 1
                guard let next = cal.date(from: parts) else { return }
                step(.year, 0, from: next)
            }
        )
    }

    /// The range's years, newest first, kept to about a lifetime either way of now.
    private var years: [Int] {
        let cal = Calendar.current
        let now = cal.component(.year, from: .now)
        let low = max(cal.component(.year, from: range.lowerBound), now - 110)
        let high = min(cal.component(.year, from: range.upperBound), now + 5)
        guard low < high else { return [] }
        return Array((low...high).reversed())
    }

    private func step(_ unit: Calendar.Component, _ by: Int, from start: Date? = nil) {
        let cal = Calendar.current
        guard let next = cal.date(byAdding: unit, value: by, to: start ?? month) else { return }
        let lowMonth = cal.dateInterval(of: .month, for: range.lowerBound)?.start ?? range.lowerBound
        let clamped = min(max(next, lowMonth), range.upperBound)
        withAnimation(.snappy) { month = cal.dateInterval(of: .month, for: clamped)?.start ?? clamped }
    }
}

/// A form row for a date: its name and the date; tap it and the dot month opens under it to pick (it folds
/// away 0.7s after a day is picked, once the ripple has run).
/// The caller gives it its card (glass on a sky, dark glass on the night).
struct DotDateField: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let title: String
    @Binding var selection: Date
    var range: ClosedRange<Date> = Date.distantPast...Date.distantFuture
    var accent: Color
    var ink: Color = Theme.ink
    /// Shown instead of the date until one is set.
    var placeholder: String? = nil
    var onPick: (Date) -> Void = { _ in }

    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.timingCurve(0.3, 1.2, 0.5, 1, duration: 0.45)) { open.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Text(title)
                        .font(Typography.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text(placeholder ?? selection.formatted(.dateTime.day().month(.abbreviated).year()))
                        .font(Typography.subtext)
                        .foregroundStyle(accent)
                        .monospacedDigit()
                    Image(systemName: "chevron.down")
                        .font(Typography.caption)
                        .fontWeight(.bold)
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .opacity(0.5)
                }
                .foregroundStyle(ink == Theme.ink ? (photoTheme?.cream ?? ink) : ink)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(placeholder ?? selection.formatted(date: .long, time: .omitted))
            .accessibilityHint(open ? "Closes the calendar" : "Opens a calendar to pick the date")
            if open {
                DotDatePicker(selection: $selection, in: range, accent: accent, ink: ink, showsSelection: placeholder == nil) { day in
                    onPick(day)
                    // Folds away once the ripple has run.
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(0.7))
                        withAnimation(.timingCurve(0.3, 1.2, 0.5, 1, duration: 0.45)) { open = false }
                    }
                }
                    .padding(.top, 4)
                    .padding(.bottom, 16)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            }
        }
    }
}
