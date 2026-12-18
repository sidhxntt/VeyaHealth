@preconcurrency import CoreMotion
import CoreImage.CIFilterBuiltins
import Inject
import SwiftData
import SwiftUI

// MARK: - Finish

/// The card's material. Saved under `healthCard.finish`.
enum CardFinish: String, CaseIterable, Identifiable {
    case lilac, midnight, aurora, copper
    var id: Self { self }

    var title: String {
        switch self {
        case .lilac: "Lilac"
        case .midnight: "Midnight"
        case .aurora: "Aurora"
        case .copper: "Copper"
        }
    }

    /// Nine mesh points, top-left to bottom-right.
    var mesh: [Color] {
        switch self {
        case .lilac:
            [Color(hex: 0x3B2A8F), Color(hex: 0x6D55C9), Color(hex: 0x9C86F0),
             Color(hex: 0x5A3FB8), Color(hex: 0x8F7CEC), Color(hex: 0xC4B6F6),
             Color(hex: 0x2E2170), Color(hex: 0x6248C4), Color(hex: 0xA792EF)]
        case .midnight:
            [Color(hex: 0x0B1026), Color(hex: 0x1A2350), Color(hex: 0x24306B),
             Color(hex: 0x121A3D), Color(hex: 0x2B2F6E), Color(hex: 0x3B3F8F),
             Color(hex: 0x070B1C), Color(hex: 0x151C45), Color(hex: 0x2A2660)]
        case .aurora:
            [Color(hex: 0x0F4C5C), Color(hex: 0x1F8A8A), Color(hex: 0x6CCB9F),
             Color(hex: 0x24527A), Color(hex: 0x3E7CB1), Color(hex: 0xB38CE8),
             Color(hex: 0x1B2F5E), Color(hex: 0x6D55C9), Color(hex: 0xEC9BC0)]
        case .copper:
            [Color(hex: 0x5A2A12), Color(hex: 0x9A4E22), Color(hex: 0xDFA25E),
             Color(hex: 0x6E3418), Color(hex: 0xB45E22), Color(hex: 0xE9B884),
             Color(hex: 0x3E1D0C), Color(hex: 0x8A4520), Color(hex: 0xC9814A)]
        }
    }

    /// Text and line work on the card.
    var ink: Color { .white }
    var glow: Color {
        switch self {
        case .lilac: Color(hex: 0x8F7CEC)
        case .midnight: Color(hex: 0x3B3F8F)
        case .aurora: Color(hex: 0x3E7CB1)
        case .copper: Color(hex: 0xDFA25E)
        }
    }
}

// MARK: - Motion

/// The phone's tilt, relative to how it was held when the card opened.
@MainActor @Observable
final class CardMotion {
    private(set) var roll: Double = 0
    private(set) var pitch: Double = 0
    private(set) var isAvailable = false

    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var baseline: (roll: Double, pitch: Double)?

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        isAvailable = true
        baseline = nil
        manager.deviceMotionUpdateInterval = 1 / 60
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let attitude = motion?.attitude else { return }
            let roll = attitude.roll, pitch = attitude.pitch
            MainActor.assumeIsolated { self?.update(roll: roll, pitch: pitch) }
        }
    }

    func stop() {
        manager.stopDeviceMotionUpdates()
    }

    private func update(roll: Double, pitch: Double) {
        if baseline == nil { baseline = (roll, pitch) }
        guard let baseline else { return }
        // Ease towards the new reading so the card glides rather than jitters.
        self.roll += ((roll - baseline.roll) - self.roll) * 0.18
        self.pitch += ((pitch - baseline.pitch) - self.pitch) * 0.18
    }
}

// MARK: - Screen

/// The Health Card: an interactive 3D card with who you are on the front and
/// what someone needs in an emergency on the back. Drag or tilt the phone to
/// turn it (the holographic foil, the light and the memoji move with it), tap to
/// flip, pick a finish, share the front. See DESIGN.md › Health Card.
struct HealthCardView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.userGender) private var gender
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]
    @Query(sort: \Medication.createdAt) private var medications: [Medication]
    @AppStorage("healthCard.finish") private var finishRaw = CardFinish.lilac.rawValue
    private let profileWatch = ProfileWatch()

    @State private var motion = CardMotion()
    @State private var drag: CGSize = .zero
    @State private var dragging = false
    @State private var flipAngle: Double = 0
    @State private var flips = 0
    @State private var arrived = false
    @State private var shareImage: Image?
    @State private var shine: CGFloat = -1

    private var finish: CardFinish { CardFinish(rawValue: finishRaw) ?? .lilac }
    private var showingBack: Bool { Int((flipAngle / 180).rounded()) % 2 != 0 }

    var body: some View {
        let _ = profileWatch.stamp
        let info = CardInfo(person: .current, profile: CrossProfile.build(notes: notes, documents: documents), medications: medications).withQR()

        GeometryReader { geo in
            let width = min(geo.size.width - 64, 330)
            let size = CGSize(width: width, height: width * 1.52)

            VStack(spacing: 0) {
                topBar

                Spacer(minLength: 12)

                CardStage(
                    info: info,
                    finish: finish,
                    gender: gender,
                    size: size,
                    motion: motion,
                    flipAngle: flipAngle,
                    shine: shine,
                    arrived: arrived,
                    showingBack: showingBack,
                    drag: $drag,
                    dragging: $dragging,
                    onFlip: { flip(direction: $0) }
                )
                .frame(width: geo.size.width, height: size.height + 60)

                Spacer(minLength: 12)

                controls(info: info, size: size)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
            }
        }
        .background { if photoTheme == nil { CardBackdrop(finish: finish, motion: motion) } }
        // On a photograph, the photograph seen from inside.
        .adaptiveGround(.clear)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .sensoryFeedback(.impact(weight: .medium), trigger: flips)
        .sensoryFeedback(.selection, trigger: finishRaw)
        .onAppear {
            if !reduceMotion { motion.start() }
            withAnimation(.spring(duration: 0.9, bounce: 0.35).delay(0.1)) { arrived = true }
            sweep(after: 700)
        }
        .onDisappear { motion.stop() }
        .task(id: "\(finishRaw)-\(info.name)-\(info.score)-\(gender.rawValue)") { renderShareImage(info) }
        .enableInjection()
    }

    // MARK: Pieces

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Spacer()
            VStack(spacing: 2) {
                Text("Health Card")
                    .font(Typography.button)
                Text(showingBack ? "Emergency side" : "Front")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .contentTransition(.opacity)
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .padding(.horizontal, ScreenLayout.margin - 12)
    }

    /// A band of light across the card.
    private func sweep(after delay: Int) {
        shine = -1
        guard !reduceMotion else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(delay))
            withAnimation(.easeInOut(duration: 1.2)) { shine = 1.4 }
        }
    }

    private func flip(direction: Double = 1) {
        flips += 1
        withAnimation(.spring(duration: 0.8, bounce: 0.25)) { flipAngle += 180 * direction }
    }

    // MARK: Controls

    private func controls(info: CardInfo, size: CGSize) -> some View {
        VStack(spacing: 18) {
            Text(motion.isAvailable ? "Tilt your phone or drag the card · Tap to flip" : "Drag the card to turn it · Tap to flip")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 14) {
                ForEach(CardFinish.allCases) { option in
                    let isOn = option == finish
                    Button {
                        withAnimation(.easeInOut(duration: 0.5)) { finishRaw = option.rawValue }
                        sweep(after: 150)
                    } label: {
                        VStack(spacing: 6) {
                            MeshGradient(width: 3, height: 3, points: CardFace.meshPoints(0), colors: option.mesh)
                                .frame(width: 44, height: 44)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                                .padding(3)
                                .overlay(Circle().strokeBorder(isOn ? (photoTheme?.cream ?? Theme.ink) : .clear, lineWidth: 2))
                                .scaleEffect(isOn ? 1.06 : 1)
                            Text(option.title)
                                .font(Typography.caption)
                                .foregroundStyle(isOn ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.soft ?? Theme.subtle))
                        }
                    }
                    .buttonStyle(CardButtonStyle())
                    .accessibilityLabel("\(option.title) finish")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }

            HStack(spacing: 10) {
                AsyncButton(
                    label: showingBack ? "Front" : "Emergency side",
                    leadingSymbol: "arrow.triangle.2.circlepath",
                    // On a photograph: the photograph's glass with words in its light (it was a pale grey pill).
                    tone: photoTheme.map { $0.cream.opacity(0.12) } ?? .white.opacity(0.8),
                    ink: (photoTheme?.cream ?? Theme.ink),
                    stretches: true,
                    instant: true,
                    showsLine: false,
                    compact: true
                ) {
                    flip()
                }

                if let shareImage {
                    ShareLink(item: shareImage, preview: SharePreview("\(info.name)'s Health Card", image: shareImage)) {
                        // One line, never squeezed to its icon: the two pills share the row, each at least as
                        // wide as its words.
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.deep ?? .white))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 18)
                            .frame(maxWidth: .infinity)
                            // The same 40pt pill as the async button beside it (Share is a ShareLink).
                            .frame(height: 40)
                            .background((photoTheme?.cream ?? Theme.ink), in: Capsule())
                    }
                    .buttonStyle(CardButtonStyle())
                }
            }
        }
    }

    /// The front, flat and still, as an image for Share.
    private func renderShareImage(_ info: CardInfo) {
        let front = CardFace(info: info, finish: finish, gender: gender, light: CGPoint(x: -0.3, y: -0.4), shine: 2)
            .frame(width: 330, height: 330 * 1.52)
            .padding(24)
            .background(Color(hex: 0xF3EFFB))
        let renderer = ImageRenderer(content: front)
        renderer.scale = 3
        if let image = renderer.uiImage { shareImage = Image(uiImage: image) }
    }
}

// MARK: - Stage

/// The card in space: reads the phone's tilt every frame (kept out of the
/// screen's body so the Health Profile isn't rebuilt 60 times a second).
private struct CardStage: View {
    let info: CardInfo
    let finish: CardFinish
    let gender: Gender
    let size: CGSize
    let motion: CardMotion
    let flipAngle: Double
    let shine: CGFloat
    let arrived: Bool
    let showingBack: Bool
    @Binding var drag: CGSize
    @Binding var dragging: Bool
    let onFlip: (Double) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: dragging || motion.isAvailable || reduceMotion)) { timeline in
            stage(tilt: tilt(at: timeline.date))
        }
    }

    /// Degrees around x and y: the drag, the phone's tilt, or a slow sway when
    /// there's neither (the simulator).
    private func tilt(at date: Date) -> (x: Double, y: Double) {
        if dragging || drag != .zero {
            return (max(-24, min(24, -drag.height / 6)), max(-28, min(28, drag.width / 5)))
        }
        if motion.isAvailable {
            return (max(-20, min(20, -motion.pitch * 40)), max(-24, min(24, motion.roll * 45)))
        }
        if reduceMotion { return (0, 0) }
        let t = date.timeIntervalSinceReferenceDate
        return (sin(t * 0.9) * 4, sin(t * 0.6) * 7)
    }

    private func stage(tilt: (x: Double, y: Double)) -> some View {
        // Where the light falls, from -1 to 1 on each axis.
        let light = CGPoint(x: tilt.y / 28, y: -tilt.x / 24)

        return ZStack {
            // Shadow on the floor, sliding away from the light.
            Ellipse()
                .fill(finish.mesh[7].opacity(0.45))
                .frame(width: size.width * 0.82, height: 34)
                .blur(radius: 22)
                .offset(x: -light.x * 26, y: size.height / 2 + 18)
                .scaleEffect(arrived ? 1 : 0.4)

            CardFace(info: info, finish: finish, gender: gender, light: light, shine: shine)
                .frame(width: size.width, height: size.height)
                .modifier(CardFlip(angle: flipAngle, back: AnyView(
                    CardBack(info: info, finish: finish, light: light)
                        .frame(width: size.width, height: size.height)
                )))
                .rotation3DEffect(.degrees(tilt.x), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
                .rotation3DEffect(.degrees(tilt.y), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                .scaleEffect(dragging ? 1.03 : 1)
                .rotation3DEffect(.degrees(arrived ? 0 : -70), axis: (x: 0.2, y: 1, z: 0), perspective: 0.5)
                .offset(y: arrived ? 0 : 80)
                .opacity(arrived ? 1 : 0)
                .gesture(dragGesture)
                .onTapGesture { onFlip(1) }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(showingBack ? info.backLabel : info.frontLabel)
                .accessibilityHint("Double-tap to flip the card")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onFlip(1) }
        }
        .animation(.spring(duration: 0.5, bounce: 0.3), value: dragging)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                if !dragging { dragging = true }
                drag = value.translation
            }
            .onEnded { value in
                dragging = false
                // A hard sideways flick flips the card.
                if abs(value.predictedEndTranslation.width) > 260, abs(value.translation.width) > 60 {
                    onFlip(value.translation.width > 0 ? 1 : -1)
                }
                withAnimation(.spring(duration: 0.7, bounce: 0.45)) { drag = .zero }
            }
    }
}

/// A soft sky with the finish's colour glowing behind the card, drifting with the tilt.
private struct CardBackdrop: View {
    let finish: CardFinish
    let motion: CardMotion

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: 0xEDE8FB), Color(hex: 0xF6F2FA)], startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(finish.glow.opacity(0.45))
                .frame(width: 360, height: 360)
                .blur(radius: 90)
                .offset(x: CGFloat(motion.roll) * 60, y: -40)
            Circle()
                .fill(Theme.Card.labs.opacity(0.25))
                .frame(width: 240, height: 240)
                .blur(radius: 80)
                .offset(x: 120, y: 260)
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.6), value: finish)
    }
}

// MARK: - Flip

/// Turns the card around y, showing the back once it's past 90°. Animatable, so
/// the faces swap exactly at the edge, mid-spring.
private struct CardFlip: ViewModifier, Animatable {
    var angle: Double
    let back: AnyView

    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        let turned = (angle.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        let showsBack = turned > 90 && turned < 270
        return ZStack {
            content.opacity(showsBack ? 0 : 1)
            back
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                .opacity(showsBack ? 1 : 0)
        }
        .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
    }
}

// MARK: - What's on it

/// Everything the card shows, from the profile, the Health Profile and the medicines list.
struct CardInfo {
    let name: String
    let age: Int?
    let sex: BiologicalSex?
    let bloodGroup: String?
    let heightCm: Int?
    let weightKg: Double?
    let score: Int
    let band: String
    let conditions: [String]
    let allergies: [String]
    /// Whether each was ever answered: an unanswered list is "not recorded", never "none".
    let conditionsAnswered: Bool
    let allergiesAnswered: Bool
    let medicines: [String]
    let emergency: (name: String?, phone: String?)
    let doctor: (name: String?, phone: String?)
    let number: String
    let since: String
    /// Pregnancy week or last period, and contraception, when Women's Health is on.
    let womens: String?
    /// The latest blood pressure (with the 14-day average), when Men's Health is on.
    let mens: String?
    /// Made once, not every frame.
    let qr: UIImage?

    @MainActor
    init(person: UserProfile, profile: CrossProfile, medications: [Medication]) {
        let d = person.details
        name = person.name.trimmingCharacters(in: .whitespaces).isEmpty ? "Your name" : person.name
        age = person.age
        sex = d.sex
        bloodGroup = person.bloodGroup
        heightCm = person.heightCm
        weightKg = person.weightKg
        score = profile.score
        band = profile.band
        conditions = (d.conditions ?? []).map(\.title).sorted() + (d.otherConditions ?? [])
        allergies = (d.medicineAllergies ?? []) + (d.otherAllergies ?? [])
        conditionsAnswered = d.conditions != nil || !(d.otherConditions ?? []).isEmpty
        allergiesAnswered = d.medicineAllergies != nil || d.otherAllergies != nil
        medicines = medications
            .filter(\.isActive)
            .map { "\($0.name) \($0.doseText)" }
        emergency = (d.emergencyName, d.emergencyPhone)
        doctor = (d.doctorName, d.doctorPhone)
        // A steady card number from the name and birthday.
        var hash: UInt64 = 5381
        for byte in "\(person.name)\(person.birthday.map { Day.key(of: $0).timeIntervalSince1970 } ?? 0)".utf8 { hash = (hash &* 33) &+ UInt64(byte) }
        let digits = String(format: "%012llu", hash % 1_000_000_000_000)
        number = stride(from: 0, to: 12, by: 4).map { start in
            let lower = digits.index(digits.startIndex, offsetBy: start)
            return String(digits[lower..<digits.index(lower, offsetBy: 4)])
        }.joined(separator: " ")
        since = Date.now.formatted(.dateTime.month(.abbreviated).year())
        var womensParts: [String] = []
        if person.womensHealthEnabled {
            if person.isPregnant, let due = d.dueDate, let progress = PregnancyGuide.progress(due: due) {
                womensParts.append("Pregnant, \(progress.week) weeks (due \(due.formatted(.dateTime.day().month(.abbreviated).year())))")
            } else if person.isPostpartum, let weeks = person.weeksPostpartum {
                womensParts.append("Gave birth \(weeks) weeks ago")
            } else if person.stage?.tracksCycle ?? true, let last = CycleCache.summary.starts.last {
                womensParts.append("Last period \(last.formatted(.dateTime.day().month(.abbreviated)))")
            }
            if let contraception = d.contraception, contraception != .nothing { womensParts.append(contraception.title) }
        }
        womens = womensParts.isEmpty ? nil : womensParts.joined(separator: " · ")
        if person.mensHealthEnabled, let latest = MensCache.summary.latest {
            mens = "Blood pressure \(latest.systolic)/\(latest.diastolic) (\(latest.day.formatted(.dateTime.day().month(.abbreviated))))" + (MensCache.summary.average.map { " · 14-day average \($0.systolic)/\($0.diastolic)" } ?? "")
        } else {
            mens = nil
        }
        qr = nil
    }

    private init(_ other: CardInfo, qr: UIImage?) {
        name = other.name; age = other.age; sex = other.sex; bloodGroup = other.bloodGroup
        heightCm = other.heightCm; weightKg = other.weightKg; score = other.score; band = other.band
        conditions = other.conditions; allergies = other.allergies; medicines = other.medicines
        conditionsAnswered = other.conditionsAnswered; allergiesAnswered = other.allergiesAnswered
        emergency = other.emergency; doctor = other.doctor; number = other.number; since = other.since
        womens = other.womens
        mens = other.mens
        self.qr = qr
    }

    /// The same, with its QR code drawn.
    func withQR() -> CardInfo { CardInfo(self, qr: QRCode.image(emergencyText)) }

    var facts: String {
        [age.map { "\($0) yrs" }, sex.flatMap { $0 == .unsaid ? nil : $0.title }, heightCm.map { "\($0) cm" }, weightKg.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) kg" }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// Plain text for the QR code on the back.
    var emergencyText: String {
        var lines = ["VEYA HEALTH CARD", "Name: \(name)"]
        if let age { lines.append("Age: \(age)") }
        if let bloodGroup { lines.append("Blood group: \(bloodGroup)") }
        lines.append("Allergies: \(allergies.isEmpty ? (allergiesAnswered ? "none known" : "not recorded") : allergies.joined(separator: ", "))")
        lines.append("Conditions: \(conditions.isEmpty ? (conditionsAnswered ? "none known" : "not recorded") : conditions.joined(separator: ", "))")
        if !medicines.isEmpty { lines.append("Medicines: \(medicines.joined(separator: ", "))") }
        if let womens { lines.append("Women's health: \(womens)") }
        if let mens { lines.append("Men's health: \(mens)") }
        if let name = emergency.name { lines.append("Emergency contact: \(name)\(emergency.phone.map { " \($0)" } ?? "")") }
        if let name = doctor.name { lines.append("Doctor: \(name)\(doctor.phone.map { " \($0)" } ?? "")") }
        return lines.joined(separator: "\n")
    }

    var frontLabel: String { "Health Card for \(name). \(facts). Blood group \(bloodGroup ?? "not set"). Health score \(score), \(band)." }
    var backLabel: String { "Emergency side. " + emergencyText.replacingOccurrences(of: "\n", with: ". ") }
}

// MARK: - Front

private struct CardFace: View {
    let info: CardInfo
    let finish: CardFinish
    let gender: Gender
    /// Where the light is, -1...1 on each axis.
    let light: CGPoint
    /// The one-off sweep of light across the card, -1 (off left) to 1.4 (gone).
    let shine: CGFloat

    static func meshPoints(_ drift: Float) -> [SIMD2<Float>] {
        [
            [0, 0], [0.5, 0], [1, 0],
            [0, 0.5], [0.5 + drift, 0.5 - drift], [1, 0.5],
            [0, 1], [0.5, 1], [1, 1],
        ]
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        ZStack {
            CardMaterial(finish: finish, light: light, shine: shine)

            VStack(alignment: .leading, spacing: 0) {
                // Wordmark and contactless.
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Veya Health")
                            .font(Typography.drawn(20, .bold))
                        Text("HEALTH CARD")
                            .font(Typography.eyebrow)
                            .tracking(2.4)
                            .opacity(0.7)
                    }
                    Spacer()
                    Image(systemName: "wave.3.right")
                        .font(.system(size: 20, weight: .semibold))
                        .opacity(0.8)
                }

                // Chip and the score.
                HStack(alignment: .center) {
                    CardChip()
                        .frame(width: 48, height: 36)
                    Spacer()
                    ZStack {
                        Circle().stroke(.white.opacity(0.18), lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: CGFloat(info.score) / 100)
                            .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: -2) {
                            Text("\(info.score)")
                                .font(Typography.numeral(22))
                            Text("score")
                                .font(Typography.drawn(9, .semibold))
                                .opacity(0.7)
                        }
                    }
                    .frame(width: 58, height: 58)
                }
                .padding(.top, 22)

                Spacer(minLength: 8)

                // The memoji floats above the card, moving against the light.
                HStack {
                    Spacer()
                    ZStack {
                        Circle()
                            .fill(.white.opacity(0.16))
                            .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.5))
                        UserAvatar(size: 118)
                            .offset(x: -light.x * 7, y: -light.y * 6)
                    }
                    .frame(width: 136, height: 136)
                    .offset(x: light.x * 8, y: light.y * 6)
                    Spacer()
                }

                Spacer(minLength: 8)

                Text(info.name)
                    .font(Typography.drawn(30, .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .fixedSize(horizontal: false, vertical: true)
                if !info.facts.isEmpty {
                    Text(info.facts)
                        .font(Typography.subtext)
                        .opacity(0.8)
                        .padding(.top, 2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Blood group, allergies and conditions at a glance.
                HStack(spacing: 8) {
                    pill("drop.fill", info.bloodGroup ?? "Blood —")
                    pill("allergens", info.allergies.isEmpty ? (info.allergiesAnswered ? "No allergies" : "Allergies not set") : "\(info.allergies.count) allerg\(info.allergies.count == 1 ? "y" : "ies")")
                    pill("cross.case.fill", info.conditions.isEmpty ? (info.conditionsAnswered ? "None" : "Not set") : "\(info.conditions.count)")
                }
                .padding(.top, 14)

                HStack(alignment: .lastTextBaseline) {
                    Text(info.number)
                        .font(Typography.drawn(15, .medium))
                        .opacity(0.85)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("SINCE")
                            .font(Typography.drawn(8, .bold))
                            .tracking(1.5)
                            .opacity(0.6)
                        Text(info.since)
                            .font(Typography.drawn(13, .semibold))
                    }
                }
                .padding(.top, 14)
            }
            .foregroundStyle(finish.ink)
            .padding(24)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.08), .white.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1.5))
        .compositingGroup()
        .shadow(color: finish.mesh[6].opacity(0.45), radius: 28, x: -light.x * 14, y: 22 - light.y * 8)
    }

    private func pill(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
            Text(text)
                .font(Typography.drawn(13, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(.white.opacity(0.18), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
    }
}

/// The card stock: a mesh gradient in the finish, fine guilloché lines, a
/// holographic foil that shifts with the tilt, a moving highlight and a sweep
/// of light when the card arrives or changes finish.
private struct CardMaterial: View {
    let finish: CardFinish
    let light: CGPoint
    let shine: CGFloat

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                MeshGradient(width: 3, height: 3, points: CardFace.meshPoints(Float(light.x) * 0.12), colors: finish.mesh)

                // Guilloché: fine waves like a banknote.
                Canvas { context, canvas in
                    for line in 0..<26 {
                        var path = Path()
                        let base = canvas.height * CGFloat(line) / 25
                        path.move(to: CGPoint(x: 0, y: base))
                        for x in stride(from: 0, through: canvas.width, by: 6) {
                            let y = base + sin(x / 34 + CGFloat(line) * 0.55) * 9 + cos(x / 71 + CGFloat(line)) * 5
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                        context.stroke(path, with: .color(.white.opacity(0.07)), lineWidth: 0.8)
                    }
                }

                // Holographic foil.
                AngularGradient(
                    colors: [Color(hex: 0xFF8AD8), Color(hex: 0x8AD8FF), Color(hex: 0x9CFFB5), Color(hex: 0xFFF08A), Color(hex: 0xC59BFF), Color(hex: 0xFF8AD8)],
                    center: UnitPoint(x: 0.5 + light.x * 0.6, y: 0.5 + light.y * 0.6),
                    angle: .degrees(light.x * 90 + light.y * 40)
                )
                .blendMode(.overlay)
                .opacity(0.22 + 0.25 * min(1, abs(light.x) + abs(light.y)))

                // Highlight where the light falls.
                RadialGradient(
                    colors: [.white.opacity(0.55), .white.opacity(0)],
                    center: UnitPoint(x: 0.5 - light.x * 0.7, y: 0.35 - light.y * 0.6),
                    startRadius: 0,
                    endRadius: size.width * 0.75
                )
                .blendMode(.softLight)

                // The sweep.
                LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: size.width * 0.45)
                    .rotationEffect(.degrees(18))
                    .offset(x: shine * size.width)
                    .blendMode(.plusLighter)
                    .opacity(shine > 1.3 || shine < -0.9 ? 0 : 0.8)
            }
            .frame(width: size.width, height: size.height)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A contact chip, in brushed gold.
private struct CardChip: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(hex: 0xF4DDA0), Color(hex: 0xC9A04E), Color(hex: 0xF0D58C)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Canvas { context, size in
                var path = Path()
                path.move(to: CGPoint(x: size.width * 0.33, y: 0))
                path.addLine(to: CGPoint(x: size.width * 0.33, y: size.height))
                path.move(to: CGPoint(x: size.width * 0.67, y: 0))
                path.addLine(to: CGPoint(x: size.width * 0.67, y: size.height))
                path.move(to: CGPoint(x: 0, y: size.height * 0.5))
                path.addLine(to: CGPoint(x: size.width * 0.33, y: size.height * 0.5))
                path.move(to: CGPoint(x: size.width * 0.67, y: size.height * 0.5))
                path.addLine(to: CGPoint(x: size.width, y: size.height * 0.5))
                path.addRoundedRect(in: CGRect(x: size.width * 0.33, y: size.height * 0.25, width: size.width * 0.34, height: size.height * 0.5), cornerSize: CGSize(width: 4, height: 4))
                context.stroke(path, with: .color(Color(hex: 0x8A6A26).opacity(0.6)), lineWidth: 1)
            }
            shape.strokeBorder(Color(hex: 0x8A6A26).opacity(0.4), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Back

/// The emergency side: a stripe, then what a first responder needs (blood
/// group, allergies, conditions, medicines, who to call) and a QR code with all
/// of it as plain text.
private struct CardBack: View {
    let info: CardInfo
    let finish: CardFinish
    let light: CGPoint

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 30, style: .continuous)
        ZStack(alignment: .top) {
            CardMaterial(finish: finish, light: CGPoint(x: -light.x, y: light.y), shine: 2)
            Rectangle()
                .fill(.black.opacity(0.75))
                .frame(height: 44)
                .padding(.top, 26)

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("IN AN EMERGENCY")
                            .font(Typography.eyebrow)
                            .tracking(2)
                            .opacity(0.75)
                        Text(info.name)
                            .font(Typography.drawn(20, .bold))
                            .lineLimit(2)
                            .minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 8)
                    VStack(spacing: 0) {
                        Text(info.bloodGroup ?? "—")
                            .font(Typography.drawn(30, .bold))
                        Text("BLOOD")
                            .font(Typography.drawn(8, .bold))
                            .tracking(1.5)
                            .opacity(0.7)
                    }
                    .frame(minWidth: 64, minHeight: 64)
                    .background(Color(hex: 0xEC5B5B), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .padding(.top, 90)

                VStack(alignment: .leading, spacing: 10) {
                    row("allergens", "Allergies", info.allergies.isEmpty ? (info.allergiesAnswered ? "None known" : "Not recorded") : info.allergies.joined(separator: ", "), alert: !info.allergies.isEmpty)
                    row("cross.case.fill", "Conditions", info.conditions.isEmpty ? (info.conditionsAnswered ? "None known" : "Not recorded") : info.conditions.joined(separator: ", "))
                    if let womens = info.womens {
                        row("figure.stand.dress", "Women's health", womens, alert: info.womens?.hasPrefix("Pregnant") == true)
                    }
                    if let mens = info.mens {
                        row("figure.stand", "Men's health", mens, alert: MensCache.summary.latest.map { $0.systolic >= 140 || $0.diastolic >= 90 } ?? false)
                    }
                    row("pills.fill", "Medicines", info.medicines.isEmpty ? "None" : info.medicines.prefix(4).joined(separator: ", ") + (info.medicines.count > 4 ? " +\(info.medicines.count - 4) more" : ""), lines: 5)
                    row("phone.fill", "Call", [info.emergency.name.map { "\($0) \(info.emergency.phone ?? "")" }, info.doctor.name.map { "Dr \($0) \(info.doctor.phone ?? "")" }].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? "Add a contact in Edit profile")
                }
                .padding(.top, 16)

                Spacer(minLength: 10)

                HStack(alignment: .bottom, spacing: 12) {
                    Text("Scan for this card as text. General information, not medical advice.")
                        .font(Typography.drawn(10, .medium))
                        .opacity(0.7)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if let qr = info.qr {
                        Image(uiImage: qr)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 78, height: 78)
                            .padding(6)
                            .background(.white, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .accessibilityHidden(true)
                    }
                }
            }
            .foregroundStyle(finish.ink)
            .padding(.horizontal, 22)
            .padding(.bottom, 22)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.6), .white.opacity(0.08), .white.opacity(0.3)], startPoint: .topTrailing, endPoint: .bottomLeading), lineWidth: 1.5))
        .compositingGroup()
        .shadow(color: finish.mesh[6].opacity(0.45), radius: 28, x: light.x * 14, y: 22 - light.y * 8)
    }

    private func row(_ symbol: String, _ title: String, _ value: String, alert: Bool = false, lines: Int = 2) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .frame(width: 26, height: 26)
                .background(alert ? Color(hex: 0xEC5B5B) : .white.opacity(0.18), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title.uppercased())
                    .font(Typography.drawn(9, .bold))
                    .tracking(1.2)
                    .opacity(0.65)
                Text(value)
                    .font(Typography.drawn(14, .semibold))
                    .lineLimit(lines)
                    .minimumScaleFactor(lines > 2 ? 0.7 : 0.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// A QR code for a string, as crisp pixels (scale it with `.interpolation(.none)`).
enum QRCode {
    static func image(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
