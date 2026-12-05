import SwiftUI
import UIKit

// Construct Design · brasa, made Veya Health's as the diet plan chooser. Its motion is tuned by hand: leave the
// physics. https://www.tobiadonadon.com/projects/construct/design?block=brasa
//
// The design's one-brand shop becomes "Diet plans": the whole screen is a studio in the plan's colour (the My
// Fitness colours), the plan's plate stands big on its floor with its reflection, steam and a light passing
// over it, and behind it the day's calories, as tall as the plate.
//
//   swipe the plate   the next plan turns in from the side with momentum (250pt apart, stiffness 210,
//                     damping 21) and the room changes colour with it; or tap a dot. Left alone for six
//                     seconds the plate leans towards the next plan.
//   drag the ruler    the app's own ruler (`ValueRuler`), in calories: the plate grows on a spring, the
//                     numeral and the protein roll.
//   Choose this plan  a small plate arcs up into the plan button, its mark pops and the sheet rises: the diet
//                     (from the profile), meals a day, and Hold to start.
//
// Veya Health's version: the app's type (`numeral`, `heading`, `subtext`, `caption`, `button`) and colours, its
// back arrow, the app's ruler instead of the design's tape, the system sheet, no wordmark or prices. Reduced
// motion: no steam, no passing light, things change without springs. See DESIGN.md › My Fitness › Diet plans.

struct DietPlansView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    /// A plan was started (or the plan button was tapped with one running): open Today's plan.
    var onOpenPlan: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage(DietSettings.key) private var planJSON = ""
    @AppStorage(DietDayState.key) private var dayJSON = ""

    @State private var kinds: [DietPlanKind] = DietPlanKind.allCases
    @State private var goal: FitnessGoal = .keepFit
    @State private var turn: Double = 0
    @State private var dragStart: Double?
    @State private var target = 2000
    @State private var calories = 2000
    @State private var diet: Diet = .vegetarian
    @State private var meals = 5
    @State private var sheet = false
    @State private var flying = false
    @State private var flyX: CGFloat = 0
    @State private var flyY: CGFloat = 0
    @State private var flyScale: CGFloat = 0.9
    @State private var badge = 0
    @State private var nudge = 0
    @State private var lastTouch = Date.now
    @State private var ready = false

    private var index: Int { min(kinds.count - 1, max(0, Int(turn.rounded()))) }
    private var kind: DietPlanKind { kinds[index] }
    private var settings: DietSettings { DietSettings(kind: kind, calories: calories, meals: meals, diet: diet, started: .now) }
    private var range: ClosedRange<Double> { Double(max(1200, target - 700))...Double(min(4200, target + 700)) }
    private var hasPlan: Bool { DietSettings.load(planJSON) != nil }
    /// The plate grows with the calories (0.9 to 1.12).
    private var grow: Double { 0.9 + 0.22 * (Double(calories) - range.lowerBound) / max(1, range.upperBound - range.lowerBound) }

    var body: some View {
        let totals = DietPlanner.totals(settings)
        GeometryReader { geo in
            ZStack {
                ForEach(Array(kinds.enumerated()), id: \.element) { i, k in
                    DietRoom(kind: k)
                        .opacity(max(0, 1 - abs(Double(i) - turn)))
                }
                .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 0) {
                    header
                    stage
                    swatches
                        .padding(.top, 2)
                    info(totals)
                        .padding(.top, 6)
                    Text(kind.line)
                        .font(Typography.subtext)
                        .opacity(0.78)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                        .id(kind)
                        .transition(.opacity)
                    if let caution = kind.caution(for: UserProfile.current) {
                        Label(caution, systemImage: "exclamationmark.circle.fill")
                            .font(Typography.caption)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 6)
                            .id("caution-\(kind.rawValue)")
                            .transition(.opacity)
                    }
                    Spacer(minLength: 10)
                    ruler(totals)
                    chooseButton
                        .padding(.top, 14)
                        .padding(.bottom, 8)
                }
                .padding(.horizontal, ScreenLayout.margin)
                .foregroundStyle(.white)

                if flying {
                    Image(kind.art)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 130)
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 6)
                        .scaleEffect(flyScale)
                        .rotationEffect(.degrees(flyScale < 0.5 ? 24 : 0))
                        .offset(y: flyY)
                        .offset(x: flyX)
                        .position(x: geo.size.width / 2, y: 250)
                        .allowsHitTesting(false)
                }
            }
            .onAppear { flyEnd = CGPoint(x: geo.size.width - ScreenLayout.margin - 22 - geo.size.width / 2, y: 22 - 250) }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: index)
        .onChange(of: index) { _, _ in BoardSound.play(.tapeTick) }
        .onAppear(perform: setUp)
        .task(id: sheet) { await hint() }
        .sheet(isPresented: $sheet) {
            DietPlanSheet(kind: kind, calories: calories, diet: $diet, meals: $meals, onStart: start)
                .presentationDetents([.height(500)])
                .photoSheet(photoTheme)
                .presentationCornerRadius(40)
        }
    }

    @State private var flyEnd: CGPoint = .zero

    // MARK: Parts

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "arrow.left")
                    .font(Typography.button)
                    .frame(width: 44, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back")
            Spacer()
            Eyebrow("Diet plans", color: .white.opacity(0.85))
            Spacer()
            Button {
                if hasPlan { onOpenPlan() } else { withAnimation(.default) { nudge += 1 } }
            } label: {
                Image(systemName: "menucard")
                    .font(Typography.button)
                    .frame(width: 44, height: 44)
                    .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.18)), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 0.5))
                    .overlay(alignment: .topTrailing) {
                        if hasPlan {
                            Image(systemName: "checkmark")
                                .font(Typography.eyebrow)
                                .fontWeight(.heavy)
                                .foregroundStyle(kind.tint.base)
                                .frame(width: 18, height: 18)
                                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white), in: Circle())
                                .offset(x: 3, y: -3)
                                .id(badge)
                                .transition(.scale(scale: 0.1).combined(with: .opacity))
                        }
                    }
                    .modifier(Shake(amount: CGFloat(nudge)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(hasPlan ? "Today's plan" : "Today's plan (choose a plan first)")
        }
    }

    private var stage: some View {
        ZStack {
            Text(calories.formatted())
                .font(Typography.numeral(72))
                .scaleEffect(2.1)
                .opacity(0.13)
                .lineLimit(1)
                .contentTransition(.numericText(value: Double(calories)))
                .offset(y: -78)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            ForEach(Array(kinds.enumerated()), id: \.element) { i, k in
                let d = Double(i) - turn
                let a = min(1.4, abs(d))
                if a <= 1.35 {
                    DietPlateStage(kind: k, live: a < 0.5 && !reduced, grow: grow, width: 270)
                        .scaleEffect(1 - min(1, a) * 0.3, anchor: UnitPoint(x: 0.5, y: 0.9))
                        .rotationEffect(.degrees(d * 5), anchor: UnitPoint(x: 0.5, y: 0.9))
                        .offset(x: d * 250, y: a * 14)
                        .zIndex(a < 0.5 ? 2 : 1)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 320)
        .contentShape(Rectangle())
        .gesture(drag)
        .accessibilityElement()
        .accessibilityLabel("Plan: \(kind.title)")
        .accessibilityHint("Swipe left or right to see the other plans")
        .accessibilityAdjustableAction { go(index + ($0 == .increment ? 1 : -1)) }
    }

    private var swatches: some View {
        HStack(spacing: 2) {
            ForEach(kinds) { k in
                Button { go(kinds.firstIndex(of: k) ?? 0) } label: {
                    Circle()
                        .fill(k.tint.light)
                        .overlay(Circle().strokeBorder(.white.opacity(0.55), lineWidth: 1.5))
                        .frame(width: 18, height: 18)
                        .padding(3)
                        .overlay(Circle().strokeBorder(.white, lineWidth: k == kind ? 1.5 : 0))
                        .scaleEffect(k == kind ? 1.08 : 1)
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(k.title)
                .accessibilityAddTraits(k == kind ? .isSelected : [])
            }
            Text(kind.title)
                .font(Typography.subtext)
                .padding(.leading, 8)
                .id(kind)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity))
            Spacer()
        }
        .padding(.leading, -6)
        .animation(reduced ? nil : .spring(response: 0.4, dampingFraction: 0.62), value: kind)
    }

    private func info(_ totals: Nutrients) -> some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text(kind.goal == goal ? "For you · \(goal.title)" : "Made for · \(kind.goal.title)")
                    .font(Typography.caption)
                    .opacity(0.78)
                Text(kind.title)
                    .font(Typography.heading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .id(kind)
            .transition(.opacity)
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(Int(totals.protein.rounded())) g")
                    .font(Typography.numeral(28))
                    .contentTransition(.numericText(value: totals.protein))
                Text("protein a day")
                    .font(Typography.caption)
                    .opacity(0.78)
            }
            .accessibilityElement(children: .combine)
        }
        .animation(reduced ? nil : .spring(response: 0.5, dampingFraction: 0.62), value: totals.protein)
    }

    private func ruler(_ totals: Nutrients) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text("Calories a day")
                    .opacity(0.78)
                Spacer()
                Text("\(meals) meals · \(diet.title)")
            }
            .font(Typography.caption)
            .padding(.horizontal, 8)
            ValueRuler(value: Double(calories), range: range, resting: Double(target), scale: .kilocalories, unit: "kcal",
                       label: "Calories a day", accent: .white, ink: .white) { value in
                lastTouch = .now
                withAnimation(reduced ? nil : .spring(response: 0.5, dampingFraction: 0.62)) { calories = Int(value) }
            }
            .padding(.vertical, 4)
            .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.14)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.24), lineWidth: 0.5))
        }
    }

    private var chooseButton: some View {
        Button(action: choose) {
            HStack(spacing: 10) {
                Image(systemName: "fork.knife")
                Text(DietSettings.load(planJSON)?.kind == kind ? "Your plan · change it" : "Choose this plan")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Text("\(calories.formatted()) kcal")
                    .contentTransition(.numericText(value: Double(calories)))
            }
            .font(Typography.button)
            .foregroundStyle((photoTheme?.deep ?? .white))
            .padding(.horizontal, 22)
            .frame(height: 62)
            .background((photoTheme?.cream ?? Theme.ink), in: Capsule())
            .shadow(color: .black.opacity(0.28), radius: 14, y: 12)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityHint("Opens the plan to set your diet and meals, then start it")
    }

    // MARK: Moving

    private var drag: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { g in
                if dragStart == nil { dragStart = turn }
                lastTouch = .now
                var p = (dragStart ?? turn) - g.translation.width / 250
                let hi = Double(kinds.count - 1)
                if p < 0 { p *= 0.35 }
                if p > hi { p = hi + (p - hi) * 0.35 }
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { turn = p }
            }
            .onEnded { g in
                dragStart = nil
                let v = -g.velocity.width / 250
                let to = min(Double(kinds.count - 1), max(0, (turn + max(-6, min(6, v)) * 0.14).rounded()))
                settle(to, velocity: v)
            }
    }

    private func settle(_ to: Double, velocity: Double = 0) {
        let distance = to - turn
        let relative = abs(distance) > 0.01 ? max(-8, min(8, velocity / distance)) : 0
        withAnimation(reduced ? nil : .interpolatingSpring(stiffness: 210, damping: 21, initialVelocity: relative)) { turn = to }
    }

    private func go(_ i: Int) {
        lastTouch = .now
        settle(Double(min(kinds.count - 1, max(0, i))))
    }

    /// Left alone, the plate leans a little towards the next plan: "swipe me".
    private func hint() async {
        guard !sheet else { return }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(6.4))
            guard !Task.isCancelled, !reduced, dragStart == nil, Date.now.timeIntervalSince(lastTouch) > 6 else { continue }
            let lean = index >= kinds.count - 1 ? -0.08 : 0.08
            withAnimation(.easeOut(duration: 0.22)) { turn = Double(index) + lean }
            try? await Task.sleep(for: .seconds(0.22))
            settle(Double(index))
        }
    }

    private func setUp() {
        guard !ready else { return }
        ready = true
        goal = UserProfile.current.details.fitnessGoal ?? .keepFit
        kinds = DietPlanKind.forYou
        target = DietSettings.target
        if let saved = DietSettings.load(planJSON) {
            calories = saved.calories
            meals = saved.meals
            diet = saved.diet
            turn = Double(kinds.firstIndex(of: saved.kind) ?? 0)
        } else {
            calories = target
            diet = DietSettings.profileDiet
        }
    }

    // MARK: Choosing

    private func choose() {
        guard !flying else { return }
        lastTouch = .now
        BoardSound.play(.deckOpen)
        if reduced {
            sheet = true
            return
        }
        flyX = 0
        flyY = 0
        flyScale = 0.9
        flying = true
        // x eases in, y eases out: the arc.
        withAnimation(.timingCurve(0.55, 0, 0.85, 0.55, duration: 0.7)) { flyX = flyEnd.x }
        withAnimation(.timingCurve(0.15, 0.75, 0.35, 1, duration: 0.7)) {
            flyY = flyEnd.y
            flyScale = 0.12
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.7))
            flying = false
            withAnimation(.spring(response: 0.45, dampingFraction: 0.5)) { badge += 1 }
            BoardSound.play(.deckPick)
            try? await Task.sleep(for: .seconds(0.45))
            sheet = true
        }
    }

    private func start() {
        var plan = settings
        plan.started = .now
        planJSON = plan.json
        dayJSON = DietDayState(day: DietDayState.today).json
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.9))
            sheet = false
            try? await Task.sleep(for: .seconds(0.35))
            onOpenPlan()
        }
    }
}

/// A shake for "nothing here yet".
private struct Shake: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 5 * sin(amount * .pi * 3), y: 0))
    }
}

/// A plan's room: its colour as a wall and a floor meeting softly at 44%, a key light from the upper left.
struct DietRoom: View {
    let kind: DietPlanKind

    var body: some View {
        ZStack {
            LinearGradient(stops: [
                .init(color: kind.tint.light, location: 0),
                .init(color: kind.tint.base.mix(with: kind.tint.light, by: 0.35), location: 0.42),
                .init(color: kind.tint.base, location: 0.455),
                .init(color: kind.tint.base.mix(with: .black, by: 0.14), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [.white.opacity(0.3), .white.opacity(0)], center: UnitPoint(x: 0.34, y: 0.3), startRadius: 0, endRadius: 300)
        }
    }
}

/// The plate on its floor: a pool of light, a breathing shadow, its blurred reflection, steam off the food and a
/// band of light crossing it every 7 s (only `live`: the front plate, without Reduce Motion).
struct DietPlateStage: View {
    let kind: DietPlanKind
    var live: Bool
    var grow: Double = 1
    var width: CGFloat = 270

    @State private var start = Date.now
    /// On a photograph: no pool of light under the plate (no glow on the photograph); the shadow stays.
    @Environment(\.photoTheme) private var photoTheme

    var body: some View {
        let h = width * 510 / 549
        ZStack {
            Ellipse()
                .fill(RadialGradient(colors: [.white.opacity(0.22), .white.opacity(0.07), .white.opacity(0)], center: .center, startRadius: 0, endRadius: width * 0.7))
                .frame(width: width * 1.4, height: h * 0.42)
                .offset(y: h * 0.42)
                .opacity(photoTheme == nil ? 1 : 0)
            TimelineView(.animation(paused: !live)) { tl in
                let t = tl.date.timeIntervalSince(start)
                let breathe = (1 - cos(t / 5 * 2 * .pi)) / 2
                ZStack {
                    Ellipse()
                        .fill(RadialGradient(colors: [.black.opacity(0.42), .black.opacity(0.18), .black.opacity(0)], center: .center, startRadius: 0, endRadius: width * 0.45))
                        .frame(width: width * 0.86, height: h * 0.16)
                        .scaleEffect(x: 1 + 0.04 * breathe)
                        .opacity(1 - 0.14 * breathe)
                        .offset(y: h * 0.43)
                    Image(kind.art)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width)
                        .scaleEffect(y: -1)
                        .blur(radius: 2.5)
                        .opacity(0.18)
                        .mask(LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.34)))
                        .offset(y: h * 0.9)
                    Image(kind.art)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width)
                        .shadow(color: .black.opacity(0.22), radius: 12, y: 14)
                    if live {
                        sheen(t, h: h)
                        steam(t, h: h)
                    }
                }
            }
        }
        .frame(width: width, height: h)
        .scaleEffect(grow, anchor: UnitPoint(x: 0.5, y: 0.9))
        .accessibilityHidden(true)
    }

    /// A band of light across the food every 7 s (the first 38% of the loop), in soft light.
    private func sheen(_ t: Double, h: CGFloat) -> some View {
        let phase = (t + 5.8).truncatingRemainder(dividingBy: 7) / 7
        let k = min(1, phase / 0.38)
        let e = k < 0.5 ? 4 * k * k * k : 1 - pow(-2 * k + 2, 3) / 2
        return ZStack {
            Rectangle()
                .fill(LinearGradient(colors: [.white.opacity(0), .white.opacity(0.55), .white.opacity(0)], startPoint: .leading, endPoint: .trailing))
                .frame(width: width * 0.22, height: h * 1.6)
                .rotationEffect(.degrees(14))
                .offset(x: width * (0.8 - 1.6 * e))
        }
        .frame(width: width, height: h)
        .mask(Image(kind.art).resizable().scaledToFit().frame(width: width, height: h))
        .blendMode(.softLight)
        .allowsHitTesting(false)
    }

    /// Three wisps of steam rising off the food, 4.4 s each, staggered.
    private func steam(_ t: Double, h: CGFloat) -> some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in
                let delays = [0.0, 1.5, 2.9]
                let xs: [CGFloat] = [-0.08, 0.02, 0.11]
                let p = ((t - delays[i]).truncatingRemainder(dividingBy: 4.4) + 4.4).truncatingRemainder(dividingBy: 4.4) / 4.4
                let eased = p * p
                let o = p < 0.25 ? p / 0.25 * 0.55 : 0.55 * (1 - (p - 0.25) / 0.75)
                Ellipse()
                    .fill(RadialGradient(colors: [.white.opacity(0.62), .white.opacity(0)], center: .center, startRadius: 0, endRadius: 14))
                    .frame(width: 22, height: i == 1 ? 96 : 82)
                    .blur(radius: 6)
                    .scaleEffect(x: 0.6 + 0.9 * eased, y: 0.5 + 0.8 * eased)
                    .offset(x: width * xs[i] + 14 * eased, y: -h * 0.05 + 12 - 70 * eased)
                    .opacity(o)
            }
        }
        .allowsHitTesting(false)
    }
}

/// "Your plan": the plan with its numbers, the diet and meals a day to change, and Hold to start.
struct DietPlanSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let kind: DietPlanKind
    let calories: Int
    @Binding var diet: Diet
    @Binding var meals: Int
    let onStart: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let settings = DietSettings(kind: kind, calories: calories, meals: meals, diet: diet, started: .now)
        let totals = DietPlanner.totals(settings)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Your plan")
                    .font(Typography.cardTitle)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(Typography.caption)
                        .fontWeight(.bold)
                        .frame(width: 32, height: 32)
                        .background((photoTheme?.cream ?? Theme.ink).opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            HStack(spacing: 13) {
                Image(kind.art)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 52)
                    .frame(width: 64, height: 64)
                    .background(DietRoom(kind: kind))
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(kind.title)
                        .font(Typography.subtext)
                    Text("\(Int(totals.calories.rounded()).formatted()) kcal · \(Int(totals.protein.rounded())) g protein · \(Int(totals.fibre.rounded())) g fibre")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 14)

            VStack(spacing: 0) {
                row("Diet") {
                    Menu {
                        Picker("Diet", selection: $diet) {
                            ForEach(Diet.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(diet.title)
                            Image(systemName: "chevron.up.chevron.down").font(Typography.caption)
                        }
                        .font(Typography.subtext)
                        .foregroundStyle(photoTheme == nil ? kind.tint.base : kind.tint.light)
                    }
                }
                row("Meals a day") {
                    HStack(spacing: 6) {
                        ForEach([3, 4, 5], id: \.self) { n in
                            Button { withAnimation(.snappy) { meals = n } } label: {
                                Text("\(n)")
                                    .font(Typography.subtext)
                                    .frame(width: 40, height: 32)
                                    .foregroundStyle(meals == n ? (photoTheme?.deep ?? .white) : (photoTheme?.cream ?? Theme.ink))
                                    .background(meals == n ? (photoTheme?.cream ?? kind.tint.base) : (photoTheme?.cream ?? Theme.ink).opacity(0.06), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(meals == n ? .isSelected : [])
                        }
                    }
                }
                row("Starts") { Text("Today").font(Typography.subtext) }
            }
            .padding(.top, 14)
            .overlay(alignment: .top) { Divider() }

            DietHoldButton(title: "Hold to start \(kind.title)", tint: kind.tint.base, onDone: onStart)
                .padding(.top, 18)
            Text("Let go to cancel. Ticking a food on the plan logs it to your diary; you can change the plan any time.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
        }
        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
        .padding(.horizontal, 22)
        .padding(.top, 26)
        .sensoryFeedback(.selection, trigger: meals)
        .sensoryFeedback(.selection, trigger: diet)
    }

    private func row(_ title: String, @ViewBuilder _ value: () -> some View) -> some View {
        HStack {
            Text(title)
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            Spacer()
            value()
        }
        .frame(height: 50)
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// Press and hold: the button fills in the plan's colour over 1.2 s and a ring closes, with a tick every 200 ms
/// that grows; let go early and it empties. Held to the end it starts the plan, with a chime.
struct DietHoldButton: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let title: String
    let tint: Color
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var holding = false
    @State private var done = false
    @State private var ticker: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .leading) {
            // A dark pill on light and dark alike, so the white words read before the tint fills it.
            Capsule().fill((photoTheme?.cream ?? Theme.ink))
            Capsule()
                .fill(tint)
                .scaleEffect(x: holding || done ? 1 : 0, anchor: .leading)
                .animation(done ? nil : holding ? .linear(duration: 1.2) : .easeOut(duration: 0.32), value: holding)
            HStack(spacing: 11) {
                ZStack {
                    Circle().stroke(.white.opacity(0.3), lineWidth: 2.4)
                    Circle()
                        .trim(from: 0, to: holding || done ? 1 : 0)
                        .stroke(.white, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(done ? nil : holding ? .linear(duration: 1.2) : .easeOut(duration: 0.3), value: holding)
                    if done {
                        Image(systemName: "checkmark")
                            .font(Typography.caption)
                            .fontWeight(.heavy)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                }
                .frame(width: 28, height: 28)
                .scaleEffect(done ? 1.15 : 1)
                Text(done ? "Your plan starts today" : holding ? "Keep holding" : title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
            }
            .font(Typography.button)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
        }
        .frame(height: 62)
        .clipShape(Capsule())
        .scaleEffect(holding && !reduced ? 0.965 : 1)
        .animation(reduced ? nil : .spring(response: 0.4, dampingFraction: 0.6), value: holding)
        .animation(.spring(response: 0.45, dampingFraction: 0.55), value: done)
        .contentShape(Capsule())
        .onLongPressGesture(minimumDuration: 1.2, maximumDistance: 60, perform: finish, onPressingChanged: press)
        .sensoryFeedback(.success, trigger: done)
        .accessibilityElement()
        .accessibilityLabel(done ? "Plan started" : title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { finish() }
    }

    private func press(_ down: Bool) {
        guard !done else { return }
        holding = down
        ticker?.cancel()
        guard down else { return }
        BoardSound.play(.deckPick)
        ticker = Task { @MainActor in
            var n = 0
            let haptic = UIImpactFeedbackGenerator(style: .light)
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                n += 1
                haptic.impactOccurred(intensity: min(1, 0.35 + 0.11 * Double(n)))
            }
        }
    }

    private func finish() {
        guard !done else { return }
        ticker?.cancel()
        done = true
        holding = false
        BoardSound.play(.asyncSaved)
        onDone()
    }
}
