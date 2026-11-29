import Inject
import SwiftData
import SwiftUI
import UserNotifications

/// Onboarding, after the first sign-in: the 8 answers that personalise the app
/// over 5 short screens (about a minute), then notifications, Apple Health, an
/// optional "add your medicines now", and the first Health Profile score.
/// Everything else waits in Edit profile. Answers save as you go, into the same
/// profile Edit profile uses. See DESIGN.md › Onboarding.
struct OnboardingView: View {
    /// Back from the first step: out of onboarding, to the welcome screen.
    var onLeave: () -> Void = {}
    /// Done; true when they chose to add medicines straight away.
    var onFinish: (_ addMedicines: Bool) -> Void = { _ in }

    enum Step: Int, CaseIterable { case you, basics, health, goals, finish }

    @ObserveInjection private var inject
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]

    @AppStorage(ProfileKeys.name) private var name = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @AppStorage(ProfileKeys.birthday) private var birthday: Double = 0
    @AppStorage(ProfileKeys.heightCm) private var heightCm = 0
    @AppStorage(ProfileKeys.weightKg) private var weightKg: Double = 0
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @AppStorage(ProfileKeys.watchConnected) private var watchConnected = false

    @State private var step: Step = .you
    @State private var forward = true
    @State private var details = HealthDetails()
    @State private var loaded = false
    @State private var sexChosen = false
    @State private var dob = Calendar.current.date(byAdding: .year, value: -30, to: .now) ?? .now
    @State private var conditionDraft = ""
    @State private var allergyDraft = ""
    @State private var notifications: UNAuthorizationStatus?
    @State private var addMedicines = false
    @State private var lastPeriod = Calendar.current.date(byAdding: .day, value: -14, to: .now) ?? .now
    @State private var lastPeriodSet = false
    /// The health and goals screens' carousels.
    @State private var healthPage: Int? = 0
    @State private var goalsPage: Int? = 0
    @State private var revealing = false
    @State private var shownScore = 0
    @FocusState private var nameFocused: Bool

    private let accent = Theme.Card.myHealth
    /// On the night: Drift's white words, and a dimmer white for the lines under them.
    static let nightInk = Color(hex: 0xF3F7F8)
    static let nightDim = Color(hex: 0xF3F7F8).opacity(0.66)

    /// Where the night is on each screen, in minutes from bedtime (Drift's 464-minute night): deep night with
    /// the moon on screen 1, the small hours, the last of the night, first colour, the sun coming up on 5.
    static func nightMinute(_ step: Step) -> Double {
        switch step {
        case .you: 60
        case .basics: 170
        case .health: 280
        case .goals: 380
        case .finish: 458
        }
    }

    private var canContinue: Bool {
        switch step {
        case .you: !name.trimmingCharacters(in: .whitespaces).isEmpty && sexChosen
        default: true
        }
    }

    private var skippable: Bool { step == .health || step == .goals }

    var body: some View {
        // Divided as the Finance app's onboarding is: an upper section (the back, the count and the bars over
        // Drift's landscape, its moment of the night moving on with each screen) and, under it, the screen's
        // questions and Continue on a plain sheet with 32pt top corners, in the night's own ground colour.
        ZStack {
            GeometryReader { proxy in
                // The upper section: about a third of the screen (180–290pt), folding to its bar while typing.
                let tall: CGFloat = proxy.size.height * 0.32
                let upper: CGFloat = nameFocused ? 96 : min(290, max(180, tall))
                let reach: CGFloat = upper + proxy.safeAreaInsets.top + 40
                ZStack(alignment: .top) {
                    // The landscape, from the top of the screen to 40pt under the sheet, so it shows past the
                    // sheet's round corners.
                    DriftLandscape(motion: .shared, framing: .card)
                        .frame(height: reach)
                        .clipped()
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)

                    VStack(spacing: 0) {
                        VStack(spacing: 0) {
                            topBar
                                .padding(.horizontal, ScreenLayout.margin)
                                .padding(.top, 8)
                            // In the room left under the bar, as the Finance app's readout sits there: Construct's
                            // pixel eyes in My Health's purple, the app's face, one pair for all five screens
                            // (they keep blinking and wandering from screen to screen). Gone while typing.
                            if !nameFocused {
                                PixelEyes(accent: accent, cell: 8)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .transition(.opacity.combined(with: .scale(scale: 0.8)))
                            }
                        }
                        .frame(height: upper, alignment: .top)

                        sheet
                    }
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.1), value: nameFocused)
            }

            if revealing {
                reveal
                    .transition(.opacity)
            }
        }
        // Drift's night (shared with the splash) moves on a moment per screen; the upper section shows it.
        .screenEntrance(.zoom)
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: step)
        .onAppear {
            load()
            DriftMotion.shared.hold(at: Self.nightMinute(step))
        }
        .onChange(of: step) { _, now in DriftMotion.shared.hold(at: Self.nightMinute(now)) }
        .onChange(of: details) { _, new in if loaded { detailsJSON = new.json } }
        .task { notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
        .enableInjection()
    }

    // MARK: Chrome

    /// The lower part: the step's questions scrolling on a plain sheet in the night's ground colour (moving
    /// with the night, as the landscape above it does), Continue at its foot.
    private var sheet: some View {
        let ground = DriftPalette.at(Self.nightMinute(step)).land
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    content
                        .id(step)
                        .transition(.asymmetric(
                            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
                        ))
                }
                .foregroundStyle(Self.nightInk)
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.top, 28)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous))

            bottomBar(ground)
        }
        .background(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
                .fill(ground)
                .overlay(
                    UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.14), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.08)), lineWidth: 1)
                )
                .ignoresSafeArea(edges: .bottom)
                .animation(.easeInOut(duration: 1.2), value: step)
        }
    }

    private var topBar: some View {
        VStack(spacing: 14) {
            HStack {
                Button(action: back) {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(step == .you ? "Back to the welcome screen" : "Back")
                // Balances the sound button on the right, so the count stays centred.
                Color.clear.frame(width: 44, height: 44).accessibilityHidden(true)
                Spacer()
                Text("\(step.rawValue + 1) of \(Step.allCases.count)")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Self.nightDim)
                    .contentTransition(.numericText())
                Spacer()
                Button("Skip") { advance() }
                    .font(Typography.subtext)
                    .fontWeight(.semibold)
                    .foregroundStyle(accent)
                    .frame(width: 44, height: 44, alignment: .trailing)
                    .opacity(skippable ? 1 : 0)
                    .disabled(!skippable)
                // Mute / unmute the music, carried on from the splash: at the far right, its circle's edge on
                // the margin.
                SoundToggle()
                    .padding(.trailing, -3)
            }
            .foregroundStyle(Self.nightInk)
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { item in
                    Capsule()
                        .fill(item.rawValue <= step.rawValue ? accent : Self.nightInk.opacity(0.1))
                        .frame(height: 5)
                }
            }
            .animation(.snappy, value: step)
            .accessibilityHidden(true)
        }
    }

    private func bottomBar(_ ground: Color) -> some View {
        AsyncButton(
            label: step == .finish ? "See my Health Profile" : "Continue",
            symbol: step == .finish ? "sparkles" : "arrow.right",
            tone: canContinue ? Self.nightInk : Self.nightInk.opacity(0.25),
            ink: Color(hex: 0x111216),
            instant: true,
            showsLine: false
        ) {
            if step == .finish { startReveal() } else { advance() }
        }
        .frame(maxWidth: .infinity)
        .missingInput(canContinue ? nil : (name.trimmingCharacters(in: .whitespaces).isEmpty ? "Type your name." : "Choose your sex."))
        .padding(.horizontal, ScreenLayout.margin)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(LinearGradient(colors: [ground.opacity(0), ground], startPoint: .top, endPoint: .center).padding(.top, -24).ignoresSafeArea())
    }

    private func heading(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Headings are one line: a line break in the title would cut it off with "…".
            Text(title.replacingOccurrences(of: "\n", with: " "))
                .font(Typography.heading)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(detail)
                .font(Typography.subtext)
                .foregroundStyle(Self.nightDim)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Cards side by side, one at a time at the full width (paging), all as tall as the tallest, on dark
    /// glass; under them the bar from Today's carousel (back, the card's name and place, next). As in Edit
    /// profile's Health and Lifestyle tabs.
    private func cardCarousel<Card: View>(_ titles: [String], page: Binding<Int?>, @ViewBuilder card: @escaping (Int) -> Card) -> some View {
        let at = min(max(page.wrappedValue ?? 0, 0), titles.count - 1)
        return VStack(spacing: 12) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<titles.count, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 0) { card(i) }
                            .padding(.horizontal, 14)
                            .padding(.bottom, 16)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .nightGlass(radius: 22)
                            .containerRelativeFrame(.horizontal)
                            .id(i)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: page)
            .scrollIndicators(.hidden)
            .sensoryFeedback(.selection, trigger: at)

            CardArcBar(
                title: "\(titles[at]) · \(at + 1) of \(titles.count)",
                color: accent,
                id: titles[at],
                canTurn: true,
                onPrevious: { withAnimation(.snappy) { page.wrappedValue = max(0, at - 1) } },
                onNext: { withAnimation(.snappy) { page.wrappedValue = min(titles.count - 1, at + 1) } },
                words: Self.nightDim
            )
        }
    }

    private func label(_ text: String, why: String? = nil, top: CGFloat = 24) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text)
                .font(Typography.eyebrow)
                .eyebrowStyle()
                .foregroundStyle(Self.nightDim)
            Spacer(minLength: 8)
            if let why {
                Text(why)
                    .font(Typography.caption)
                    .foregroundStyle(accent.opacity(0.85))
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, top)
        .padding(.bottom, 10)
    }

    // MARK: Steps

    @ViewBuilder
    private var content: some View {
        switch step {
        case .you: youStep
        case .basics: basicsStep
        case .health: healthStep
        case .goals: goalsStep
        case .finish: finishStep
        }
    }

    private var youStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            // "Welcome to" over the splash's wordmark: VEYAWELL in clay (Construct's script over, the heavy word
            // only), My Health's purple, 180pt wide, as on the splash.
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Welcome to")
                        .font(Typography.heading)
                        .fixedSize(horizontal: false, vertical: true)
                    ScriptOver(word: "VEYAWELL", scripts: [], tone: accent, clay: true)
                        .frame(width: 180)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Welcome to Veyawell")
                .accessibilityAddTraits(.isHeader)
                Text("A few questions so everything fits you: about a minute, and it all stays private to your account.")
                    .font(Typography.subtext)
                    .foregroundStyle(Self.nightDim)
                    .fixedSize(horizontal: false, vertical: true)
            }

            label("What should we call you?")
            TextField("Your first name", text: $name)
                .font(Typography.cardTitle)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($nameFocused)
                .submitLabel(.done)
                .padding(.horizontal, 18)
                .frame(height: 62)
                .nightGlass(radius: 20)

            label("Sex at birth", why: "Lab ranges · Workouts")
            HStack(spacing: 12) {
                ForEach(Gender.allCases) { option in
                    let isOn = sexChosen && genderRaw == option.rawValue && details.sex != .unsaid
                    Button {
                        withAnimation(.spring(duration: 0.4, bounce: 0.3)) {
                            genderRaw = option.rawValue
                            if details.sex != BiologicalSex(rawValue: option.rawValue) {
                                // A new answer: Women's and Men's health follow it again (on for her, on for him).
                                details.womensHealthOn = nil
                                details.mensHealthOn = nil
                            }
                            details.sex = BiologicalSex(rawValue: option.rawValue)
                            sexChosen = true
                        }
                    } label: {
                        VStack(spacing: 8) {
                            MemojiAvatar(gender: option, size: 84, plain: true)
                                .scaleEffect(isOn ? 1.08 : 1)
                            Text(option == .male ? "Male" : "Female")
                                .font(Typography.subtext)
                                .fontWeight(.semibold)
                                .foregroundStyle(isOn ? accent : Self.nightInk)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(isOn ? Theme.Card.myHealth.opacity(0.25) : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(isOn ? accent : .clear, lineWidth: 2.5))
                    }
                    .buttonStyle(CardButtonStyle())
                    .accessibilityLabel(option == .male ? "Male" : "Female")
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            chip("Prefer not to say", isOn: sexChosen && details.sex == .unsaid) {
                if details.sex != .unsaid {
                    details.womensHealthOn = nil
                    details.mensHealthOn = nil
                }
                details.sex = .unsaid
                sexChosen = true
            }
            .padding(.top, 10)
            Text("Your memoji is picked from this. With \"Prefer not to say\", your avatar is your initial.")
                .font(Typography.caption)
                .foregroundStyle(Self.nightDim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
    }

    private var basicsStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("The basics", "What's normal for you depends on these.")

            // As in Edit profile: the age, worked out from the date picked.
            label("Date of birth · \(ProfileEditSheet.ageLine(dob))", why: "Every range and goal")
            DotDatePicker(selection: $dob, in: Date.distantPast...Date.now, accent: accent, ink: Self.nightInk)
                .padding(16)
                .nightGlass(radius: 22)
                .onChange(of: dob) { _, new in birthday = new.timeIntervalSince1970 }

            label("Height and weight", why: "Workouts · Goals")
            VStack(spacing: 0) {
                // Construct's time ruler, as in Edit profile: drag the ruler to your height and weight.
                measure("Height", heightCm > 0 ? "\(heightCm) cm" : "Drag the ruler")
                    .padding(.top, 14)
                ValueRuler(value: heightCm > 0 ? Double(heightCm) : nil, range: 120...220, resting: 170,
                           scale: .centimetres, unit: "cm", label: "Height", ink: Self.nightInk) { cm in
                    heightCm = Int(cm.rounded())
                }
                .padding(.top, 10)
                .padding(.bottom, 14)
                Divider().overlay(Self.nightInk.opacity(0.06))
                measure("Weight", weightKg > 0 ? "\(weightKg.formatted(.number.precision(.fractionLength(0...1)))) kg" : "Drag the ruler")
                    .padding(.top, 14)
                ValueRuler(value: weightKg > 0 ? weightKg : nil, range: 30...200, resting: 70,
                           scale: .kilos, unit: "kg", label: "Weight", ink: Self.nightInk) { kg in
                    weightKg = kg
                }
                .padding(.top, 10)
                .padding(.bottom, 14)
                if heightCm > 0, weightKg > 0 {
                    let bmi = weightKg / pow(Double(heightCm) / 100, 2)
                    Divider().overlay(Self.nightInk.opacity(0.06))
                    measure("BMI", "\(bmi.formatted(.number.precision(.fractionLength(1)))) · \(UserProfile.band(bmi: bmi))")
                        .padding(.vertical, 12)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 16)
            .nightGlass(radius: 22)
            .animation(.snappy, value: heightCm > 0 && weightKg > 0)
        }
    }

    private var healthStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Your health", "So your Health Profile, workouts and Care+ know what to watch.")

            // As in Edit profile's Health tab: the questions as a carousel of cards, one at a time.
            cardCarousel(["Any conditions?", "Allergic to any medicine?"], page: $healthPage) { i in
                if i == 0 {
                    label("Any conditions?", why: "Workouts · Goals · Care+", top: 16)
                    listWithOwn(
                        HealthCondition.allCases.filter { $0 != .pcos || details.sex != .male }.map { Option(id: $0.rawValue, title: $0.title) },
                        isOn: { id in details.conditions?.contains { $0.rawValue == id } ?? false },
                        none: details.conditions?.isEmpty == true && (details.otherConditions ?? []).isEmpty,
                        own: details.otherConditions ?? [],
                        draft: $conditionDraft,
                        placeholder: "Something else",
                        onNone: {
                            details.conditions = details.conditions?.isEmpty == true ? nil : []
                            if details.conditions != nil { details.otherConditions = nil }
                        },
                        onToggle: { id in
                            guard let item = HealthCondition(rawValue: id) else { return }
                            var set = details.conditions ?? []
                            if set.contains(item) { set.remove(item) } else { set.insert(item) }
                            details.conditions = set.isEmpty ? nil : set
                        },
                        onAdd: { text in
                            if details.conditions?.isEmpty == true { details.conditions = nil }
                            details.otherConditions = (details.otherConditions ?? []) + [text]
                        },
                        onRemove: { text in
                            let list = (details.otherConditions ?? []).filter { $0 != text }
                            details.otherConditions = list.isEmpty ? nil : list
                        }
                    )
                } else {
                    label("Allergic to any medicine?", why: "Medicines · Care+", top: 16)
                    let quick = ["Penicillin", "Sulfa drugs", "Aspirin", "Ibuprofen and NSAIDs", "Cephalosporins"]
                    listWithOwn(
                        quick.map { Option(id: $0, title: $0) },
                        isOn: { id in details.medicineAllergies?.contains(id) ?? false },
                        none: details.medicineAllergies?.isEmpty == true,
                        own: (details.medicineAllergies ?? []).filter { !quick.contains($0) },
                        draft: $allergyDraft,
                        placeholder: "Another medicine",
                        onNone: { details.medicineAllergies = details.medicineAllergies?.isEmpty == true ? nil : [] },
                        onToggle: { id in
                            var list = details.medicineAllergies ?? []
                            if list.contains(id) { list.removeAll { $0 == id } } else { list.append(id) }
                            details.medicineAllergies = list.isEmpty ? nil : list
                        },
                        onAdd: { text in details.medicineAllergies = (details.medicineAllergies ?? []) + [text] },
                        onRemove: { text in
                            let list = (details.medicineAllergies ?? []).filter { $0 != text }
                            details.medicineAllergies = list.isEmpty ? nil : list
                        }
                    )
                }
            }
            .padding(.top, 24)
            Text("VeyaWell warns you when a medicine you add or get prescribed matches one of these.")
                .font(Typography.caption)
                .foregroundStyle(Self.nightDim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
    }

    private var goalsStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("What matters\nto you", "Care+ suggests these first, and your workout plan starts from them.")

            // As in Edit profile's Lifestyle tab: a carousel of cards, one at a time.
            cardCarousel(["Main focus, up to 2", "How active are you?"], page: $goalsPage) { i in
                if i == 0 {
                    label("Main focus, up to 2", why: "Workouts · Goals", top: 16)
                    FlowLayout(spacing: 8) {
                        ForEach(HealthFocus.allCases) { focus in
                            let isOn = (details.focus ?? []).contains(focus)
                            chip(focus.title, isOn: isOn, symbol: focus.symbol) {
                                var list = details.focus ?? []
                                if isOn { list.removeAll { $0 == focus } } else {
                                    list.append(focus)
                                    if list.count > 2 { list.removeFirst() }
                                }
                                details.focus = list.isEmpty ? nil : list
                            }
                        }
                    }
                } else {
                    label("How active are you?", why: "Workouts · Goals", top: 16)
                    VStack(spacing: 8) {
                        ForEach(ActivityLevel.allCases) { level in
                            let isOn = details.activity == level
                            Button { details.activity = isOn ? nil : level } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(level.title)
                                            .font(Typography.subtext)
                                            .fontWeight(.semibold)
                                        Text(level.detail)
                                            .font(Typography.caption)
                                            .foregroundStyle(isOn ? Color.white.opacity(0.8) : Self.nightDim)
                                    }
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 8)
                                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                        .font(Typography.button)
                                }
                                .foregroundStyle(isOn ? Color.white : Self.nightInk)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .background(isOn ? accent : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            }
                            .buttonStyle(CardButtonStyle())
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                        }
                    }
                }
            }
            .padding(.top, 24)

            // By sex at birth: Women's health for a woman, Men's health for a man; with "Prefer not to say",
            // both, each behind its own switch. Never the other one's section.
            if details.sex == .male || details.sex == .unsaid {
                mensHealthSection
            }

            if details.sex == .female || details.sex == .unsaid {
                label("Women's health", why: "Cycle · Pregnancy · Screenings")
                if details.sex != .female {
                    Toggle(isOn: Binding(get: { details.womensHealthOn ?? false }, set: { details.womensHealthOn = $0 })) {
                        Text("Track periods, pregnancy or menopause")
                            .font(Typography.subtext)
                    }
                    .tint(Theme.good)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .nightGlass(radius: 18)
                    .padding(.bottom, 10)
                }
                if details.womensHealthOn ?? (details.sex == .female) {
                    Text("Where are you right now?")
                        .font(Typography.subtext)
                        .fontWeight(.semibold)
                        .padding(.bottom, 8)
                    // The ink-drop chips (`GlidePicker`), as on Lab Reports and Prescriptions.
                    GlidePicker(LifeStage.allCases, selected: details.lifeStage, margin: 0, again: .clear, words: Self.nightInk.opacity(0.7)) { stage in
                        details.lifeStage = stage
                    } chip: { stage in
                        .plain(stage.title, color: accent, symbol: stage.symbol)
                    }
                    switch details.lifeStage ?? .notApplicable {
                    case .periods, .trying, .perimenopause:
                        onboardingDate("When did your last period start?", range: (Calendar.current.date(byAdding: .day, value: -90, to: .now) ?? .now)...Date.now, value: $lastPeriod)
                    case .pregnant:
                        onboardingDate("When's your baby due?", range: Date.now...(Calendar.current.date(byAdding: .day, value: 290, to: .now) ?? .now), value: Binding(get: { details.dueDate ?? (Calendar.current.date(byAdding: .day, value: 140, to: .now) ?? .now) }, set: { details.dueDate = $0 }))
                    case .postpartum:
                        onboardingDate("When was your baby born?", range: (Calendar.current.date(byAdding: .year, value: -2, to: .now) ?? .now)...Date.now, value: Binding(get: { details.babyBorn ?? .now }, set: { details.babyBorn = $0 }))
                    default:
                        EmptyView()
                    }
                    Text("Your cycle and body logs are private to your account and encrypted, and notifications about them are discreet.")
                        .font(Typography.caption)
                        .foregroundStyle(Self.nightDim)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
            }

            fitnessSection
        }
    }

    /// My Fitness: off unless turned on here (or later in Profile). With it on, the goal, so the calorie and
    /// protein targets and the workout plan start from it. See DESIGN.md › My Fitness.
    @ViewBuilder
    private var fitnessSection: some View {
        label("My Fitness", why: "Workouts · Food · Weight")
        Toggle(isOn: Binding(get: { details.fitnessOn ?? false }, set: { on in
            details.fitnessOn = on
            if on, details.fitnessGoal == nil {
                let focus = details.focus ?? []
                details.fitnessGoal = focus.contains(.loseWeight) ? .loseFat : focus.contains(.getStronger) ? .buildMuscle : .keepFit
            }
        })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Track workouts, food and weight")
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Adds My Fitness next to My Health. Turn it on or off any time in Profile.")
                    .font(Typography.caption)
                    .foregroundStyle(Self.nightDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Theme.good)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .nightGlass(radius: 18)
        if details.fitnessOn == true {
            Text("Your fitness goal")
                .font(Typography.subtext)
                .fontWeight(.semibold)
                .padding(.top, 14)
                .padding(.bottom, 8)
            VStack(spacing: 8) {
                ForEach(FitnessGoal.allCases) { goal in
                    FitnessGoalRow(goal: goal, isOn: details.fitnessGoal == goal, ink: Self.nightInk, dim: Self.nightDim, accent: accent, ground: Color.white.opacity(0.1)) {
                        details.fitnessGoal = goal
                    }
                }
            }
            Text("Your calorie and protein targets are worked out from your height, weight, age and activity. You can change them in My Fitness.")
                .font(Typography.caption)
                .foregroundStyle(Self.nightDim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
    }

    /// Men's health: on by default for a man (a switch for "Prefer not to say"), then the one question it
    /// needs, as in Edit profile's Men-friendly.
    @ViewBuilder
    private var mensHealthSection: some View {
        label("Men's health", why: "Heart · Prostate · Screenings")
        if details.sex != .male {
            Toggle(isOn: Binding(get: { details.mensHealthOn ?? false }, set: { details.mensHealthOn = $0 })) {
                Text("Track heart, prostate and men's screenings")
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(Theme.good)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .nightGlass(radius: 18)
            .padding(.bottom, 10)
        }
        if details.mensHealthOn ?? (details.sex == .male) {
            Toggle(isOn: Binding(get: { details.prostateFamily ?? false }, set: { details.prostateFamily = $0 })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Father or brother had prostate cancer")
                        .font(Typography.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Starts the PSA talk at 45 instead of 50.")
                        .font(Typography.caption)
                        .foregroundStyle(Self.nightDim)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.good)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .nightGlass(radius: 18)
            Text("Your men's health logs are private to your account and encrypted, and notifications about them are discreet.")
                .font(Typography.caption)
                .foregroundStyle(Self.nightDim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
    }

    private var finishStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading("Almost there", "Two permissions, and you're in. You can change both later in Profile.")

            permission(
                symbol: "bell.badge.fill",
                tint: Theme.Metric.orange,
                title: "Notifications",
                detail: "So medicine reminders and check alerts reach you.",
                done: notifications == .authorized || notifications == .provisional,
                action: notifications == .denied ? "Open Settings" : "Allow"
            ) {
                if notifications == .denied {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } else {
                    Task {
                        _ = await MedicationReminders.requestPermission()
                        notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                    }
                }
            }
            .padding(.top, 22)

            permission(
                symbol: "heart.fill",
                tint: Theme.Metric.red,
                title: "Apple Health",
                detail: "So sleep, steps and heart rate are yours. Until it's fully connected, VeyaWell shows sample numbers.",
                done: watchConnected,
                action: "Connect"
            ) {
                withAnimation(.snappy) { watchConnected = true }
            }
            .padding(.top, 10)

            // Optional: medicines now.
            Button { withAnimation(.snappy) { addMedicines.toggle() } } label: {
                HStack(spacing: 14) {
                    Image(systemName: "pills.fill")
                        .font(Typography.subtext)
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Theme.Card.medicines, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Add your medicines now?")
                            .font(Typography.button)
                        Text("Takes a minute, and makes Today and your reminders work from day one.")
                            .font(Typography.caption)
                            .foregroundStyle(Self.nightDim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 6)
                    Image(systemName: addMedicines ? "checkmark.circle.fill" : "circle")
                        .font(Typography.cardTitle)
                        .foregroundStyle(addMedicines ? Theme.good : Self.nightDim.opacity(0.5))
                }
                .foregroundStyle(Self.nightInk)
                .padding(16)
                .nightGlass(radius: 22)
            }
            .buttonStyle(CardButtonStyle())
            .padding(.top, 22)
            .accessibilityAddTraits(addMedicines ? .isSelected : [])

            Text("Everything else (family history, injuries, sleep times, diet) is in Edit profile whenever you're ready.")
                .font(Typography.caption)
                .foregroundStyle(Self.nightDim)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 16)
        }
    }

    private func onboardingDate(_ title: String, range: ClosedRange<Date>, value: Binding<Date>) -> some View {
        DotDateField(
            title: title,
            selection: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; lastPeriodSet = true }),
            range: range,
            accent: accent,
            ink: Self.nightInk,
            placeholder: lastPeriodSet ? nil : "Pick a day"
        )
            .padding(.horizontal, 16)
            .nightGlass(radius: 18)
            .padding(.top, 12)
    }

    private func permission(symbol: String, tint: Color, title: String, detail: String, done: Bool, action: String, perform: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(Typography.subtext)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.button)
                Text(detail)
                    .font(Typography.caption)
                    .foregroundStyle(Self.nightDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if done {
                Image(systemName: "checkmark.circle.fill")
                    .font(Typography.cardTitle)
                    .foregroundStyle(Theme.good)
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel("Done")
            } else {
                AsyncButton(label: action, tone: Self.nightInk, ink: Color(hex: 0x111216), instant: true, showsLine: false, compact: true) {
                    perform()
                }
                .fixedSize()
            }
        }
        .padding(16)
        .nightGlass(radius: 22)
        .animation(.snappy, value: done)
    }

    // MARK: Reveal

    /// The first Health Profile score, counting up in its colour.
    private var reveal: some View {
        let profile = CrossProfile.build(notes: notes, documents: documents)
        let color = Theme.scoreColor(profile.score)
        return ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            VStack(spacing: 18) {
                Spacer()
                ZStack {
                    Circle().stroke(color.opacity(0.15), lineWidth: 14)
                    Circle()
                        .trim(from: 0, to: CGFloat(shownScore) / 100)
                        .stroke(color, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(shownScore)")
                            .font(Typography.numeral(64))
                            .contentTransition(.numericText(value: Double(shownScore)))
                        Text(profile.band)
                            .font(Typography.button)
                            .foregroundStyle(color)
                    }
                    UserAvatar(size: 46)
                        .offset(y: -128)
                }
                .frame(width: 210, height: 210)
                .padding(.top, 30)
                Text(name.isEmpty ? "Your Health Profile is ready" : "\(name), your Health\nProfile is ready")
                    .font(Typography.cardTitle)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(profile.insights.isEmpty
                     ? "It grows as you add records: every report, prescription and note is read against the rest, and against you."
                     : "\(profile.insights.count) connections so far, between your records and what you told us. Tap the score on the Health Profile to see how it's built.")
                    .font(Typography.subtext)
                    .foregroundStyle(Self.nightDim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 36)
                Spacer()
                AsyncButton(label: addMedicines ? "Add my medicines" : "Let's go", symbol: "arrow.right", tone: Self.nightInk, ink: Color(hex: 0x111216), instant: true, showsLine: false) {
                    onFinish(addMedicines)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 12)
            }
            .foregroundStyle(Self.nightInk)
        }
        .sensoryFeedback(.success, trigger: revealing)
    }

    private func startReveal() {
        withAnimation(.easeOut(duration: 0.3)) { revealing = true }
        let target = CrossProfile.build(notes: notes, documents: documents).score
        if reduceMotion {
            shownScore = target
            return
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(.spring(duration: 1.4, bounce: 0.1)) { shownScore = target }
        }
    }

    // MARK: Pieces

    private struct Option: Identifiable {
        let id: String
        let title: String
    }

    private func chip(_ title: String, isOn: Bool, symbol: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol { Image(systemName: symbol).font(Typography.caption) }
                Text(title)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(Typography.subtext)
            .foregroundStyle(isOn ? Color.white : Self.nightInk)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isOn ? accent : Color.white.opacity(0.1), in: Capsule())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// Chips with None, your own entries (tap to remove) and a field to add more.
    private func listWithOwn(
        _ items: [Option],
        isOn: @escaping (String) -> Bool,
        none: Bool,
        own: [String],
        draft: Binding<String>,
        placeholder: String,
        onNone: @escaping () -> Void,
        onToggle: @escaping (String) -> Void,
        onAdd: @escaping (String) -> Void,
        onRemove: @escaping (String) -> Void
    ) -> some View {
        let commit = {
            let text = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !own.contains(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) else { return }
            onAdd(text)
            draft.wrappedValue = ""
        }
        let empty = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 8) {
                chip("None", isOn: none, action: onNone)
                ForEach(items) { item in
                    chip(item.title, isOn: isOn(item.id)) { onToggle(item.id) }
                }
                ForEach(own, id: \.self) { entry in
                    chip(entry, isOn: true, symbol: "xmark") { onRemove(entry) }
                        .accessibilityHint("Removes it")
                }
            }
            HStack(spacing: 8) {
                TextField(placeholder, text: draft)
                    .font(Typography.subtext)
                    .submitLabel(.done)
                    .onSubmit(commit)
                Button(action: commit) {
                    Image(systemName: "plus")
                        .font(Typography.caption)
                        .fontWeight(.bold)
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(empty ? Self.nightDim.opacity(0.4) : accent, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(empty)
                .accessibilityLabel("Add")
            }
            .padding(.leading, 16)
            .padding(.trailing, 8)
            .frame(height: 50)
            .nightGlass(radius: 18)
        }
    }

    private func measure(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(Typography.subtext)
            Spacer()
            Text(value)
                .font(Typography.subtext)
                .foregroundStyle(Self.nightDim)
        }
    }

    // MARK: Moving

    private func load() {
        guard !loaded else { return }
        details = HealthDetails.decode(detailsJSON)
        sexChosen = details.sex != nil
        if birthday > 0 { dob = Date(timeIntervalSince1970: birthday) }
        loaded = true
        if name.isEmpty { nameFocused = true }
    }

    private func advance() {
        guard canContinue, let next = Step(rawValue: step.rawValue + 1) else { return }
        if step == .basics, birthday == 0 { birthday = dob.timeIntervalSince1970 }
        // The last period's start, as the first body log.
        if step == .goals, lastPeriodSet, let stage = details.lifeStage, stage.tracksCycle {
            let day = Calendar.current.startOfDay(for: lastPeriod)
            let existing = (try? context.fetch(FetchDescriptor<CycleEntry>())) ?? []
            if !existing.contains(where: { Calendar.current.isDate($0.day, inSameDayAs: day) }) {
                context.insert(CycleEntry(day: day, flow: .medium, symptoms: []))
                try? context.save()
                CycleCache.refresh(in: context)
            }
        }
        nameFocused = false
        forward = true
        withAnimation(.spring(duration: 0.45, bounce: 0.12)) { step = next }
    }

    private func back() {
        // On the first step, back leaves onboarding for the welcome screen.
        guard let previous = Step(rawValue: step.rawValue - 1) else { return onLeave() }
        forward = false
        withAnimation(.spring(duration: 0.45, bounce: 0.12)) { step = previous }
    }
}

private extension View {
    /// Dark glass for the night: a faint white wash and a faint white edge.
    func nightGlass(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Color.white.opacity(0.1), in: shape)
            .overlay(shape.strokeBorder(.white.opacity(0.16), lineWidth: 1))
    }
}
