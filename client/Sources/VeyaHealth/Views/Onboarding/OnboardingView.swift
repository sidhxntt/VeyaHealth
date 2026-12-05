import Inject
import SwiftData
import SwiftUI
import UserNotifications

/// Onboarding, after the first sign-in, until `onboarding.done` is set. See DESIGN.md › Onboarding.
///
/// Construct Design's "lull" onboarding, rebuilt for Veya Health (5 Dec): one question a screen, each standing on
/// its own ground (a photograph blurred until only its light is left, breathing, two soft lights wandering over
/// it), the intro's two-line titles, frosted pills for every choice, and a dark pill button with a glow at its
/// end. None of Lull's name or mark: the back button sits where its mark was. It starts at the name: the terms and
/// the medical disclaimer are on the intro's pages, before sign-in. Answers save as you go into the same profile
/// Edit profile uses, and everything else waits there.
struct OnboardingView: View {
    /// Back from the first screen (the name): out of onboarding, to the sign-in screen.
    var onLeave: () -> Void = {}
    /// Done; true when they chose to add medicines straight away.
    var onFinish: (_ addMedicines: Bool) -> Void = { _ in }

    enum Screen: String, CaseIterable {
        case name, birthday, sex, body, stage, focus, health, reminders, week, done, ready
    }

    @ObserveInjection private var inject
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage(ProfileKeys.name) private var name = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @AppStorage(ProfileKeys.heightCm) private var heightCm = 0
    @AppStorage(ProfileKeys.weightKg) private var weightKg: Double = 0
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    // The same switches as Profile › Notifications (`NotificationPrefs`): the morning summary starts off, the rest on.
    @AppStorage("notify.morning") private var morningOn = false
    @AppStorage("notify.medicines") private var medicinesOn = true
    @AppStorage("notify.checkAlerts") private var alertsOn = true
    @AppStorage(NotificationPrefs.morningMinuteKey) private var morningMinute = 8 * 60 + 30
    @AppStorage(NotificationPrefs.earlyKey) private var early = 0

    @State private var screen: Screen = .name
    @State private var details = HealthDetails()
    @State private var loaded = false
    @State private var nudge = 0
    @State private var birth = WheelModel(values: [0, 0, 0], counts: [12, 31, OnboardingView.years.count])
    @State private var measures = WheelModel(values: [50, 40], counts: [OnboardingView.heights.count, OnboardingView.weights.count])
    @FocusState private var nameFocused: Bool

    // MARK: The flow

    /// Life stage only for someone Women's Health is on for.
    private var asksStage: Bool { details.womensHealthOn ?? (details.sex == .female) }
    private var flow: [Screen] { Screen.allCases.filter { $0 != .stage || asksStage } }
    private var position: Int { flow.firstIndex(of: screen) ?? 0 }
    /// The questions the progress bar counts.
    private var questions: [Screen] { [.name, .birthday, .sex, .body, .stage, .focus, .health, .reminders].filter(flow.contains) }
    private var onBar: Bool { questions.contains(screen) }
    private var skippable: Bool { [.body, .stage, .focus, .health].contains(screen) }
    private var who: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var canContinue: Bool {
        switch screen {
        case .name: !who.isEmpty
        case .birthday: !tooYoung
        case .sex: details.sex != nil
        default: true
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let k = OnboardingFrame(size: proxy.size)
            ZStack(alignment: .topLeading) {
                BlurredGround(ground: Self.ground(for: screen))
                    .id(screen)
                    .transition(.opacity.animation(reduceMotion ? nil : .easeInOut(duration: 0.8)))
                page(k)
                    .id(screen)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity.combined(with: .offset(y: 18))))
                chrome(k)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .foregroundStyle(.white)
            .contentShape(Rectangle())
            .simultaneousGesture(swipe)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: screen)
        .sensoryFeedback(.selection, trigger: details)
        .sensoryFeedback(.warning, trigger: nudge)
        .onAppear(perform: load)
        .onChange(of: details) { _, new in if loaded { detailsJSON = new.json } }
        .onChange(of: screen) { _, now in
            guard now == .name else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                if screen == .name { nameFocused = true }
            }
        }
        .enableInjection()
    }

    // MARK: Chrome

    /// The progress bar (one segment per question), and under it the back button where Lull's mark was, Skip on
    /// the optional screens and the music's mute button.
    @ViewBuilder private func chrome(_ k: OnboardingFrame) -> some View {
        let filled = (questions.firstIndex(of: screen) ?? questions.count - 1) + 1
        HStack(spacing: 5) {
            ForEach(0..<questions.count, id: \.self) { i in
                Capsule()
                    .fill(.white.opacity(0.26))
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(.white.opacity(0.92))
                            .scaleEffect(x: i < filled ? 1 : 0.001, anchor: .leading)
                    }
                    .clipShape(Capsule())
            }
        }
        .frame(width: k.width - 48, height: 3)
        .animation(reduceMotion ? nil : .timingCurve(0.3, 0.8, 0.2, 1, duration: 0.7).delay(0.25), value: filled)
        .opacity(onBar ? 1 : 0)
        .animation(.easeInOut(duration: 0.5), value: onBar)
        .offset(x: 24, y: k.top(60))
        .accessibilityHidden(true)

        HStack(spacing: 14) {
            if onBar {
                disc("chevron.left", label: position == 0 ? "Back to sign in" : "Back", action: back)
                    .transition(.opacity.combined(with: .scale(scale: 0.7)))
            } else if screen == .week {
                disc("xmark", label: "Close", action: { go(.ready) })
                    .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }
            Spacer(minLength: 0)
            if skippable {
                Button("Skip") { advance(skipping: true) }
                    .font(Typography.subtext)
                    .foregroundStyle(.white.opacity(0.82))
                    .frame(height: 44)
                    .transition(.opacity)
            }
            SoundToggle()
        }
        .frame(width: k.width - 48)
        .offset(x: 24, y: k.top(104))
        .animation(.easeInOut(duration: 0.35), value: screen)
    }

    /// A 36pt frosted disc with a symbol: back, or close.
    private func disc(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Typography.subtext)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .frost(Circle())
                .frame(width: 44, height: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(label)
    }

    /// Swipe left for the next screen (when this one's answered), right for the one before.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) >= 70, abs(dx) >= abs(dy) * 1.4, onBar || screen == .week else { return }
                if dx < 0 {
                    advance()
                } else if position > 0 {
                    back()
                }
            }
    }

    // MARK: Screens

    @ViewBuilder private func page(_ k: OnboardingFrame) -> some View {
        ZStack(alignment: .topLeading) {
            switch screen {
            case .name: nameScreen(k)
            case .birthday: birthdayScreen(k)
            case .sex: sexScreen(k)
            case .body: bodyScreen(k)
            case .stage: stageScreen(k)
            case .focus: focusScreen(k)
            case .health: healthScreen(k)
            case .reminders: remindersScreen(k)
            case .week: weekScreen(k)
            case .done: doneScreen(k)
            case .ready: readyScreen(k)
            }
        }
        .frame(width: k.width, height: k.height, alignment: .topLeading)
    }

    /// The name, in a pink frosted field with the keyboard up, and a small Continue under it.
    @ViewBuilder private func nameScreen(_ k: OnboardingFrame) -> some View {
        title("What Can We", "Call You?", k: k)

        TextField("", text: $name, prompt: Text("Your first name").foregroundStyle(.white.opacity(0.62)))
            .font(Typography.subtext)
            .foregroundStyle(.white)
            .tint(.white)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .textContentType(.givenName)
            .submitLabel(.continue)
            .onSubmit { advance() }
            .focused($nameFocused)
            .padding(.horizontal, 22)
            .frame(width: k.width - 48, height: 54)
            .frost(Capsule(), tint: (rgba(255, 170, 160, 0.5), rgba(255, 180, 170, 0.34)))
            .offset(x: 24, y: k.top(290))
            .arrive(140)

        Button { advance() } label: {
            Text("Continue")
                .font(Typography.subtext)
                .foregroundStyle(.white)
                .padding(.horizontal, 22)
                .frame(height: 36)
                .background(rgba(60, 30, 36, 0.42), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1))
                .opacity(canContinue ? 1 : 0.5)
        }
        .buttonStyle(CardButtonStyle())
        .frame(width: k.width)
        .offset(y: k.top(290) + 54 + 26)
        .arrive(200)
    }

    /// The birthday on the three-column cylinder wheel.
    @ViewBuilder private func birthdayScreen(_ k: OnboardingFrame) -> some View {
        title("Welcome, \(who).", "Your Birthday?", k: k)
        let height: CGFloat = k.compact ? 190 : 218
        CylinderWheel(model: birth, columns: [
            WheelColumn(name: "Month", labels: Calendar.current.monthSymbols, share: 0.52, alignment: .leading, leading: 40),
            WheelColumn(name: "Day", labels: (1...31).map(String.init), share: 0.18),
            WheelColumn(name: "Year", labels: Self.years.map(String.init), share: 0.30),
        ], dimmed: { column, row in
            column == 1 && row >= Self.daysIn(month: birth.value(0), year: Self.years[birth.value(2)])
        })
        .frame(width: k.width - 32, height: height)
        .offset(x: 16, y: k.bottom(692) - height)
        .arrive(160)

        // Veya Health is for adults (`Birthday.minimumAge`): under it, onboarding stops here.
        Text("Veya Health is for adults, \(Birthday.minimumAge) and over: its health advice is made for grown-ups. Until then, a parent or your doctor can help.")
            .font(Typography.caption)
            .foregroundStyle(.white.opacity(0.85))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: k.width - 48)
            .offset(x: 24, y: k.bottom(704))
            .opacity(tooYoung ? 1 : 0)
            .animation(.easeOut(duration: 0.3), value: tooYoung)
            .accessibilityHidden(!tooYoung)

        cta("Continue", glow: rgba(255, 140, 110, 0.55), k: k, enabled: canContinue) { advance() }
    }

    /// Sex at birth: three tall frosted pills with a radio light.
    @ViewBuilder private func sexScreen(_ k: OnboardingFrame) -> some View {
        title("Sex At Birth,", "\(who)?", k: k)
        let options: [(BiologicalSex, String, String)] = [
            (.female, "Female.", "Lab ranges and Women's Health follow this"),
            (.male, "Male.", "Lab ranges and Men's Health follow this"),
            (.unsaid, "Prefer not to say.", "Your avatar shows your initial"),
        ]
        let rows = stack(k, count: options.count, tallest: 106, bottom: 658)
        VStack(spacing: 6) {
            ForEach(Array(options.enumerated()), id: \.offset) { i, option in
                choice(option.1, option.2, selected: details.sex == option.0, height: rows.height) { pickSex(option.0) }
                    .arrive(120 + Double(i) * 70)
            }
        }
        .frame(width: k.width - 40)
        .offset(x: 20, y: rows.top)

        cta("Continue", glow: rgba(255, 130, 70, 0.8), k: k, enabled: canContinue) { advance() }
    }

    /// Height and weight, on the wheel's two columns.
    @ViewBuilder private func bodyScreen(_ k: OnboardingFrame) -> some View {
        title("How Tall,", "How Heavy?", k: k)
        let height: CGFloat = k.compact ? 190 : 218
        CylinderWheel(model: measures, columns: [
            WheelColumn(name: "Height", labels: Self.heights.map { "\($0) cm" }, share: 0.5),
            WheelColumn(name: "Weight", labels: Self.weights.map { "\($0) kg" }, share: 0.5),
        ])
        .frame(width: k.width - 32, height: height)
        .offset(x: 16, y: k.bottom(692) - height)
        .arrive(160)

        cta("Continue", glow: rgba(150, 210, 120, 0.6), k: k) { advance() }
    }

    /// Women's Health: where she is right now.
    @ViewBuilder private func stageScreen(_ k: OnboardingFrame) -> some View {
        title("Where Are You", "Right Now?", k: k)
        let top = k.underTitle + 20
        FlowLayout(spacing: 8) {
            ForEach(LifeStage.allCases, id: \.self) { stage in
                chip(stage.title, symbol: stage.symbol, on: details.lifeStage == stage) {
                    details.lifeStage = details.lifeStage == stage ? nil : stage
                }
            }
        }
        .frame(width: k.width - 40, height: k.bottom(716) - top, alignment: .bottomLeading)
        .offset(x: 20, y: top)
        .arrive(140)

        cta("Continue", glow: rgba(255, 120, 160, 0.85), k: k) { advance() }
    }

    /// What matters: Lull's tall pill columns, two rows of three; picking one fills it from the bottom. Up to two.
    @ViewBuilder private func focusScreen(_ k: OnboardingFrame) -> some View {
        title("What Matters", "To You, \(who)?", k: k)
        let top = k.underTitle + 24
        let total = min(k.compact ? 300 : 340, k.bottom(670) - top)
        let height = (total - 5) / 2
        let width = (k.width - 40 - 10) / 3
        let all = HealthFocus.allCases
        VStack(spacing: 5) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { column in
                        let index = row * 3 + column
                        if index < all.count {
                            focusColumn(all[index], width: width, height: height)
                                .arrive(120 + Double(index) * 60)
                        }
                    }
                }
            }
        }
        .offset(x: 20, y: k.bottom(670) - total)

        cta("Continue", glow: rgba(70, 140, 255, 0.9), k: k, blue: true) { advance() }
    }

    private func focusColumn(_ focus: HealthFocus, width: CGFloat, height: CGFloat) -> some View {
        let on = (details.focus ?? []).contains(focus)
        let shape = RoundedRectangle(cornerRadius: min(56, width / 2), style: .continuous)
        return Button {
            var list = details.focus ?? []
            if on {
                list.removeAll { $0 == focus }
            } else {
                list.append(focus)
                if list.count > 2 { list.removeFirst() }
            }
            details.focus = list.isEmpty ? nil : list
        } label: {
            VStack(spacing: 0) {
                Image(systemName: focus.symbol)
                    .font(Typography.subtext)
                    .foregroundStyle(on ? Color(hex: 0x1D4FD8) : .white.opacity(0.85))
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(on ? Color.white : Color.white.opacity(0.12)))
                    .overlay(Circle().strokeBorder(.white.opacity(on ? 0 : 0.24), lineWidth: 1))
                    .animation(.easeOut(duration: 0.4), value: on)
                Spacer(minLength: 8)
                Text(Self.focusWords(focus))
                    .font(Typography.subtext)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, height > 140 ? 24 : 14)
            .padding(.bottom, height > 140 ? 28 : 16)
            .padding(.horizontal, 6)
            .frame(width: width, height: height)
            .background(alignment: .bottom) {
                LinearGradient(colors: [rgba(150, 190, 255, 0.42), rgba(150, 190, 255, 0.08)], startPoint: .bottom, endPoint: .top)
                    .scaleEffect(x: 1, y: on ? 1 : 0.001, anchor: .bottom)
                    .animation(reduceMotion ? nil : .timingCurve(0.3, 0.8, 0.2, 1, duration: 0.7), value: on)
            }
            .frost(shape)
            .clipShape(shape)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityLabel(focus.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Conditions and medicine allergies, as frosted chips.
    @ViewBuilder private func healthScreen(_ k: OnboardingFrame) -> some View {
        title("Anything We", "Should Watch?", k: k)
        let top = k.underTitle + 16
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                section("Conditions")
                FlowLayout(spacing: 8) {
                    chip("None", on: details.conditions?.isEmpty == true && (details.otherConditions ?? []).isEmpty) {
                        details.conditions = details.conditions?.isEmpty == true ? nil : []
                        if details.conditions != nil { details.otherConditions = nil }
                    }
                    ForEach(HealthCondition.allCases.filter { $0 != .pcos || details.sex != .male }, id: \.self) { item in
                        chip(item.title, on: details.conditions?.contains(item) ?? false) {
                            var set = details.conditions ?? []
                            if set.contains(item) { set.remove(item) } else { set.insert(item) }
                            details.conditions = set.isEmpty ? nil : set
                        }
                    }
                }
                section("Allergic to a medicine")
                    .padding(.top, 22)
                FlowLayout(spacing: 8) {
                    chip("None", on: details.medicineAllergies?.isEmpty == true) {
                        details.medicineAllergies = details.medicineAllergies?.isEmpty == true ? nil : []
                    }
                    ForEach(Self.allergies, id: \.self) { item in
                        chip(item, on: details.medicineAllergies?.contains(item) ?? false) {
                            var list = details.medicineAllergies ?? []
                            if list.contains(item) { list.removeAll { $0 == item } } else { list.append(item) }
                            details.medicineAllergies = list.isEmpty ? nil : list
                        }
                    }
                }
                Text("Veya Health warns you when a medicine you add matches one of these. Add anything else in Edit profile.")
                    .font(Typography.caption)
                    .foregroundStyle(.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
            }
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        .frame(width: k.width - 40, height: k.bottom(724) - top)
        .offset(x: 20, y: top)
        .arrive(140)

        cta("Continue", glow: rgba(255, 170, 130, 0.6), k: k) { advance() }
    }

    /// Reminders, as Lull's routine rows: a time chip (tap to change) and a round switch on each.
    @ViewBuilder private func remindersScreen(_ k: OnboardingFrame) -> some View {
        title("One Small Step,", "Big Win.", k: k)
        let rows = stack(k, count: 3, tallest: 106, bottom: 658)
        VStack(spacing: 6) {
            routine("Morning summary", on: $morningOn, chip: Self.clock(morningMinute), symbol: "sunrise.fill",
                    chipLabel: "Morning summary at \(Self.clock(morningMinute)), change", height: rows.height) {
                let next = (Self.mornings.firstIndex(of: morningMinute) ?? -1) + 1
                morningMinute = Self.mornings[next % Self.mornings.count]
            }
            .arrive(120)
            routine("Medicine reminders", on: $medicinesOn, chip: Self.earlyTitle(early), symbol: "pills.fill",
                    chipLabel: "Medicine reminders \(Self.earlyTitle(early).lowercased()), change", height: rows.height) {
                let next = (Self.earlies.firstIndex(of: early) ?? -1) + 1
                early = Self.earlies[next % Self.earlies.count]
            }
            .arrive(190)
            routine("Check alerts", on: $alertsOn, chip: "As they happen", symbol: "bell.fill", chipLabel: nil, height: rows.height, change: nil)
                .arrive(260)
        }
        .frame(width: k.width - 40)
        .offset(x: 20, y: rows.top)

        let any = morningOn || medicinesOn || alertsOn
        cta(any ? "Turn On Reminders" : "Continue", glow: rgba(170, 190, 255, 0.55), k: k) {
            Task { @MainActor in
                if any {
                    _ = await MedicationReminders.requestPermission()
                    NotificationPrefs.apply(in: context)
                }
                advance()
            }
        }
    }

    private func routine(_ label: String, on: Binding<Bool>, chip: String, symbol: String, chipLabel: String?, height: CGFloat,
                         change: (() -> Void)?) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(Typography.subtext)
                .foregroundStyle(.white.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let change {
                Button {
                    withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.4)) { change() }
                } label: {
                    timeChip(chip, symbol: symbol)
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityLabel(chipLabel ?? chip)
            } else {
                timeChip(chip, symbol: symbol)
                    .opacity(0.75)
            }
            Button {
                on.wrappedValue.toggle()
            } label: {
                ZStack {
                    Circle().fill(.white.opacity(0.16))
                    Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1)
                    Circle()
                        .fill(.white)
                        .frame(width: 18, height: 18)
                        .shadow(color: .white.opacity(on.wrappedValue ? 0.55 : 0), radius: 7)
                        .opacity(on.wrappedValue ? 1 : 0.35)
                        .scaleEffect(on.wrappedValue ? 1 : 0.55)
                        .animation(.spring(duration: 0.45, bounce: 0.45), value: on.wrappedValue)
                }
                .frame(width: 36, height: 36)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(on.wrappedValue ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)
        }
        .padding(.leading, 30)
        .padding(.trailing, 16)
        .frame(height: height)
        .frost(Capsule(), selected: on.wrappedValue)
    }

    private func timeChip(_ text: String, symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(Typography.caption)
            Text(text)
                .font(Typography.caption)
                .id(text)
                .transition(.asymmetric(insertion: .offset(y: 6).combined(with: .opacity), removal: .opacity))
        }
        .padding(.leading, 9)
        .padding(.trailing, 11)
        .frame(height: 30)
        .background(.black.opacity(0.14), in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 1))
        .fixedSize()
    }

    /// Your first week: Lull's trial card, its line filling from today down and its three nodes lighting in turn.
    @ViewBuilder private func weekScreen(_ k: OnboardingFrame) -> some View {
        title("Your First", "Week", k: k)
        let card = Self.weekCard(k)
        WeekCard(nodeHeight: card.node)
            .frame(width: k.width - 44, height: card.height, alignment: .topLeading)
            .offset(x: 22, y: card.top)
            .arrive(140)

        HStack(spacing: 12) {
            Image(systemName: "info.circle.fill")
                .font(Typography.cardTitle)
                .foregroundStyle(.white, .white.opacity(0.18))
                .accessibilityHidden(true)
            Text("Veya Health doesn't diagnose or replace your doctor. In an emergency, call your local emergency number.")
                .font(Typography.caption)
                .foregroundStyle(.white.opacity(0.78))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: k.width - 68, alignment: .leading)
        .offset(x: 34, y: card.top + card.height + 18)
        .arrive(220)

        cta("Continue", glow: rgba(255, 120, 150, 0.7), k: k) { advance() }
    }

    /// The week screen dimmed to ghosts, and an in-app card that springs in: its check draws itself.
    @ViewBuilder private func doneScreen(_ k: OnboardingFrame) -> some View {
        let card = Self.weekCard(k)
        Group {
            Capsule().fill(.white.opacity(0.08))
                .frame(width: 200, height: 30)
                .offset(x: 24, y: k.top(150))
            RoundedRectangle(cornerRadius: 30, style: .continuous).fill(.white.opacity(0.05))
                .frame(width: k.width - 44, height: card.height)
                .offset(x: 22, y: card.top)
            Capsule().fill(.white.opacity(0.08))
                .frame(width: k.width - 44, height: 56)
                .offset(x: 22, y: k.bottom(744))
        }
        .accessibilityHidden(true)

        AllSetCard(onOK: { advance() })
            .frame(width: min(k.width - 124, 290))
            .frame(width: k.width)
            .offset(y: k.top(k.compact ? 260 : 330))
    }

    /// Welcome to Veya Health, as Lull's Premium screen: a line at the top, a frosted check tile, the title
    /// centred, one line of promise, Let's Go (its arrow first) and a small "Add my medicines first".
    @ViewBuilder private func readyScreen(_ k: OnboardingFrame) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "lock.fill")
                .font(Typography.caption)
            Text("Private to your account and encrypted")
                .font(Typography.caption)
        }
        .foregroundStyle(.white.opacity(0.82))
        .frame(width: k.width)
        .offset(y: k.top(66))
        .arrive(40)

        ReadyTile()
            .frame(width: 72, height: 72)
            .frost(RoundedRectangle(cornerRadius: 20, style: .continuous), tint: (rgba(196, 182, 246, 0.55), rgba(167, 146, 239, 0.24)))
            .frame(width: k.width)
            .offset(y: k.top(k.compact ? 230 : 280))
            .arrive(100)
            .accessibilityHidden(true)

        VStack(spacing: 0) {
            Text("Welcome to")
                .font(Typography.title)
                .foregroundStyle(.white.opacity(0.5))
            Text("Veya Health")
                .font(Typography.wordmark)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(width: k.width - 32)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .offset(x: 16, y: k.top(k.compact ? 330 : 380))
        .arrive(180)

        Text(who.isEmpty
             ? "Your reports, medicines and notes, read together and against you. It all grows from here."
             : "\(who), your reports, medicines and notes are read together and against you. It all grows from here.")
            .font(Typography.subtext)
            .foregroundStyle(.white.opacity(0.8))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: k.width - 88)
            .offset(x: 44, y: k.top(k.compact ? 440 : 490))
            .arrive(260)

        Button { onFinish(true) } label: {
            Text("Add my medicines first")
                .font(Typography.subtext)
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .frame(height: 36)
                .background(rgba(60, 20, 50, 0.4), in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1))
        }
        .buttonStyle(CardButtonStyle())
        .frame(width: k.width)
        .offset(y: k.bottom(744) - 36 - 18)
        .arrive(300)

        cta("Let's Go", glow: Theme.Card.myHealth.opacity(0.9), k: k, lead: true) { onFinish(false) }
    }

    // MARK: Pieces

    /// The intro's two-line title: the first line at half white, the second full. Each line stays on one line,
    /// shrinking to fit rather than wrapping (DESIGN.md › Headings are one line).
    private func title(_ first: String, _ second: String, k: OnboardingFrame, x: CGFloat = 24, y: CGFloat = 150,
                       font: Font = Typography.title, delay: Double = 60) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(first).foregroundStyle(.white.opacity(0.5))
            Text(second).foregroundStyle(.white)
        }
        .font(font)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .frame(width: k.width - x - 20, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .offset(x: x, y: k.top(y))
        .arrive(delay)
    }

    /// The screen's button: a 56pt dark translucent pill at y 744, a white disc arrow beside the label and a soft
    /// glow at its right end in the screen's colour. Blue on the focus screen, as Lull's Vision has it.
    private func cta(_ label: String, glow: Color, k: OnboardingFrame, enabled: Bool = true, lead: Bool = false, blue: Bool = false,
                     action: @escaping () -> Void) -> some View {
        Button {
            if enabled { action() } else { nudge += 1 }
        } label: {
            HStack(spacing: 9) {
                if lead { ArrowDisc() }
                Text(label)
                    .font(Typography.button)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if !lead { ArrowDisc() }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background {
                LinearGradient(colors: blue ? [rgba(30, 90, 255, 0.55), rgba(40, 100, 255, 0.4)] : [rgba(40, 26, 28, 0.34), rgba(40, 26, 28, 0.22)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .overlay(alignment: .trailing) {
                Ellipse()
                    .fill(EllipticalGradient(colors: [glow, glow.opacity(0)], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
                    .frame(width: 170, height: 116)
                    .offset(x: 40)
                    .allowsHitTesting(false)
            }
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.2)), lineWidth: 1))
            .opacity(enabled ? 1 : 0.5)
            .animation(.easeOut(duration: 0.3), value: enabled)
        }
        .buttonStyle(CardButtonStyle())
        .frame(width: k.width - 44)
        .offset(x: 22, y: k.bottom(744))
        .arrive(260)
    }

    /// A tall frosted pill with a radio light at its right: "Female. Lab ranges and…".
    private func choice(_ label: String, _ line: String, selected: Bool, height: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                (Text(label).foregroundStyle(.white) + Text(" " + line).foregroundStyle(.white.opacity(0.66)))
                    .font(Typography.subtext)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 210, alignment: .leading)
                Spacer(minLength: 8)
                ZStack {
                    Circle().fill(.white.opacity(0.14))
                    Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1)
                    Circle()
                        .fill(.white)
                        .frame(width: 9, height: 9)
                        .shadow(color: .white.opacity(0.7), radius: 5)
                        .opacity(selected ? 1 : 0)
                        .scaleEffect(selected ? 1 : 0.3)
                        .animation(.spring(duration: 0.45, bounce: 0.45), value: selected)
                }
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)
            }
            .padding(.leading, 30)
            .padding(.trailing, 22)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .frost(Capsule(), selected: selected)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    /// A frosted chip; picked, it turns white with dark words.
    private func chip(_ title: String, symbol: String? = nil, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol).font(Typography.caption)
                }
                Text(title)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(Typography.subtext)
            .foregroundStyle(on ? Color(hex: 0x1C1416) : .white)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Capsule().fill(.white.opacity(on ? 0.94 : 0)))
            .frost(Capsule())
            .animation(.easeOut(duration: 0.25), value: on)
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func section(_ text: String) -> some View {
        Text(text)
            .font(Typography.eyebrow)
            .eyebrowStyle()
            .foregroundStyle(.white.opacity(0.7))
            .padding(.bottom, 10)
    }

    /// Lull's stack of tall pills (106pt, 6pt apart, ending at y 658), shorter where the screen is short so it
    /// never runs under the title.
    private func stack(_ k: OnboardingFrame, count: Int, tallest: CGFloat, bottom: CGFloat) -> (top: CGFloat, height: CGFloat) {
        let end = k.bottom(bottom)
        let room = end - (k.underTitle + 20) - CGFloat(count - 1) * 6
        let height = max(64, min(tallest, room / CGFloat(count)))
        return (end - height * CGFloat(count) - CGFloat(count - 1) * 6, height)
    }

    // MARK: Moving

    private func load() {
        guard !loaded else { return }
        details = HealthDetails.decode(detailsJSON)
        // The wheel opens on the saved birthday, else 30 years back.
        let start = Birthday.date() ?? (Calendar.current.date(byAdding: .year, value: -30, to: .now) ?? .now)
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: start)
        let year = Self.years.firstIndex(of: parts.year ?? 1995) ?? 70
        birth.place([(parts.month ?? 1) - 1, (parts.day ?? 1) - 1, year])
        birth.settle = { model in
            // A day past the month's end springs back to its last day once the wheel rests.
            let last = Self.daysIn(month: model.value(0), year: Self.years[model.value(2)]) - 1
            guard model.value(1) > last else { return false }
            model.aim(1, to: Double(last), tau: 140)
            return true
        }
        measures.place([
            Self.heights.firstIndex(of: heightCm > 0 ? heightCm : 170) ?? 50,
            Self.weights.firstIndex(of: weightKg > 0 ? Int(weightKg.rounded()) : 70) ?? 40,
        ])
        loaded = true
        // The first screen is the name: the keyboard comes up once it has landed.
        if name.isEmpty {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(600))
                if screen == .name { nameFocused = true }
            }
        }
    }

    /// Saves what this screen asked, then the next screen in the flow.
    private func advance(skipping: Bool = false) {
        guard skipping || canContinue else {
            nudge += 1
            return
        }
        if !skipping { save(screen) }
        nameFocused = false
        guard position + 1 < flow.count else { return }
        go(flow[position + 1])
    }

    private func back() {
        nameFocused = false
        guard position > 0 else { return onLeave() }
        go(flow[position - 1])
    }

    private func go(_ next: Screen) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.3)) { screen = next }
    }

    private func save(_ screen: Screen) {
        switch screen {
        case .name:
            name = who
        case .birthday:
            if let birthDate { Birthday.set(birthDate) }
        case .body:
            heightCm = Self.heights[measures.value(0)]
            weightKg = Double(Self.weights[measures.value(1)])
        default:
            break
        }
    }

    /// The date on the birthday wheel (at noon, so no time zone moves it a day).
    private var birthDate: Date? {
        let values = birth.values
        var parts = DateComponents()
        parts.year = Self.years[values[2]]
        parts.month = values[0] + 1
        parts.day = min(values[1] + 1, Self.daysIn(month: values[0], year: Self.years[values[2]]))
        parts.hour = 12
        return Calendar.current.date(from: parts)
    }

    private var tooYoung: Bool { birthDate.map { Birthday.age($0) < Birthday.minimumAge } ?? false }

    private func pickSex(_ sex: BiologicalSex) {
        if details.sex != sex {
            // A new answer: Women's and Men's Health follow it again (on for her, on for him).
            details.womensHealthOn = nil
            details.mensHealthOn = nil
        }
        details.sex = sex
        if let gender = Gender(rawValue: sex.rawValue) { genderRaw = gender.rawValue }
    }

    // MARK: Values

    /// From `Birthday.earliest` (1900) to this year.
    static let years: [Int] = {
        let first = Calendar.current.component(.year, from: Birthday.earliest)
        let now = Calendar.current.component(.year, from: .now)
        return Array(first...max(first, now))
    }()
    /// The same span as Edit profile's rulers (`UserProfile.Limits`): short and tall adults alike.
    static let heights = Array(UserProfile.Limits.heightCm)
    static let weights = Array(Int(UserProfile.Limits.weightKg.lowerBound)...Int(UserProfile.Limits.weightKg.upperBound))
    static let allergies = ["Penicillin", "Sulfa drugs", "Aspirin", "Ibuprofen and NSAIDs", "Cephalosporins"]
    /// The morning summary's times the chip steps through: 7:30, 8:00, 6:45.
    static let mornings = [7 * 60 + 30, 8 * 60, 6 * 60 + 45]
    /// Minutes before a dose, as Profile › Notifications offers them.
    static let earlies = [0, 5, 15]

    static func daysIn(month: Int, year: Int) -> Int {
        var parts = DateComponents()
        parts.year = year
        parts.month = month + 1
        parts.day = 1
        guard let date = Calendar.current.date(from: parts), let days = Calendar.current.range(of: .day, in: .month, for: date) else { return 31 }
        return days.count
    }

    static func clock(_ minute: Int) -> String {
        let date = Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: .now) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func earlyTitle(_ minutes: Int) -> String {
        minutes == 0 ? "On time" : "\(minutes) min early"
    }

    /// Two short lines for a focus column, lowercase as Lull's are.
    static func focusWords(_ focus: HealthFocus) -> String {
        switch focus {
        case .loseWeight: "lose\nweight"
        case .getStronger: "get\nstronger"
        case .manageCondition: "manage a\ncondition"
        case .sleepBetter: "sleep\nbetter"
        case .lessStress: "less\nstress"
        case .moreEnergy: "more\nenergy"
        }
    }

    /// The week card's place: under the title, 314pt as in Lull (shorter on small screens), a node a third of it.
    static func weekCard(_ k: OnboardingFrame) -> (top: CGFloat, height: CGFloat, node: CGFloat) {
        let top = k.underTitle + 16
        let height = min(k.compact ? 250 : 314, k.bottom(744) - 90 - top)
        return (top, height, (height - 40) / 3)
    }

    /// Each screen's ground: its photograph (Assets › Onboarding, from `client/scripts/onboarding-art.sh`), the
    /// gradient standing in for it, the two lights that wander over it, and a scrim for the all-set card.
    static func ground(for screen: Screen) -> OnboardingGround {
        switch screen {
        case .name:
            OnboardingGround(photo: "OnboardingEmber", stops: [0xF08A6E, 0xD2575E, 0x7A2649], a: rgba(255, 120, 90, 0.45), b: rgba(150, 40, 90, 0.4))
        case .birthday:
            OnboardingGround(photo: "OnboardingNight", stops: [0x2B3A6B, 0x7A2E3A, 0x15183A], a: rgba(220, 70, 50, 0.36), b: rgba(40, 60, 110, 0.5))
        case .sex:
            OnboardingGround(photo: "OnboardingAmber", stops: [0xE8894A, 0xB35A2C, 0x4A2622], a: rgba(255, 150, 70, 0.44), b: rgba(70, 40, 40, 0.5))
        case .body:
            OnboardingGround(photo: "OnboardingField", stops: [0x9CCB78, 0x4E8A45, 0x123A20], a: rgba(168, 214, 120, 0.42), b: rgba(8, 52, 22, 0.6))
        case .stage:
            OnboardingGround(photo: "OnboardingRose", stops: [0xF27A6A, 0xC24680, 0x5A1C6E], a: rgba(255, 120, 80, 0.42), b: rgba(120, 30, 110, 0.5))
        case .focus:
            OnboardingGround(photo: "OnboardingBlue", stops: [0x3F86FF, 0x1F4FD0, 0x0B1A66], a: rgba(40, 120, 255, 0.5), b: rgba(10, 30, 120, 0.55))
        case .health:
            OnboardingGround(photo: "OnboardingDusk", stops: [0xF2B38E, 0xC77D86, 0x5A4F86], a: rgba(255, 170, 120, 0.4), b: rgba(120, 120, 200, 0.42))
        case .reminders:
            OnboardingGround(photo: "OnboardingBokeh", stops: [0x8FA6E0, 0x5D6FB8, 0x2A2F5E], a: rgba(255, 190, 130, 0.32), b: rgba(80, 110, 200, 0.45))
        case .week:
            OnboardingGround(photo: "OnboardingPlum", stops: [0xF06A4E, 0xB2335E, 0x4A1240], a: rgba(255, 110, 60, 0.4), b: rgba(90, 20, 80, 0.5))
        case .done:
            OnboardingGround(photo: "OnboardingPlum", stops: [0xF06A4E, 0xB2335E, 0x4A1240], a: rgba(255, 110, 60, 0.2), b: rgba(40, 10, 30, 0.5),
                             scrim: rgba(8, 4, 6, 0.62))
        case .ready:
            // The last screen in Veya Health's lilac.
            OnboardingGround(photo: "OnboardingRose", stops: [0xE48AA0, 0xA26FD0, 0x3E2470], a: rgba(196, 182, 246, 0.45), b: rgba(120, 30, 110, 0.5))
        }
    }
}

// MARK: - Layout

/// The design's 393 × 852 points, scaled to the screen's width: positions near the top scale, positions near the
/// bottom keep their distance from it.
struct OnboardingFrame {
    let size: CGSize
    var width: CGFloat { size.width }
    var height: CGFloat { size.height }
    var scale: CGFloat { size.width / 393 }
    /// Shorter screens (iPhone SE): things sit closer and come shorter.
    var compact: Bool { size.height / max(size.width, 1) < 2.0 }
    func top(_ y: CGFloat) -> CGFloat { y * scale }
    func bottom(_ y: CGFloat) -> CGFloat { size.height - (852 - y) * scale }
    /// Just under a two-line title at y 150.
    var underTitle: CGFloat { top(150) + 100 }
}

/// A colour as the design writes it: rgba(255, 170, 120, .4).
func rgba(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) -> Color {
    Color(red: red / 255, green: green / 255, blue: blue / 255, opacity: alpha)
}

extension View {
    /// The design's frost: a white wash from 20% to 8%, a 1pt hairline at 20% and a 1pt highlight along the top.
    /// No live blur: the ground is already soft. Selected, a second wash at 26% fades in over 450ms.
    func frost<S: InsettableShape>(_ shape: S, selected: Bool = false, tint: (Color, Color)? = nil) -> some View {
        background {
            ZStack {
                shape.fill(LinearGradient(colors: [tint?.0 ?? .white.opacity(0.2), tint?.1 ?? .white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.fill(LinearGradient(colors: [.white.opacity(0.26), .white.opacity(0.1)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .opacity(selected ? 1 : 0)
                    .animation(.easeOut(duration: 0.45), value: selected)
            }
        }
        .overlay { shape.strokeBorder(.white.opacity(0.2), lineWidth: 1) }
        .overlay {
            shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.28), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.14)), lineWidth: 1)
        }
    }

    /// The design's entrance: fades in (700ms) and rises 18pt into place (900ms on .2 .8 .2 1), after `ms`.
    func arrive(_ ms: Double) -> some View {
        modifier(Arrive(delay: ms / 1000))
    }
}

private struct Arrive: ViewModifier {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || still ? 1 : 0)
            .animation(still ? nil : .easeOut(duration: 0.7).delay(delay + 0.12), value: shown)
            .offset(y: shown || still ? 0 : 18)
            .animation(still ? nil : .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.9).delay(delay + 0.12), value: shown)
            .onAppear { shown = true }
    }
}

// MARK: - Ground

struct OnboardingGround {
    let photo: String
    let stops: [UInt32]
    let a: Color
    let b: Color
    var scrim: Color? = nil
}

/// A screen's ground: the blurred photograph breathing (scale 1 to 1.1 and a small drift over 19s, there and back)
/// with two large soft lights in its colours wandering over it (23s and 29s). Still with Reduce Motion.
struct BlurredGround: View {
    let ground: OnboardingGround
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width / 393
            TimelineView(.animation(paused: still)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let breathe = still ? 0 : Self.wave(t, 19)
                let one = still ? 0 : Self.wave(t, 23)
                let two = still ? 0 : Self.wave(t + 9, 29)
                ZStack(alignment: .topLeading) {
                    picture
                        .frame(width: geo.size.width * 1.12, height: geo.size.height * 1.12)
                        .scaleEffect(1 + 0.1 * breathe)
                        .offset(x: -geo.size.width * 0.06 - 10 * s * breathe, y: -geo.size.height * 0.06 - 16 * s * breathe)
                    light(ground.a, x: -150, y: 80, p: one, s: s)
                    light(ground.b, x: 120, y: 420, p: two, s: s)
                    if let scrim = ground.scrim {
                        scrim
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .clipped()
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private var picture: some View {
        if let image = UIImage(named: ground.photo) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            LinearGradient(colors: ground.stops.map { Color(hex: $0) }, startPoint: .top, endPoint: .bottom)
        }
    }

    /// A 520pt soft light from its spot, along the design's path: out to (90, −60) at 1.15×, then to (30, 110) at 0.9×.
    private func light(_ color: Color, x: CGFloat, y: CGFloat, p: Double, s: CGFloat) -> some View {
        let q = p < 0.5 ? p * 2 : (p - 0.5) * 2
        let dx: Double = p < 0.5 ? 90 * q : 90 - 60 * q
        let dy: Double = p < 0.5 ? -60 * q : -60 + 170 * q
        let scale: Double = p < 0.5 ? 1 + 0.15 * q : 1.15 - 0.25 * q
        return Circle()
            .fill(RadialGradient(colors: [color, color.opacity(0)], center: .center, startRadius: 0, endRadius: 260 * s))
            .frame(width: 520 * s, height: 520 * s)
            .scaleEffect(scale)
            .offset(x: (x + CGFloat(dx)) * s, y: (y + CGFloat(dy)) * s)
    }

    /// There and back, easing at both ends, as CSS `ease-in-out alternate` plays it.
    static func wave(_ t: Double, _ period: Double) -> Double { (1 - cos(t / period * .pi)) / 2 }
}

// MARK: - Wheel

/// One column of the cylinder wheel.
struct WheelColumn {
    let name: String
    let labels: [String]
    let share: CGFloat
    var alignment: Alignment = .center
    var leading: CGFloat = 0
}

/// The wheel's motion, as the design tunes it by hand: each column eases to its target row with its own time
/// constant (`o += (t − o)(1 − e^(−dt/τ))`), runs only while something moves, and ticks once a row.
@MainActor
@Observable
final class WheelModel {
    struct Column {
        var o: Double
        var t: Double
        var tau: Double
        var last: Int
        var dragging: Bool
    }

    var columns: [Column]
    var moving = false
    /// Goes up once per row passed: the selection haptic.
    var tick = 0
    @ObservationIgnored let counts: [Int]
    /// Run once the wheel rests; true when it moved a column again (a day past the month's end, back to its last).
    @ObservationIgnored var settle: (@MainActor (WheelModel) -> Bool)?
    @ObservationIgnored private var lastTime: Date?
    @ObservationIgnored private var dragStart: [Double]
    @ObservationIgnored private var moved: [CGFloat]

    static let row: Double = 32

    init(values: [Int], counts: [Int]) {
        self.counts = counts
        columns = values.map { Column(o: Double($0), t: Double($0), tau: 100, last: $0, dragging: false) }
        dragStart = values.map(Double.init)
        moved = values.map { _ in 0 }
    }

    var values: [Int] { columns.indices.map(value) }

    func value(_ i: Int) -> Int { max(0, min(counts[i] - 1, Int(columns[i].t.rounded()))) }

    /// Straight to these rows, without moving.
    func place(_ values: [Int]) {
        for i in columns.indices where i < values.count {
            let v = Double(max(0, min(counts[i] - 1, values[i])))
            columns[i] = Column(o: v, t: v, tau: 100, last: Int(v), dragging: false)
        }
    }

    func aim(_ i: Int, to: Double, tau: Double = 100) {
        columns[i].t = max(0, min(Double(counts[i] - 1), to.rounded()))
        columns[i].tau = tau
        start()
    }

    func drag(_ i: Int, dy: CGFloat) {
        if !columns[i].dragging {
            columns[i].dragging = true
            dragStart[i] = columns[i].o
            moved[i] = 0
            start()
        }
        moved[i] = max(moved[i], abs(dy))
        var o = dragStart[i] - Double(dy) / Self.row
        let last = Double(counts[i] - 1)
        // Past either end it gives, at 35%.
        if o < 0 { o *= 0.35 }
        if o > last { o = last + (o - last) * 0.35 }
        columns[i].o = o
    }

    /// Let go: a tap brings that row to the band; a flick carries on (0.3s of its speed) and eases in, longer the
    /// further it goes.
    func release(_ i: Int, velocity: CGFloat, tap: CGFloat) {
        columns[i].dragging = false
        if moved[i] < 5 {
            aim(i, to: columns[i].o + max(-3, min(3, Double(tap) / Self.row)), tau: 120)
            return
        }
        let to = columns[i].o - Double(velocity) / Self.row * 0.3
        aim(i, to: to, tau: 90 + min(260, abs(to - columns[i].o) * 16))
    }

    func step(_ now: Date, still: Bool) {
        let dt: Double = lastTime.map { min(48, max(1, now.timeIntervalSince($0) * 1000)) } ?? 16
        lastTime = now
        var any = false
        for i in columns.indices {
            if columns[i].dragging {
                any = true
            } else {
                let k: Double = still ? 1 : 1 - exp(-dt / columns[i].tau)
                columns[i].o += (columns[i].t - columns[i].o) * k
                if abs(columns[i].t - columns[i].o) < 0.003 {
                    columns[i].o = columns[i].t
                } else {
                    any = true
                }
            }
            let row = Int(columns[i].o.rounded())
            if row != columns[i].last {
                columns[i].last = row
                tick += 1
            }
        }
        guard !any else { return }
        moving = false
        lastTime = nil
        _ = settle?(self)
    }

    private func start() {
        if !moving { lastTime = nil }
        moving = true
    }
}

/// The date wheel: columns of rows on a cylinder (18° a row, radius 100, fading 30% a row), a band across the
/// middle. Drag, flick (it carries on, then snaps), tap a row, or swipe up and down with VoiceOver.
struct CylinderWheel: View {
    let model: WheelModel
    let columns: [WheelColumn]
    var dimmed: @MainActor (Int, Int) -> Bool = { _, _ in false }
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.white.opacity(0.13))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.white.opacity(0.06), lineWidth: 1))
                    .frame(height: 34)
                    .accessibilityHidden(true)
                TimelineView(.animation(paused: !model.moving)) { timeline in
                    HStack(spacing: 0) {
                        ForEach(columns.indices, id: \.self) { i in
                            column(i, width: geo.size.width * columns[i].share, height: height)
                        }
                    }
                    .onChange(of: timeline.date) { _, now in model.step(now, still: still) }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: model.tick)
    }

    private func column(_ i: Int, width: CGFloat, height: CGFloat) -> some View {
        let spec = columns[i]
        let o = model.columns[i].o
        let last = model.counts[i] - 1
        let low = max(0, Int((o - 5).rounded(.down)))
        let high = max(low, min(last, Int((o + 5).rounded(.up))))
        return ZStack {
            ForEach(low...high, id: \.self) { j in
                let d = Double(j) - o
                let angle = d * 18 * Double.pi / 180
                if abs(angle) < Double.pi / 2 - 0.01 {
                    Text(spec.labels[j])
                        .font(Typography.numeral(22))
                        .foregroundStyle(.white.opacity(dimmed(i, j) ? 0.4 : 1))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: spec.alignment)
                        .padding(.leading, spec.leading)
                        .frame(height: WheelModel.row)
                        .scaleEffect(x: 1, y: max(0.01, cos(angle)))
                        .offset(y: 100 * sin(angle))
                        .opacity(max(0, 1 - abs(d) * 0.3))
                }
            }
        }
        .frame(width: width, height: height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in model.drag(i, dy: value.translation.height) }
                .onEnded { value in model.release(i, velocity: value.velocity.height, tap: value.startLocation.y - height / 2) }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spec.name)
        .accessibilityValue(spec.labels[model.value(i)])
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.aim(i, to: Double(model.value(i) + 1), tau: 90)
            case .decrement: model.aim(i, to: Double(model.value(i) - 1), tau: 90)
            @unknown default: break
            }
        }
    }
}

// MARK: - Drawings

/// The white disc with an arrow, beside a button's label.
struct ArrowDisc: View {
    var body: some View {
        ZStack {
            Circle().fill(.white)
            Path { path in
                path.move(to: CGPoint(x: 5.6, y: 9))
                path.addLine(to: CGPoint(x: 12, y: 9))
                path.move(to: CGPoint(x: 9.4, y: 6.2))
                path.addLine(to: CGPoint(x: 12.2, y: 9))
                path.addLine(to: CGPoint(x: 9.4, y: 11.8))
            }
            .stroke(Color(hex: 0x1A1214), style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}

/// The check on the last screen's tile, in Veya Health's purple.
private struct ReadyTile: View {
    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.9)).frame(width: 30, height: 30)
            Path { path in
                path.move(to: CGPoint(x: 11.6, y: 18.6))
                path.addLine(to: CGPoint(x: 16, y: 23))
                path.addLine(to: CGPoint(x: 24.6, y: 13.6))
            }
            .stroke(Color(hex: 0x5E4BB0), style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
            .frame(width: 36, height: 36)
        }
    }
}

/// "Your first week": the line fills from today down over 1.6s (white to orange) and the three nodes light in
/// turn: a big glowing white ring, an orange dot, a small dim dot.
private struct WeekCard: View {
    let nodeHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var lit = false

    private let nodes = [
        ("today: your Health Profile", "It starts from what you just told us and fills in with every record you add."),
        ("your first report: read for you", "Scan a lab report or prescription. Veya Health reads it and links it to the rest."),
        ("every day: what's due", "Medicines, checks and goals for the day, together on Today."),
    ]

    var body: some View {
        let on = lit || still
        ZStack(alignment: .topLeading) {
            Capsule()
                .fill(.white.opacity(0.16))
                .overlay(alignment: .top) {
                    LinearGradient(colors: [.white, Color(hex: 0xFF9A6A), rgba(255, 140, 110, 0.4)], startPoint: .top, endPoint: .bottom)
                        .scaleEffect(x: 1, y: on ? 1 : 0.001, anchor: .top)
                        .animation(still ? nil : .timingCurve(0.45, 0.1, 0.25, 1, duration: 1.6).delay(0.55), value: on)
                }
                .clipShape(Capsule())
                .frame(width: 3, height: nodeHeight * 2)
                .offset(x: 40.5, y: 38)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(nodes.enumerated()), id: \.offset) { i, node in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(node.0)
                            .font(Typography.subtext)
                        Text(node.1)
                            .font(Typography.caption)
                            .foregroundStyle(.white.opacity(0.66))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: 240, alignment: .leading)
                    .frame(height: nodeHeight, alignment: .topLeading)
                    .overlay(alignment: .topLeading) { dot(i, on: on).offset(x: -37, y: 1) }
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.leading, 70)
            .padding(.trailing, 22)
            .padding(.top, 30)
        }
        .frost(RoundedRectangle(cornerRadius: 30, style: .continuous), tint: (rgba(255, 230, 220, 0.24), rgba(255, 200, 190, 0.08)))
        .onAppear { lit = true }
    }

    private func dot(_ i: Int, on: Bool) -> some View {
        let fill: Color = !on ? .white.opacity(0.3) : i == 0 ? .white : i == 1 ? Color(hex: 0xFF8A4C) : rgba(255, 170, 150, 0.75)
        let ring: Color = !on || i == 2 ? .clear : i == 0 ? .white.opacity(0.22) : rgba(255, 138, 76, 0.25)
        let glow: Color = !on || i == 2 ? .clear : i == 0 ? .white.opacity(0.55) : rgba(255, 120, 60, 0.5)
        let scale: CGFloat = !on ? 0.6 : i == 0 ? 1.25 : i == 1 ? 1 : 0.75
        return Circle()
            .fill(fill)
            .frame(width: 16, height: 16)
            .background(Circle().fill(ring).frame(width: 26, height: 26))
            .shadow(color: glow, radius: 9)
            .scaleEffect(scale)
            .animation(still ? nil : .spring(duration: 0.5, bounce: 0.45).delay(0.5 + Double(i) * 0.42), value: on)
            .accessibilityHidden(true)
    }
}

/// The all-set card: light, radius 22, springing in; its check draws itself; OK along the bottom.
private struct AllSetCard: View {
    let onOK: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown = false

    private let ink = Color(hex: 0x1C1416)
    private let accent = Color(hex: 0x5E4BB0)

    var body: some View {
        let on = shown || still
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(Color(hex: 0xF2ECE9))
                Circle().strokeBorder(accent.opacity(0.35), lineWidth: 1.4)
                Path { path in
                    path.move(to: CGPoint(x: 13.5, y: 22.6))
                    path.addLine(to: CGPoint(x: 19.1, y: 28.2))
                    path.addLine(to: CGPoint(x: 30.5, y: 16))
                }
                .trim(from: 0, to: on ? 1 : 0)
                .stroke(accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .animation(still ? nil : .timingCurve(0.5, 0, 0.2, 1, duration: 0.6).delay(0.8), value: on)
            }
            .frame(width: 44, height: 44)
            .padding(.bottom, 10)
            .accessibilityHidden(true)
            Text("You're all set")
                .font(Typography.button)
                .foregroundStyle(ink)
            Text("Your Health Profile is ready")
                .font(Typography.subtext)
                .foregroundStyle(ink.opacity(0.68))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .padding(.horizontal, 12)
            Rectangle()
                .fill(ink.opacity(0.12))
                .frame(height: 1)
                .padding(.top, 18)
            Button(action: onOK) {
                Text("OK")
                    .font(Typography.button)
                    .foregroundStyle(accent)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 22)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(rgba(244, 238, 236, 0.92))
                .shadow(color: .black.opacity(0.4), radius: 30, y: 20)
        }
        .opacity(on ? 1 : 0)
        .scaleEffect(on ? 1 : 0.9)
        .animation(still ? nil : .spring(duration: 0.6, bounce: 0.35).delay(0.35), value: on)
        .sensoryFeedback(.success, trigger: shown)
        .accessibilityElement(children: .contain)
        .onAppear { shown = true }
    }
}
