import SwiftUI

/// Edit profile, in three subtabs: About you (name, memoji, sex, birthday, height,
/// weight, waist, blood group), Health (conditions, injuries, allergies, women's
/// health, family history) and Lifestyle (focus, activity, work, diet, smoking,
/// alcohol, sleep, care contacts). Everything saves as you go; only the name is
/// needed. Each field says what it tailors. See DESIGN.md › Profile & Settings.
struct ProfileEditSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    enum Tab: String, Hashable, Identifiable {
        case about, health, lifestyle
        var id: Self { self }
    }

    @Environment(\.dismiss) private var dismiss
    @AppStorage(ProfileKeys.name) private var name = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    /// Seconds since 1970; nil is "not set" (anyone born before 1970 is negative). See `Birthday`.
    @AppStorage(ProfileKeys.birthday) private var birthday: Double?
    @AppStorage(ProfileKeys.heightCm) private var heightCm = 0
    @AppStorage(ProfileKeys.weightKg) private var weightKg: Double = 0
    @AppStorage(ProfileKeys.bloodGroup) private var bloodGroup = ""
    @AppStorage(HealthDetails.key) private var detailsJSON = ""

    @State private var tab: Tab
    @State private var details = HealthDetails()
    @State private var loaded = false
    @State private var conditionDraft = ""
    /// The health carousel's card.
    @State private var healthPage: Int? = 0
    /// The lifestyle carousel's card.
    @State private var lifestylePage: Int? = 0
    @State private var medicineDraft = ""
    @State private var otherDraft = ""
    @State private var injuryDraft = ""
    @State private var familyDraft = ""
    @State private var focusDraft = ""
    @State private var dietDraft = ""
    @State private var workDraft = ""

    init(tab: Tab = .about) {
        _tab = State(initialValue: tab)
    }

    private var accent: Color { (photoTheme?.tone ?? Sky.myHealth.eyebrow) }

    /// "23 years old" (or "1 year old"), from a date of birth.
    static func ageLine(_ born: Date) -> String {
        let years = max(0, Day.calendar.dateComponents([.year], from: born, to: .now).year ?? 0)
        return "\(years) year\(years == 1 ? "" : "s") old"
    }

    private static let bloodGroups = ["A+", "A−", "B+", "B−", "AB+", "AB−", "O+", "O−"]
    private static let medicineAllergies = ["Penicillin", "Sulfa drugs", "Aspirin", "Ibuprofen and NSAIDs", "Cephalosporins"]
    private static let otherAllergies = ["Peanuts", "Tree nuts", "Shellfish", "Dairy", "Gluten", "Eggs", "Dust", "Pollen"]

    private var person: UserProfile {
        UserProfile(
            name: name,
            birthday: Birthday.stored(birthday),
            heightCm: heightCm > 0 ? heightCm : nil,
            weightKg: weightKg > 0 ? weightKg : nil,
            bloodGroup: bloodGroup.isEmpty ? nil : bloodGroup,
            details: details
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                SubTabs(selection: $tab, tabs: [
                    SubTab(value: .about, title: "About you"),
                    SubTab(value: .health, title: "Health"),
                    SubTab(value: .lifestyle, title: "Lifestyle"),
                ])
                .padding(.top, 18)

                Group {
                    switch tab {
                    case .about: aboutTab
                    case .health: healthTab
                    case .lifestyle: lifestyleTab
                    }
                }
                .padding(.top, 4)

                Text("All of this is private to your account and encrypted. Skip anything you'd rather not say.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 24)
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 24)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .skyBackground(.myHealth, entrance: .zoom)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .onAppear {
            guard !loaded else { return }
            details = UserProfile.resolvedDetails(detailsJSON, gender: genderRaw)
            loaded = true
        }
        .onChange(of: details) { _, new in detailsJSON = new.json }
    }

    // MARK: Header

    private var header: some View {
        let profile = self.person
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Edit profile")
                    .font(Typography.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Done") { dismiss() }
                    .font(Typography.button)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(profile.answered) of \(profile.checklist.count) answered")
                        .font(Typography.caption)
                    Spacer()
                    Text("\(Int((profile.completeness * 100).rounded()))%")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.Depth.metrics.light)
                }
                // Blue, as the ring on Profile (7 Dec): the photograph's cream bar on its cream track didn't show.
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.7))
                        Capsule().fill(Theme.Depth.metrics.light).frame(width: max(8, proxy.size.width * profile.completeness))
                    }
                }
                .frame(height: 8)
                .animation(.snappy, value: profile.answered)
                Text("The more you add, the better workouts, goals, challenges and Care+ fit you.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: About you

    private var aboutTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            field("Name") {
                TextField("Your name", text: $name)
                    .font(Typography.button)
                    .textInputAutocapitalization(.words)
                    .padding(.horizontal, 16)
                    .frame(height: 52)
                    .adaptiveGlass(radius: 18, shadow: false)
            }

            // One choice: the memoji is the sex at birth. "Prefer not to say"
            // shows the name's initial as the avatar and leaves sex out of lab
            // ranges and Care+.
            field("Sex at birth", usedBy: "Memoji · Lab ranges · Workouts") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        ForEach(Gender.allCases) { option in
                            let isOn = genderRaw == option.rawValue
                            let quiet = isOn && details.sex == .unsaid
                            Button {
                                genderRaw = option.rawValue
                                details.sex = BiologicalSex(rawValue: option.rawValue)
                            } label: {
                                VStack(spacing: 6) {
                                    MemojiAvatar(gender: option, size: 72, plain: true)
                                    Text(option == .male ? "Male" : "Female")
                                        .font(Typography.subtext)
                                        .foregroundStyle(isOn && !quiet ? accent : (photoTheme?.cream ?? Theme.ink))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(isOn ? Theme.Card.myHealth.opacity(quiet ? 0.12 : 0.25) : (photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.6)), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(isOn && !quiet ? accent : .clear, lineWidth: 2.5))
                            }
                            .buttonStyle(CardButtonStyle())
                            .accessibilityLabel(option == .male ? "Male" : "Female")
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                        }
                    }
                    chip("Prefer not to say", isOn: details.sex == .unsaid) {
                        details.sex = details.sex == .unsaid ? BiologicalSex(rawValue: genderRaw) : .unsaid
                    }
                    if details.sex == .unsaid {
                        HStack(spacing: 12) {
                            InitialAvatar(name: name, size: 40)
                            Text("Your avatar shows your initial instead, and lab ranges and Care+ won't assume a sex.")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.leading, 4)
                        .transition(.opacity)
                    }
                }
            }

            field("Date of birth", usedBy: "Goals · Care+") {
                // Once it's set, the row reads the age ("23 years old") beside the date.
                DotDateField(
                    title: Birthday.stored(birthday).map(Self.ageLine) ?? "Date of birth",
                    selection: Binding(
                        get: { Birthday.stored(birthday) ?? (Day.calendar.date(byAdding: .year, value: -30, to: .now) ?? .now) },
                        set: { Birthday.set($0) }
                    ),
                    // Veya Health is for adults: no date that makes the person under `Birthday.minimumAge`.
                    range: Birthday.earliest...(Day.calendar.date(byAdding: .year, value: -Birthday.minimumAge, to: .now) ?? .now),
                    accent: accent,
                    placeholder: Birthday.stored(birthday) == nil ? "Not set" : nil
                )
                .padding(.horizontal, 16)
                .adaptiveGlass(radius: 18, shadow: false)
            }

            field("Height and weight", usedBy: "Workouts · Goals") {
                VStack(spacing: 0) {
                    // Construct's time ruler as a ruler of centimetres and kilos: drag it, throw it, it settles on
                    // the nearest centimetre or half kilo; the value under the red needle.
                    measure("Height", heightCm > 0 ? "\(heightCm) cm" : "Not set")
                        .padding(.top, 14)
                    ValueRuler(value: heightCm > 0 ? Double(heightCm) : nil, range: Double(UserProfile.Limits.heightCm.lowerBound)...Double(UserProfile.Limits.heightCm.upperBound), resting: 170,
                               scale: .centimetres, unit: "cm", label: "Height") { cm in
                        heightCm = Int(cm.rounded())
                    }
                    .padding(.top, 10)
                    .padding(.bottom, 14)
                    Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                    measure("Weight", weightKg > 0 ? "\(weightKg.formatted(.number.precision(.fractionLength(0...1)))) kg" : "Not set")
                        .padding(.top, 14)
                    ValueRuler(value: weightKg > 0 ? weightKg : nil, range: UserProfile.Limits.weightKg, resting: 70,
                               scale: .kilos, unit: "kg", label: "Weight") { kg in
                        weightKg = kg
                    }
                    .padding(.top, 10)
                    .padding(.bottom, 14)
                    if let bmi = person.bmi {
                        Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                        VStack(alignment: .leading, spacing: 2) {
                            measure("BMI", "\(bmi.formatted(.number.precision(.fractionLength(1)))) · \(UserProfile.band(bmi: bmi))")
                            Text("Using Asian-Indian cut-offs, where healthy is 18.5 to 22.9. It can't tell muscle from fat, so it reads high for very muscular people.")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .fixedSize(horizontal: false, vertical: true)
                            if let caveat = person.bmiCaveat {
                                Text(caveat)
                                    .font(Typography.caption)
                                    .foregroundStyle(Theme.Metric.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 12)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 16)
                .adaptiveGlass(radius: 18, shadow: false)
            }

            field("Waist", usedBy: "Heart risk · Care+") {
                // Construct's day drum (agenda) as a measure dial: centimetres on the rim, the healthy range in
                // green and the heart-risk zone (from 90cm for men, 80cm for women) in orange, the needle fixed.
                let line = details.sex == .female ? 80 : 90
                VStack(spacing: 0) {
                    MeasureDrum(
                        value: details.waistCm,
                        range: 50...160,
                        resting: 85,
                        caption: "Around the belly button",
                        bands: [
                            MeasureBand(title: "Healthy", from: 50, to: Double(line), color: Theme.good),
                            MeasureBand(title: "Heart-risk zone", from: Double(line), to: 161, color: Theme.Metric.orange),
                        ],
                        detail: { cm in
                            cm < line
                                ? "Under \(line) cm is healthy for \(details.sex == .female ? "women" : "men")"
                                : (cm == line ? "On the \(line) cm line" : "\(cm - line) cm over the \(line) cm line")
                        }
                    ) { cm in
                        details.waistCm = cm
                    }
                    .padding(.top, 16)
                    .padding(.bottom, 12)
                    // A waist measured at a weigh-in can be taken as the profile's ("Not set" beside it, 18 Dec).
                    if details.waistCm == nil, let measured = FitnessCache.weights.last(where: { $0.waistCm != nil })?.waistCm {
                        Button("Use \(Int(measured.rounded())) cm from your last weigh-in") { details.waistCm = Int(measured.rounded()) }
                            .font(Typography.caption)
                            .foregroundStyle(accent)
                    }
                    if details.waistCm != nil {
                        Button("Clear") { details.waistCm = nil }
                            .font(Typography.caption)
                            .foregroundStyle(accent)
                            .padding(.bottom, 10)
                    }
                }
                .padding(.horizontal, 16)
                .adaptiveGlass(radius: 18, shadow: false)
            }

            field("Blood group", usedBy: "Emergencies") {
                // Construct's marble pick, as Mind's mood and the cycle log's bleeding: eight dips, A+ to O−, a
                // drop over each, the marble in blood red. Nothing is picked until you touch it.
                MarblePick(
                    options: Self.bloodGroups,
                    marks: Self.bloodGroups.map { _ in Text(Image(systemName: "drop.fill")) },
                    colors: Self.bloodGroups.map { _ in Theme.Metric.red },
                    selected: Self.bloodGroups.firstIndex(of: bloodGroup),
                    label: "Blood group",
                    // Smaller and shorter than the mood's: a 31pt marble, dips 48pt apart before scaling.
                    size: 0.7,
                    maxSpacing: 48
                ) { index in
                    bloodGroup = Self.bloodGroups[index]
                }
                .padding(.vertical, 6)
            }

            // Apple and Google, linked or with a Link button, so either opens this account on another iPhone.
            if SyncEngine.shared.isSignedIn {
                field("Sign-in", usedBy: "Opening your account") {
                    SignInLinks(accent: accent)
                }
            }
        }
    }

    // MARK: Health

    private var healthTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Conditions, injuries and the two kinds of allergy as a carousel of four cards (swipe, or the
            // arrows under it).
            healthCarousel

            field("Women-friendly", usedBy: "Goals · Checks · Plans · Challenges · Medicines · Labs") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: Binding(get: { details.womensHealthOn ?? (details.sex == .female) }, set: { details.womensHealthOn = $0 })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Women-friendly")
                                .font(Typography.subtext)
                            Text(details.sex == .female ? "Adds women's health across the app: cycle, pregnancy, menopause, screenings, and women's goals, plans and lab ranges. On for you by default." : "Adds women's health across the app, whoever you are: cycle, pregnancy, menopause, and women's goals, plans and lab ranges.")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Theme.good)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .adaptiveGlass(radius: 18, shadow: false)

                    if details.womensHealthOn ?? (details.sex == .female) {
                        GlidePicker(LifeStage.allCases, selected: details.lifeStage ?? legacyStage, margin: 0, again: .clear) { stage in
                            details.lifeStage = stage
                        } chip: { stage in
                            .plain(stage.title, color: accent, symbol: stage.symbol)
                        }
                        if (details.lifeStage ?? legacyStage) == .pregnant {
                            DotDateField(
                                title: "Due date",
                                selection: Binding(get: { details.dueDate ?? (Day.calendar.date(byAdding: .day, value: 140, to: .now) ?? .now) }, set: { details.dueDate = $0 }),
                                range: Day.calendar.startOfDay(for: .now)...(Day.calendar.date(byAdding: .day, value: 300, to: .now) ?? .now),
                                accent: accent,
                                placeholder: details.dueDate == nil ? "Not set" : nil
                            )
                                .padding(.horizontal, 16)
                                .adaptiveGlass(radius: 18, shadow: false)
                        }
                        if (details.lifeStage ?? legacyStage) == .postpartum {
                            DotDateField(
                                title: "Baby's birth date",
                                selection: Binding(get: { details.babyBorn ?? .now }, set: { details.babyBorn = $0 }),
                                range: (Day.calendar.date(byAdding: .year, value: -3, to: .now) ?? .now)...Date.now,
                                accent: accent,
                                placeholder: details.babyBorn == nil ? "Not set" : nil
                            )
                                .padding(.horizontal, 16)
                                .adaptiveGlass(radius: 18, shadow: false)
                        }
                        if [LifeStage.periods, .trying].contains(details.lifeStage ?? legacyStage ?? .periods) {
                            Text("Contraception")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .padding(.leading, 4)
                            GlidePicker(Contraception.allCases, selected: details.contraception, margin: 0, again: .clear) { option in
                                details.contraception = option
                            } chip: { option in
                                .plain(option.title, color: accent)
                            }
                        }
                    }
                }
            }

            field("Men-friendly", usedBy: "Goals · Checks · Plans · Challenges · Medicines · Labs") {
                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: Binding(get: { details.mensHealthOn ?? (details.sex == .male) }, set: { details.mensHealthOn = $0 })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Men-friendly")
                                .font(Typography.subtext)
                            Text(details.sex == .male ? "Adds men's health across the app: heart, prostate, mood, screenings, and men's goals, plans and lab ranges. On for you by default." : "Adds men's health across the app, whoever you are: heart, prostate, mood, screenings, and men's goals, plans and lab ranges.")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(Theme.good)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .adaptiveGlass(radius: 18, shadow: false)

                    if details.mensHealthOn ?? (details.sex == .male) {
                        Toggle(isOn: Binding(get: { details.prostateFamily ?? false }, set: { details.prostateFamily = $0 })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Father or brother had prostate cancer")
                                    .font(Typography.subtext)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("Starts the PSA talk at 45 instead of 50.")
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .tint(Theme.good)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .adaptiveGlass(radius: 18, shadow: false)
                    }
                }
            }

            field("Family history", usedBy: "Checks · Care+") {
                VStack(alignment: .leading, spacing: 8) {
                    multiOther(FamilyCondition.allCases, \.family, other: \.otherFamily, draft: $familyDraft, placeholder: "Another condition in the family") { $0.title }
                    Text("Parents, brothers or sisters.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .padding(.leading, 4)
                }
            }
        }
    }

    // MARK: Lifestyle

    private var lifestyleTab: some View {
        // Each lifestyle question is a card in a carousel, one at a time at the full width, as on Health.
        cardCarousel(Self.lifestyleCards, page: $lifestylePage) { lifestyleCard($0) }
            .padding(.top, 22)
    }

    private static let lifestyleCards = ["Main focus, up to 2", "How active you are", "Work", "Diet", "Smoking", "Alcohol", "Usual sleep", "Care contacts"]

    @ViewBuilder
    private func lifestyleCard(_ i: Int) -> some View {
        switch i {
        case 0:
            field("Main focus, up to 2", usedBy: "Workouts · Goals · Challenges", top: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    let customs = details.otherFocus ?? []
                    FlowLayout(spacing: 8) {
                        ForEach(HealthFocus.allCases) { focus in
                            let isOn = (details.focus ?? []).contains(focus)
                            chip(focus.title, isOn: isOn, symbol: focus.symbol) {
                                var list = details.focus ?? []
                                if isOn { list.removeAll { $0 == focus } } else { list.append(focus) }
                                setFocus(list, customs)
                            }
                        }
                        ForEach(customs, id: \.self) { custom in
                            chip(custom, isOn: true, symbol: "xmark") { setFocus(details.focus ?? [], customs.filter { $0 != custom }) }
                                .accessibilityHint("Removes it")
                        }
                    }
                    addField("Something else you're working on", text: $focusDraft) { text in
                        guard !customs.contains(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) else { return }
                        setFocus(details.focus ?? [], customs + [text])
                    }
                }
            }
        case 1:
            field("How active you are", usedBy: "Workouts · Goals", top: 16) {
                VStack(spacing: 8) {
                    ForEach(ActivityLevel.allCases) { level in
                        let isOn = details.activity == level
                        Button { details.activity = isOn ? nil : level } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(level.title)
                                        .font(Typography.subtext)
                                    Text(level.detail)
                                        .font(Typography.caption)
                                        .foregroundStyle(isOn ? (photoTheme?.deep ?? Color.white).opacity(0.8) : (photoTheme?.soft ?? Theme.subtle))
                                }
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 8)
                                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                    .font(Typography.button)
                            }
                            .foregroundStyle(isOn ? (photoTheme?.deep ?? Color.white) : (photoTheme?.cream ?? Theme.ink))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(isOn ? (photoTheme?.cream ?? accent) : (photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(CardButtonStyle())
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                    }
                }
            }
        case 2:
            field("Work", usedBy: "Workouts · Challenges", top: 16) {
                singleOther(WorkType.allCases, \.work, other: \.otherWork, draft: $workDraft, placeholder: "Something else, like shift work") { $0.title }
            }
        case 3:
            field("Diet", usedBy: "Goals · Care+", top: 16) {
                singleOther(Diet.allCases, \.diet, other: \.otherDiet, draft: $dietDraft, placeholder: "Something else, like keto") { $0.title }
            }
        case 4:
            field("Smoking", usedBy: "Challenges · Care+", top: 16) {
                single(Smoking.allCases, $details.smoking) { $0.title }
            }
        case 5:
            field("Alcohol", usedBy: "Challenges · Care+", top: 16) {
                single(Alcohol.allCases, $details.alcohol) { $0.title }
            }
        case 6:
            field("Usual sleep", usedBy: "Sleep goals · Challenges", top: 16) {
                if details.bedtime == nil || details.wakeTime == nil {
                    AsyncButton(label: "Add my sleep times", leadingSymbol: "moon.zzz.fill", tone: photoTheme?.cream ?? .white.opacity(0.75), ink: accent, instant: true, showsLine: false, compact: true) {
                        details.bedtime = details.bedtime ?? 23 * 60
                        details.wakeTime = details.wakeTime ?? 7 * 60
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    VStack(spacing: 0) {
                        DatePicker("Bedtime", selection: time(\.bedtime, default: 23 * 60), displayedComponents: .hourAndMinute)
                            .padding(.vertical, 8)
                        Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                        DatePicker("Wake up", selection: time(\.wakeTime, default: 7 * 60), displayedComponents: .hourAndMinute)
                            .padding(.vertical, 8)
                        if let window = person.sleepWindow {
                            Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                            HStack {
                                Text("\(HealthProfileEngine.hours(window)) in bed")
                                    .font(Typography.caption)
                                    .foregroundStyle(window < 7 ? Theme.Metric.orange : Theme.good)
                                Spacer()
                                Button("Clear") {
                                    details.bedtime = nil
                                    details.wakeTime = nil
                                }
                                .font(Typography.caption)
                                .foregroundStyle(accent)
                            }
                            .padding(.vertical, 12)
                        }
                    }
                    .font(Typography.subtext)
                    .tint(accent)
                    .padding(.horizontal, 16)
                    .adaptiveGlass(radius: 18, shadow: false)
                }
            }
        default:
            field("Care contacts", usedBy: "Optional", top: 16) {
                VStack(spacing: 0) {
                    contactField("Doctor's name", text: text(\.doctorName), phone: false)
                    Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                    contactField("Doctor's phone", text: text(\.doctorPhone), phone: true)
                    Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                    contactField("Emergency contact", text: text(\.emergencyName), phone: false)
                    Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06))
                    contactField("Emergency phone", text: text(\.emergencyPhone), phone: true)
                }
                .padding(.horizontal, 16)
                .adaptiveGlass(radius: 18, shadow: false)
            }
        }
    }

    /// The older single pregnancy answer, as a life stage.
    private var legacyStage: LifeStage? {
        switch details.womensHealth ?? WomensHealth.none {
        case .pregnant: .pregnant
        case .trying: .trying
        case .postpartum: .postpartum
        default: nil
        }
    }

    // MARK: Pieces

    // MARK: Carousels

    private static let healthCards = ["Conditions", "Injuries and body limits", "Medicine allergies", "Other allergies"]

    /// The four health lists as a carousel.
    private var healthCarousel: some View {
        cardCarousel(Self.healthCards, page: $healthPage) { healthCard($0) }
            .padding(.top, 22)
    }

    /// Cards side by side, one at a time at the full width (paging), all as tall as the tallest. Under them,
    /// the bar from Today's carousel: back, the card's name and place, next.
    private func cardCarousel<Card: View>(_ titles: [String], page: Binding<Int?>, @ViewBuilder card: @escaping (Int) -> Card) -> some View {
        let at = min(max(page.wrappedValue ?? 0, 0), titles.count - 1)
        return VStack(spacing: 12) {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<titles.count, id: \.self) { i in
                        card(i)
                            .padding(.horizontal, 14)
                            .padding(.bottom, 16)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .adaptiveGlass(radius: 22, shadow: false)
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
                onNext: { withAnimation(.snappy) { page.wrappedValue = min(titles.count - 1, at + 1) } }
            )
        }
    }

    @ViewBuilder
    private func healthCard(_ i: Int) -> some View {
        switch i {
        case 0:
            field("Conditions", usedBy: "Workouts · Goals · Care+", top: 16) {
                multiOther(HealthCondition.allCases.filter { $0 != .pcos || details.sex != .male }, \.conditions, other: \.otherConditions, draft: $conditionDraft, placeholder: "Something else") { $0.title }
            }
        case 1:
            field("Injuries and body limits", usedBy: "Workouts", top: 16) {
                multiOther(Injury.allCases, \.injuries, other: \.otherInjuries, draft: $injuryDraft, placeholder: "Another injury or limit") { $0.title }
            }
        case 2:
            field("Medicine allergies", usedBy: "Medicines · Care+", top: 16) {
                tags(Self.medicineAllergies, \.medicineAllergies, draft: $medicineDraft, placeholder: "Another medicine")
            }
        default:
            field("Other allergies", usedBy: "Care+", top: 16) {
                tags(Self.otherAllergies, \.otherAllergies, draft: $otherDraft, placeholder: "Another allergy")
            }
        }
    }

    /// A labelled field, with what it tailors on the right.
    private func field<Content: View>(_ title: String, usedBy: String? = nil, top: CGFloat = 22, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(Typography.eyebrow)
                    .eyebrowStyle()
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let usedBy {
                    Text(usedBy)
                        .font(Typography.caption)
                        .foregroundStyle(accent.opacity(0.85))
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Used for \(usedBy.replacingOccurrences(of: " · ", with: ", "))")
                }
            }
            .padding(.horizontal, 4)
            content()
        }
        .padding(.top, top)
    }

    private func chip(_ title: String, isOn: Bool, symbol: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(Typography.caption)
                }
                Text(title)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(Typography.subtext)
            .foregroundStyle(isOn ? (photoTheme?.deep ?? Color.white) : (photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(isOn ? (photoTheme?.cream ?? accent) : (photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: Capsule())
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// One answer; tapping it again clears it.
    private func single<Item: Hashable & Identifiable>(_ items: [Item], _ selection: Binding<Item?>, title: @escaping (Item) -> String) -> some View {
        // The ink-drop chips (`GlidePicker`), as on Lab Reports and Prescriptions.
        GlidePicker(items, selected: selection.wrappedValue, margin: 0, again: .clear) { item in
            selection.wrappedValue = item
        } chip: { item in
            .plain(title(item), color: accent)
        }
    }

    /// Any number of answers, None, your own entries (tap to remove) and a field
    /// to add more. None means none at all, so adding your own turns it off.
    private func multiOther<Item: Hashable & Identifiable>(_ items: [Item], _ path: WritableKeyPath<HealthDetails, Set<Item>?>, other: WritableKeyPath<HealthDetails, [String]?>, draft: Binding<String>, placeholder: String, title: @escaping (Item) -> String) -> some View {
        let others = details[keyPath: other] ?? []
        return VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 8) {
                chip("None", isOn: details[keyPath: path]?.isEmpty == true && others.isEmpty) {
                    details[keyPath: path] = details[keyPath: path]?.isEmpty == true ? nil : []
                    if details[keyPath: path] != nil { details[keyPath: other] = nil }
                }
                ForEach(items) { item in
                    chip(title(item), isOn: details[keyPath: path]?.contains(item) ?? false) {
                        toggle(item, in: path)
                    }
                }
                ForEach(others, id: \.self) { entry in
                    chip(entry, isOn: true, symbol: "xmark") { remove(entry, from: other) }
                        .accessibilityHint("Removes it")
                }
            }
            addField(placeholder, text: draft) { text in
                if details[keyPath: path]?.isEmpty == true { details[keyPath: path] = nil }
                add(text, to: other)
            }
        }
    }

    /// One answer from the list, or your own words instead (either clears the other).
    private func singleOther<Item: Hashable & Identifiable>(_ items: [Item], _ path: WritableKeyPath<HealthDetails, Item?>, other: WritableKeyPath<HealthDetails, String?>, draft: Binding<String>, placeholder: String, title: @escaping (Item) -> String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 8) {
                ForEach(items) { item in
                    let isOn = details[keyPath: path] == item
                    chip(title(item), isOn: isOn) {
                        details[keyPath: path] = isOn ? nil : item
                        details[keyPath: other] = nil
                    }
                }
                if let own = details[keyPath: other] {
                    chip(own, isOn: true, symbol: "xmark") { details[keyPath: other] = nil }
                        .accessibilityHint("Removes it")
                }
            }
            addField(placeholder, text: draft) { text in
                details[keyPath: path] = nil
                details[keyPath: other] = text
            }
        }
    }

    /// Up to two focuses across the list and your own; a third replaces the oldest.
    private func setFocus(_ presets: [HealthFocus], _ customs: [String]) {
        var presets = presets, customs = customs
        while presets.count + customs.count > 2 {
            if presets.count > customs.count || customs.isEmpty { presets.removeFirst() } else { customs.removeFirst() }
        }
        details.focus = presets.isEmpty ? nil : presets
        details.otherFocus = customs.isEmpty ? nil : customs
    }

    /// Quick picks, your own additions (tap to remove), None, and a field to add more.
    private func tags(_ quick: [String], _ path: WritableKeyPath<HealthDetails, [String]?>, draft: Binding<String>, placeholder: String) -> some View {
        let chosen = details[keyPath: path] ?? []
        let custom = chosen.filter { !quick.contains($0) }
        return VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 8) {
                chip("None", isOn: details[keyPath: path]?.isEmpty == true) {
                    details[keyPath: path] = details[keyPath: path]?.isEmpty == true ? nil : []
                }
                ForEach(quick, id: \.self) { item in
                    let isOn = chosen.contains(item)
                    chip(item, isOn: isOn) {
                        if isOn { remove(item, from: path) } else { add(item, to: path) }
                    }
                }
                ForEach(custom, id: \.self) { item in
                    chip(item, isOn: true, symbol: "xmark") { remove(item, from: path) }
                        .accessibilityHint("Removes it")
                }
            }
            addField(placeholder, text: draft) { add($0, to: path) }
        }
    }

    private func addField(_ placeholder: String, text: Binding<String>, onAdd: @escaping (String) -> Void) -> some View {
        let commit = {
            let trimmed = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            onAdd(trimmed)
            text.wrappedValue = ""
        }
        let empty = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: 8) {
            TextField(placeholder, text: text)
                .font(Typography.subtext)
                .textInputAutocapitalization(.sentences)
                .submitLabel(.done)
                .onSubmit(commit)
            Button(action: commit) {
                Image(systemName: "plus")
                    .font(Typography.caption)
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(empty ? (photoTheme?.soft ?? Theme.subtle).opacity(0.4) : accent, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(empty)
            .accessibilityLabel("Add")
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(height: 50)
        .adaptiveGlass(radius: 18, shadow: false)
    }

    private func contactField(_ title: String, text: Binding<String>, phone: Bool) -> some View {
        TextField(title, text: text)
            .font(Typography.subtext)
            .keyboardType(phone ? .phonePad : .default)
            .textContentType(phone ? .telephoneNumber : .name)
            .textInputAutocapitalization(phone ? .never : .words)
            .frame(height: 50)
    }

    private func measure(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(Typography.subtext)
            Spacer()
            Text(value)
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Editing

    private func toggle<Item: Hashable>(_ item: Item, in path: WritableKeyPath<HealthDetails, Set<Item>?>) {
        var set = details[keyPath: path] ?? []
        if set.contains(item) { set.remove(item) } else { set.insert(item) }
        details[keyPath: path] = set.isEmpty ? nil : set
    }

    private func add(_ item: String, to path: WritableKeyPath<HealthDetails, [String]?>) {
        var list = details[keyPath: path] ?? []
        guard !list.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) else { return }
        list.append(item)
        details[keyPath: path] = list
    }

    private func remove(_ item: String, from path: WritableKeyPath<HealthDetails, [String]?>) {
        let list = (details[keyPath: path] ?? []).filter { $0 != item }
        details[keyPath: path] = list.isEmpty ? nil : list
    }

    private func text(_ path: WritableKeyPath<HealthDetails, String?>) -> Binding<String> {
        Binding(
            get: { details[keyPath: path] ?? "" },
            set: { details[keyPath: path] = $0.isEmpty ? nil : $0 }
        )
    }

    private func time(_ path: WritableKeyPath<HealthDetails, Int?>, default value: Int) -> Binding<Date> {
        Binding(
            get: {
                let minutes = details[keyPath: path] ?? value
                return Day.calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
            },
            set: {
                let parts = Day.calendar.dateComponents([.hour, .minute], from: $0)
                details[keyPath: path] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }
}
