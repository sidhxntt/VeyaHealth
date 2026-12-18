import SwiftUI

/// The digital twin, full screen: the Health Profile's connections shown where they are in the body. A figure made
/// of dots (the user's own, his or hers) on its own dark ground, edge to edge, each organ and joint lit in the colour
/// of what's connected to it: orange with something to watch, green when its connections help, purple for context
/// only, faint with nothing connected. Over the bottom: the row of parts, and above it the picked part's
/// connections, which open the same detail as on the overview. It says nothing of its own about an organ: every
/// colour and count comes from `CrossProfile`'s connections, placed by `TwinMap`. See DESIGN.md › Digital twin.
struct DigitalTwinView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let profile: CrossProfile
    let documents: [MedicalDocument]
    /// Opens a connection's detail.
    var onOpen: (CrossInsight) -> Void = { _ in }

    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @State private var picked: TwinPart?
    @State private var motion = TwinMotion()
    /// How tall the picked part's rows are, so its card is exactly as tall as what's in it.
    @State private var rowsHeight: CGFloat = 0

    /// The twin's ground: near-black with a little blue.
    static let ground = Color(red: 0.02, green: 0.024, blue: 0.04)
    /// The twin's own colours for a screen that isn't on a photograph: its ground and a cool white light, so the
    /// words and rows over it read as they do on a photograph.
    static let theme = PhotoTheme(image: "", deep: ground, cream: Color(red: 0.93, green: 0.94, blue: 0.97), fallback: [ground])

    /// His or her figure: sex at birth from Edit profile when it's given, otherwise the memoji's.
    private var figure: Gender {
        switch UserProfile.current.details.sex {
        case .male: .male
        case .female: .female
        default: Gender(rawValue: genderRaw) ?? .male
        }
    }

    var body: some View {
        let figure = self.figure
        let theme = photoTheme ?? Self.theme
        let readings = TwinMap.readings(insights: profile.insights, documents: documents, figure: figure)
        let shown = picked.flatMap { part in readings.first { $0.part == part } }

        ZStack(alignment: .bottom) {
            // Smaller and higher than on a panel, so its feet stand clear of what's over the bottom, and higher still
            // while a part's connections are up, so the part stays in view above them.
            TwinStage(figure: figure, colors: colors(readings), picked: $picked, motion: motion, parts: readings.map(\.part),
                      fill: 0.62, lift: shown == nil ? 0.15 : 0.32)
                .overlay { if let shown, shown.part != .body { TwinLabel(reading: shown, motion: motion) } }
                .background(Self.ground)
                .ignoresSafeArea()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Your body as a figure of dots, turning slowly. The parts your records connect to are lit.")
                .accessibilityHint("Use the list of parts below to pick one.")

            VStack(alignment: .leading, spacing: 12) {
                if let shown {
                    // It rises a little and fades in, and sinks and fades out, on a soft spring.
                    connections(shown, theme: theme)
                        .transition(.opacity.combined(with: .offset(y: 28)).combined(with: .scale(scale: 0.97, anchor: .bottom)))
                } else {
                    hint(theme: theme)
                        .transition(.opacity)
                }
                partList(readings, theme: theme)
            }
            .padding(.bottom, 10)
            .padding(.top, 56)
            // The ground rises behind the words and the row, so they read: the figure fades out under them and
            // never shows through the text.
            .background {
                LinearGradient(stops: [
                    .init(color: Self.ground.opacity(0), location: 0),
                    .init(color: Self.ground.opacity(0.9), location: 0.24),
                    .init(color: Self.ground, location: 0.4),
                ], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
            }
            .animation(.spring(duration: 0.5, bounce: 0.1), value: picked)
            .animation(.spring(duration: 0.4, bounce: 0.05), value: rowsHeight)
        }
        .environment(\.photoTheme, theme)
        .onChange(of: figure) { picked = nil }
    }

    /// Each part's colour on the dark ground, and how strongly it shows: full with connections, faint with none.
    private func colors(_ readings: [TwinReading]) -> [Int: SIMD4<Float>] {
        var out: [Int: SIMD4<Float>] = [:]
        for reading in readings {
            let lit = Self.light(reading.tone)
            if reading.part == .body {
                // The skin stays its own pale blue, leaning towards the whole body's colour when something's connected there.
                let skin = SIMD3<Float>(0.765, 0.792, 0.886)
                let mixed = reading.tone == .none ? skin : skin * 0.55 + lit * 0.45
                out[0] = SIMD4(mixed.x, mixed.y, mixed.z, 1)
            } else {
                out[reading.part.rawValue] = SIMD4(lit.x, lit.y, lit.z, reading.tone == .none ? 0.42 : 1)
            }
        }
        return out
    }

    /// The effect colours (`EffectStyle`: green, orange, purple) lifted towards white so they carry on the dark ground.
    private static func light(_ tone: TwinReading.Tone) -> SIMD3<Float> {
        switch tone {
        case .helping: SIMD3(0.42, 0.82, 0.55)
        case .watch: SIMD3(0.96, 0.58, 0.40)
        case .context: SIMD3(0.67, 0.61, 0.96)
        case .none: SIMD3(0.50, 0.53, 0.63)
        }
    }

    fileprivate static func color(_ tone: TwinReading.Tone) -> Color {
        let lit = light(tone)
        return Color(red: Double(lit.x), green: Double(lit.y), blue: Double(lit.z))
    }

    // MARK: Over the bottom

    /// With nothing picked: what to do, the colours, and what the twin is not.
    private func hint(theme: PhotoTheme) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(profile.insights.isEmpty
                 ? "Nothing is connected yet. Add lab reports, prescriptions or symptom notes and the parts they're about light up here."
                 : "Tap a part of the body to see what your records connect to it.")
                .font(Typography.subtext)
                .foregroundStyle(theme.cream)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                key("To watch", .watch, theme: theme)
                key("Helping", .helping, theme: theme)
                key("Context", .context, theme: theme)
            }
            Text("It shows where your Health Profile's connections are in the body. It doesn't diagnose anything.")
                .font(Typography.caption)
                .foregroundStyle(theme.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, ScreenLayout.margin)
        .allowsHitTesting(false)
    }

    private func key(_ title: String, _ tone: TwinReading.Tone, theme: PhotoTheme) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Self.color(tone)).frame(width: 7, height: 7)
            Text(title)
                .font(Typography.caption)
                .foregroundStyle(theme.soft)
        }
    }

    private func partList(_ readings: [TwinReading], theme: PhotoTheme) -> some View {
        // Parts with something connected first, then the rest, each in the body's order.
        let ordered = readings.filter { !$0.insights.isEmpty } + readings.filter(\.insights.isEmpty)
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(ordered) { reading in
                    let on = picked == reading.part
                    Button {
                        picked = on ? nil : reading.part
                    } label: {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(Self.color(reading.tone))
                                .frame(width: 8, height: 8)
                            Text(reading.part.title)
                                .font(Typography.caption)
                            if !reading.insights.isEmpty {
                                Text("\(reading.insights.count)")
                                    .font(Typography.caption)
                                    .foregroundStyle(on ? theme.deep.opacity(0.7) : theme.soft)
                            }
                        }
                        .foregroundStyle(on ? theme.deep : theme.cream)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                        .background(on ? theme.cream : theme.cream.opacity(0.1), in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.cream.opacity(on ? 0 : 0.14), lineWidth: 1))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(reading.part.title), \(reading.summary)")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, ScreenLayout.margin)
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: picked)
    }

    /// The picked part's connections on a dark glass card: its name, the count, the rows and a close button. The
    /// card is as tall as its rows; with more than about three they scroll.
    private func connections(_ reading: TwinReading, theme: PhotoTheme) -> some View {
        let rows = VStack(spacing: 8) {
            ForEach(reading.insights) { insight in
                Button { onOpen(insight) } label: {
                    ConnectionLinkRow(insight: insight, showsSources: true)
                }
                .buttonStyle(.plain)
            }
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(reading.part.title)
                        .font(Typography.cardTitle)
                        .foregroundStyle(theme.cream)
                    Text(reading.summary)
                        .font(Typography.caption)
                        .foregroundStyle(reading.tone == .none ? theme.soft : Self.color(reading.tone))
                }
                Spacer(minLength: 0)
                Button { picked = nil } label: {
                    Image(systemName: "xmark")
                        .font(Typography.caption)
                        .foregroundStyle(theme.cream)
                        .frame(width: 32, height: 32)
                        .background(theme.cream.opacity(0.12), in: Circle())
                        .frame(width: 44, height: 44, alignment: .topTrailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close \(reading.part.title)")
            }
            if reading.insights.isEmpty {
                Text("Nothing in your records connects here yet.")
                    .font(Typography.subtext)
                    .foregroundStyle(theme.soft)
            } else {
                // Exactly as tall as its rows (one row, a short card), up to about three; past that they scroll.
                ScrollView {
                    rows.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowsHeight = $0 }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(max(rowsHeight, 44), 210))
                if reading.sampleOnly {
                    Text("These use sample sleep, steps or heart rate, so they don't move your score.")
                        .font(Typography.caption)
                        .foregroundStyle(theme.soft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.07, green: 0.08, blue: 0.12).opacity(0.9), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .padding(.horizontal, ScreenLayout.margin)
    }
}

/// The picked part's label, pinned beside it on the figure and following it as the figure turns: a ring on the part,
/// and a dark capsule with its name and what's connected ("Liver", "1 to watch"). It's its own view so only it is
/// redrawn as the pin moves.
private struct TwinLabel: View {
    let reading: TwinReading
    let motion: TwinMotion

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Color.clear
                if let pin = motion.pin {
                    let tint = tint
                    let stage = proxy.size
                    let right = pin.x < stage.width * 0.56
                    let gap = max(22, motion.pinRadius * 0.9)
                    Circle()
                        .strokeBorder(tint, lineWidth: 1.5)
                        .frame(width: 12, height: 12)
                        .alignmentGuide(.leading) { _ in 6 - pin.x }
                        .alignmentGuide(.top) { _ in 6 - pin.y }
                    HStack(spacing: 9) {
                        Circle().fill(tint).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(reading.part.title)
                                .font(Typography.subtext)
                                .foregroundStyle(.white)
                            Text(reading.summary)
                                .font(Typography.caption)
                                .foregroundStyle(.white.opacity(0.62))
                        }
                    }
                    .padding(.leading, 11)
                    .padding(.trailing, 14)
                    .padding(.vertical, 8)
                    .background(Color(red: 0.09, green: 0.10, blue: 0.14).opacity(0.86), in: Capsule())
                    .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
                    .fixedSize()
                    // Beside the part, on whichever side has room, kept inside the panel.
                    .alignmentGuide(.leading) { size in
                        -min(max(right ? pin.x + gap : pin.x - gap - size.width, 8), max(8, stage.width - size.width - 8))
                    }
                    .alignmentGuide(.top) { size in
                        -min(max(pin.y - size.height / 2, 8), max(8, stage.height - size.height - 8))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var tint: Color { DigitalTwinView.color(reading.tone) }
}
