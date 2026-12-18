import Inject
import SwiftData
import SwiftUI
import UserNotifications

/// Opens Profile & Settings, from the memoji on any screen. Set in `ContentView`.
struct OpenProfile {
    let perform: @MainActor () -> Void
    @MainActor func callAsFunction() { perform() }
}

private struct OpenProfileKey: EnvironmentKey {
    static var defaultValue: OpenProfile { OpenProfile {} }
}

extension EnvironmentValues {
    var openProfile: OpenProfile {
        get { self[OpenProfileKey.self] }
        set { self[OpenProfileKey.self] = newValue }
    }
}

/// Redraws a view when the profile answers the Health Profile reads change
/// (health details, height, weight), since `CrossProfile.build` reads them
/// from `UserDefaults`. Read `stamp` in `body`.
struct ProfileWatch: DynamicProperty {
    @AppStorage(HealthDetails.key) private var details = ""
    @AppStorage(ProfileKeys.heightCm) private var height = 0
    @AppStorage(ProfileKeys.weightKg) private var weight: Double = 0
    @AppStorage(ProfileKeys.gender) private var gender = Gender.male.rawValue
    @AppStorage("cycle.version") private var cycle = 0
    @AppStorage("mens.version") private var mens = 0
    @AppStorage("mind.version") private var mind = 0
    @AppStorage("fitness.version") private var fitness = 0
    @AppStorage("doses.version") private var doses = 0

    var stamp: String { "\(details.count)-\(details.hashValue)-\(height)-\(weight)-\(gender)-\(cycle)-\(mens)-\(mind)-\(fitness)-\(doses)" }
}

/// Where the profile lives (`UserDefaults`, via `@AppStorage`).
enum ProfileKeys {
    static let name = "profile.name"
    static let gender = "profile.gender"
    /// Seconds since 1970; 0 when not set.
    static let birthday = "profile.birthday"
    static let heightCm = "profile.heightCm"
    static let weightKg = "profile.weightKg"
    static let bloodGroup = "profile.bloodGroup"
    static let watchConnected = "dailyMetrics.watchConnected"
}

/// Profile & Settings, from the memoji: the memoji in its score ring with the
/// name and score, the body facts, the health details' progress, then one row per
/// section (Your health, Health data, Privacy & data, About), each opening its own
/// page, and sign out. See DESIGN.md › Profile & Settings.
struct ProfileView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    var onOpenLegal: (LegalDocument) -> Void = { _ in }
    var onSignOut: () -> Void = {}
    var onOpenNotifications: () -> Void = {}
    var onOpenHealthCard: () -> Void = {}
    /// The Overall Health Profile, on the My Health tab.
    var onOpenHealthProfile: () -> Void = {}
    /// The weekly health magazine (the icon top right).
    var onOpenMagazine: () -> Void = {}
    // The health magazine's kept issue: its icon shows only once one has been fetched in the background.
    @AppStorage(MagazineIssue.key) private var magazineIssue: Data?

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]

    @AppStorage(ProfileKeys.name) private var name = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @AppStorage(ProfileKeys.birthday) private var birthday: Double = 0
    @AppStorage(ProfileKeys.heightCm) private var heightCm = 0
    @AppStorage(ProfileKeys.weightKg) private var weightKg: Double = 0
    @AppStorage(ProfileKeys.bloodGroup) private var bloodGroup = ""
    @AppStorage(ProfileKeys.watchConnected) private var watchConnected = false
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    /// Edit cards: the arrow by My Health's and My Fitness's titles that shows or hides their cards.
    @AppStorage(HiddenCards.editingKey) private var cardEditing = false
    @AppStorage(FitnessHealth.key) private var fitnessHealthSync = false
    @AppStorage(AppSounds.key) private var interfaceSounds = true
    @AppStorage(DailyGoals.stepsKey) private var stepGoal: Double = 10_000
    @AppStorage(DailyGoals.waterKey) private var waterGoal: Double = 2_400
    /// Bumped when a glass size is picked, so the chips read the new value (they're stored per drink, `DrinkLimits`).
    @State private var glassSizes = 0
    /// Export my data: the file once it's written, for the share sheet.
    @State private var exportFile: ExportFile?
    @State private var exportFailed = false
    /// The Health Card's finish: View profile's card cover takes the same background (7 Dec).
    @AppStorage("healthCard.finish") private var cardFinishRaw = CardFinish.lilac.rawValue

    @State private var editing: ProfileEditSheet.Tab?
    /// The section opened from the main list (7 Dec): its rows on a page of their own, slid in over the main one.
    @State private var open: ProfileSection?
    @State private var notificationsOn: Bool?
    @State private var confirmingDelete = false
    @State private var confirmingSignOut = false
    /// Sign out is sending what's waiting first.
    @State private var checkingSync = false
    /// Changes still not in the account when sign-out was asked for (offline): the dialog warns about them.
    @State private var unsynced = 0
    @State private var deletingAccount = false
    /// Set when the server couldn't delete the account; nothing is removed then.
    @AppStorage(AppLock.key) private var lockOn = false

    /// The app-wide Women-friendly switch: on by default for Female, the same
    /// switch as Edit profile › Health. See DESIGN.md › Women-friendly.
    private var womenFriendly: Binding<Bool> {
        Binding(
            get: {
                let details = UserProfile.resolvedDetails(detailsJSON, gender: genderRaw)
                return details.womensHealthOn ?? (details.sex == .female)
            },
            set: { value in
                var details = UserProfile.resolvedDetails(detailsJSON, gender: genderRaw)
                details.womensHealthOn = value
                withAnimation(.snappy) { detailsJSON = details.json }
            }
        )
    }

    /// The app-wide Men-friendly switch: on by default for Male, the same switch
    /// as Edit profile › Health. See DESIGN.md › Men-friendly.
    private var menFriendly: Binding<Bool> {
        Binding(
            get: {
                let details = UserProfile.resolvedDetails(detailsJSON, gender: genderRaw)
                return details.mensHealthOn ?? (details.sex == .male)
            },
            set: { value in
                var details = UserProfile.resolvedDetails(detailsJSON, gender: genderRaw)
                details.mensHealthOn = value
                withAnimation(.snappy) { detailsJSON = details.json }
            }
        )
    }

    private var menFriendlyDetail: String {
        menFriendly.wrappedValue
            ? "Men's health goals, checks, plans, challenges, medicines and lab ranges across the app"
            : "Turn on to add men's health to goals, plans, challenges, medicines and lab ranges"
    }

    /// My Fitness: off unless turned on (here or in onboarding). See DESIGN.md › My Fitness.
    private var fitnessMode: Binding<Bool> {
        Binding(
            get: { UserProfile.resolvedDetails(detailsJSON, gender: genderRaw).fitnessOn ?? false },
            set: { value in
                var details = UserProfile.resolvedDetails(detailsJSON, gender: genderRaw)
                details.fitnessOn = value
                withAnimation(.snappy) { detailsJSON = details.json }
            }
        )
    }

    @State private var fitnessSettings = false

    private var womenFriendlyDetail: String {
        womenFriendly.wrappedValue
            ? "Women's health goals, checks, plans, challenges, medicines and lab ranges across the app"
            : "Turn on to add women's health to goals, plans, challenges, medicines and lab ranges"
    }
    @State private var clearedCare = false

    private var gender: Gender { Gender(rawValue: genderRaw) ?? .male }

    private var person: UserProfile {
        UserProfile(
            name: name,
            birthday: Birthday.stored(birthday),
            heightCm: heightCm > 0 ? heightCm : nil,
            weightKg: weightKg > 0 ? weightKg : nil,
            bloodGroup: bloodGroup.isEmpty ? nil : bloodGroup,
            details: UserProfile.resolvedDetails(detailsJSON, gender: genderRaw)
        )
    }

    var body: some View {
        let profile = CrossProfile.build(notes: notes, documents: documents)
        let person = self.person

        VStack(spacing: 0) {
            HStack {
                Button {
                    // Back from a section to the main list; from the main list, out of Profile.
                    if open != nil { close() } else { dismiss() }
                } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
                // The weekly health magazine: this week's health news and facts, with their sources.
                if open == nil && AppConfig.shared.magazine && magazineIssue != nil {
                    Button(action: onOpenMagazine) {
                        Image(systemName: "newspaper")
                            .font(Typography.button)
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .frame(width: 44, height: 44, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("The Health Edit, this week's health magazine")
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, ScreenLayout.margin)

            ZStack {
                // The main page stays in place under a section (faded out, not removed), so its list is where it
                // was left when you come back: it used to be rebuilt at the top each time (18 Dec).
                mainPage(profile, person: person)
                    .opacity(open == nil ? 1 : 0)
                    .allowsHitTesting(open == nil)
                    .accessibilityHidden(open != nil)
                if let open {
                    sectionPage(open, person: person)
                        .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .trailing)).combined(with: .opacity))
                }
            }
            .clipped()
        }
        .skyBackground(.myHealth)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .sheet(isPresented: $deletingAccount) {
            // The sheet deletes the account on the server itself (its confirm pop); then this iPhone is cleared.
            DeleteAccountSheet(name: name, onDeleted: {
                clearDevice()
                onSignOut()
            })
                .presentationDetents([.large])
                .photoSheet(photoTheme)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .sheet(item: $exportFile) { file in
            ShareSheet(items: [file.url])
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $fitnessSettings) {
            FitnessSettingsSheet()
                .presentationDetents([.large])
                .photoSheet(photoTheme)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .sheet(item: $editing) { tab in
            ProfileEditSheet(tab: tab)
                .presentationDetents([.large])
                .photoSheet(photoTheme)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .confirmationDialog("Delete all your data?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { deleteEverything(signOut: false) }
        } message: {
            Text("Every note, report, prescription, medicine, goal, challenge, workout plan and food and weight log is removed from this iPhone and your account, along with your profile details. You stay signed in. This can't be undone.")
        }
        .confirmationDialog(unsynced > 0 ? "Some changes aren\u{2019}t in your account yet" : "Sign out of Veya Health?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            if unsynced > 0 {
                Button("Sign out anyway", role: .destructive, action: onSignOut)
                Button("Stay signed in", role: .cancel) {}
            } else {
                Button("Sign out", role: .destructive, action: onSignOut)
            }
        } message: {
            if unsynced > 0 {
                Text("\(unsynced) \(unsynced == 1 ? "change" : "changes") couldn\u{2019}t reach Veya Health (no connection, or the server is busy). Signing out now removes them from this iPhone for good. Stay signed in and they go up once you\u{2019}re back online.")
            } else {
                Text("Your records stay in your Veya Health account and come back when you sign in again. This iPhone's copy is removed.")
            }
        }
        .task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            notificationsOn = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        }
        .enableInjection()
    }

    // MARK: Pages (7 Dec: main sections, each opening its own list)

    private func show(_ section: ProfileSection) {
        withAnimation(.spring(duration: 0.42, bounce: 0.12)) { open = section }
    }

    /// Back one page: Your health opens from Profile, so it goes back there; the rest to the main list.
    private func close() {
        withAnimation(.spring(duration: 0.42, bounce: 0.12)) { open = open?.parent }
    }

    /// Who you are at a glance, then one row per section and sign out.
    private func mainPage(_ profile: CrossProfile, person: UserProfile) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                hero(profile)
                facts(person)
                    .padding(.top, 16)
                completeness(person)
                    .padding(.top, 10)

                group("Settings") {
                    ForEach(Array(ProfileSection.main.enumerated()), id: \.element) { index, section in
                        if index > 0 { divider }
                        row(section.symbol, tint: section.tint, title: section.title, detail: section.detail, value: nil) {
                            show(section)
                        }
                        // Notifications on the main list (7 Dec), after Profile: straight to its own screen.
                        if section == .profile {
                            divider
                            row("bell.badge.fill", tint: Theme.Metric.orange, title: "Notifications", detail: "Reminders, alerts, timing and sound", value: notificationsOn.map { $0 ? "On" : "Off in iOS" } ?? "…", action: onOpenNotifications)
                        }
                    }
                }

                // Sends what's waiting first, so the question can say if anything would be lost.
                AsyncButton(label: checkingSync ? "Saving your changes\u{2026}" : "Sign out", leadingSymbol: "rectangle.portrait.and.arrow.right", tone: photoTheme?.cream ?? .white.opacity(0.75), ink: photoTheme?.deep ?? Theme.ink, instant: true, showsLine: false) {
                    guard !checkingSync else { return }
                    checkingSync = true
                    unsynced = await SyncEngine.shared.pushBeforeSignOut()
                    checkingSync = false
                    confirmingSignOut = true
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 26)

                Text("Veya Health gives general information, not medical advice.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
    }

    /// A section's own page: its title, then its rows in one glass list. A swipe from the left edge goes back.
    private func sectionPage(_ section: ProfileSection, person: UserProfile) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(section.title)
                    .font(Typography.heading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 4)
                Text(section.detail)
                    .font(Typography.subtext)
                    .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                if section == .health {
                    completeness(person)
                        .padding(.top, 18)
                }
                if section == .view {
                    // Who you are as Construct's profile card (7 Dec): a chip with your memoji and name that
                    // grows into the card. Tap to fold it, tap the chip to open it again.
                    profileCard(person)
                        .padding(.top, 18)
                    // The health details too (7 Dec), shown as they are. No edit button here: Profile's Edit profile changes them.
                    group("Health details · \(person.answered) of \(person.checklist.count) added") {
                        healthRows(person, readOnly: true, blood: false)
                    }
                } else if section == .connections {
                    // Apple Health, Care+ and the ways to sign in, as three lists (7 Dec audit).
                    group("Apple Health") { appleHealthRows }
                    group("Care+") { careRows }
                    Text("Sign-in")
                        .font(Typography.eyebrow)
                        .eyebrowStyle()
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .padding(.leading, 6)
                        .padding(.top, 26)
                        .padding(.bottom, 10)
                        .accessibilityAddTraits(.isHeader)
                    SignInLinks(accent: Theme.Card.metrics)
                } else if section == .goals {
                    goalsPage
                } else if section == .credits {
                    VStack(alignment: .leading, spacing: 0) { creditRows }
                        .padding(.horizontal, 14)
                        .adaptiveGlass(radius: 24, shadow: false)
                        .padding(.top, 18)
                } else {
                    VStack(spacing: 0) { sectionRows(section, person: person) }
                        .padding(.horizontal, 14)
                        .adaptiveGlass(radius: 24, shadow: false)
                        .padding(.top, 18)
                }
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .simultaneousGesture(
            DragGesture(minimumDistance: 20).onEnded { value in
                if value.startLocation.x < 40, value.translation.width > 80, abs(value.translation.height) < 80 { close() }
            }
        )
    }

    @ViewBuilder private func sectionRows(_ section: ProfileSection, person: UserProfile) -> some View {
        switch section {
        case .profile:
            row("person.text.rectangle", tint: Theme.Card.metrics, title: "View profile", detail: "Everything about you at a glance", value: nil) {
                show(.view)
            }
            divider
            row("heart.text.clipboard.fill", tint: Theme.Card.labs, title: "Health Profile", detail: "Your score and what's connected across your records", value: nil, action: onOpenHealthProfile)
            divider
            row("pencil", tint: Theme.Card.myHealth, title: "Edit profile", detail: "Name, sex at birth, birthday, height and weight", value: nil) {
                editing = .about
            }
            divider
            row("person.text.rectangle.fill", tint: Theme.Metric.red, title: "Your Health Card", detail: "Your key health details, ready to show or share", value: nil, action: onOpenHealthCard)
            divider
            row("heart.text.square.fill", tint: Theme.Metric.red, title: "Your health", detail: ProfileSection.health.detail,
                value: "\(person.answered) of \(person.checklist.count)") {
                show(.health)
            }
        case .health:
            healthRows(person)
        case .view:
            viewRows(person)
        case .features:
            featureRows
        case .privacy:
            privacyRows
        case .about:
            aboutRows
        case .connections, .goals, .credits:
            EmptyView()
        }
    }

    /// The card's line and readings: sex, age and birthday under the name; height, weight, BMI and blood group.
    private func profileCard(_ person: UserProfile) -> some View {
        let born = Birthday.stored(birthday)
        let age = born.flatMap { Day.calendar.dateComponents([.year], from: $0, to: .now).year }
        let line = [person.details.sex?.title, age.map { "\($0)" }, born.map { "born \($0.formatted(.dateTime.day().month(.wide).year()))" }]
            .compactMap { $0 }.joined(separator: " · ")
        return ProfileCard(
            name: name.isEmpty ? "You" : name,
            line: line.isEmpty ? "Add your details in Edit profile" : line,
            stats: [
                .init(value: heightCm > 0 ? "\(heightCm)" : "–", label: "Height, cm"),
                .init(value: weightKg > 0 ? weightKg.formatted(.number.precision(.fractionLength(0...1))) : "–", label: "Weight, kg"),
                .init(value: person.bmi.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "–",
                      label: person.bmi.map { "BMI · " + UserProfile.band(bmi: $0).capitalized(with: nil).replacingOccurrences(of: " Range", with: "") } ?? "BMI"),
                .init(value: bloodGroup.isEmpty ? "–" : bloodGroup, label: "Blood"),
            ],
            coverMesh: (CardFinish(rawValue: cardFinishRaw) ?? .lilac).mesh
        )
    }

    /// View profile (7 Dec): who you are, read only; "Add" where something isn't set.
    @ViewBuilder private func viewRows(_ person: UserProfile) -> some View {
        let d = person.details
        let born = Birthday.stored(birthday)
        let age = born.flatMap { Day.calendar.dateComponents([.year], from: $0, to: .now).year }
        row("person.fill", tint: Theme.Card.metrics, title: "Name", detail: nil, value: name.isEmpty ? "Add" : name, action: nil)
        divider
        row("figure.stand", tint: Theme.Card.myHealth, title: "Sex at birth", detail: nil, value: d.sex?.title ?? "Add", action: nil)
        divider
        row("calendar", tint: Theme.Metric.orange, title: "Birthday", detail: nil,
            value: born.map { "\($0.formatted(.dateTime.day().month(.wide).year()))\(age.map { " · \($0)" } ?? "")" } ?? "Add", action: nil)
        divider
        row("ruler.fill", tint: Theme.Metric.blue, title: "Height", detail: nil, value: heightCm > 0 ? "\(heightCm) cm" : "Add", action: nil)
        divider
        row("scalemass.fill", tint: Theme.Metric.purple, title: "Weight", detail: nil,
            value: weightKg > 0 ? "\(weightKg.formatted(.number.precision(.fractionLength(0...1)))) kg" : "Add", action: nil)
        divider
        row("gauge.with.dots.needle.50percent", tint: Theme.good, title: "BMI", detail: nil,
            value: person.bmi.map { "\($0.formatted(.number.precision(.fractionLength(1)))) · \(UserProfile.band(bmi: $0).capitalized(with: nil).replacingOccurrences(of: " Range", with: ""))" } ?? "Add", action: nil)
        divider
        row("drop.fill", tint: Theme.Metric.red, title: "Blood group", detail: nil, value: bloodGroup.isEmpty ? "Add" : bloodGroup, action: nil)
    }

    /// Features (7 Dec audit): what the app shows and how it sounds.
    @ViewBuilder private var featureRows: some View {
            toggleRow("heart.circle.fill", tint: CyclePhase.menstrual.color, title: "Women-friendly", detail: womenFriendlyDetail, isOn: womenFriendly)
            divider
            toggleRow("figure.stand", tint: MenStyle.accent, title: "Men-friendly", detail: menFriendlyDetail, isOn: menFriendly)
            divider
            toggleRow("figure.run", tint: FitnessStyle.accent, title: "My Fitness", detail: fitnessMode.wrappedValue ? "Workouts, food, weight and activity, next to My Health" : "Turn on for workouts, food and calories, weight and activity", isOn: fitnessMode)
            if fitnessMode.wrappedValue {
                divider
                row("target", tint: FitnessStyle.accent, title: "Fitness goal and targets", detail: "Goal, goal weight, calories and protein", value: (UserProfile.resolvedDetails(detailsJSON, gender: genderRaw).fitnessGoal ?? .keepFit).title) {
                    fitnessSettings = true
                }
            }
            divider
            row("flag.checkered", tint: Theme.good, title: "Daily goals", detail: "Steps and water a day",
                value: "\(Int(DailyGoals.steps).formatted()) · \(Self.litres(DailyGoals.waterMl))") {
                show(.goals)
            }
            divider
            toggleRow("rectangle.3.group.fill", tint: Theme.Card.myHealth, title: "Edit cards", detail: cardEditing ? "An arrow by My Health and My Fitness shows or hides their cards" : "Turn on to show or hide the cards on My Health and My Fitness", isOn: $cardEditing)
            divider
            toggleRow("speaker.wave.2.fill", tint: Theme.Metric.orange, title: "Interface sounds", detail: interfaceSounds ? "Taps, ticks and chimes as you use the app. Haptics follow iOS's own setting" : "The app is silent; notifications keep their own sound setting", isOn: $interfaceSounds)
    }

    /// Connections › Apple Health: Daily Metrics' reading, My Fitness's food and weight, and where permission lives.
    @ViewBuilder private var appleHealthRows: some View {
            // Turning it on asks Apple Health at once (7 Dec: it only flipped the switch, and the sheet waited for
            // Daily Metrics); turning it off forgets what was read straight away.
            toggleRow("applewatch", tint: Theme.Card.metrics, title: "Daily Metrics", detail: watchConnected && !MetricsData.shared.isReal ? "On, but nothing has come from Apple Health yet. Check Manage access in Health, below." : "Reads sleep, activity, heart and more from Apple Health and your watch", isOn: Binding(
                get: { watchConnected },
                set: { value in
                    watchConnected = value
                    if value {
                        Task { @MainActor in _ = await HealthReadings.connect() }
                    } else {
                        MetricsData.shared.forgetAppleHealth()
                    }
                }
            ))
            if fitnessMode.wrappedValue {
                divider
                toggleRow("fork.knife", tint: FitnessStyle.accent, title: "Food and weight", detail: "My Fitness saves what you log to Apple Health, and brings in food from other apps and weigh-ins from a smart scale", isOn: Binding(
                    get: { fitnessHealthSync },
                    set: { value in
                        if value {
                            Task { @MainActor in
                                let status = await FitnessHealth.connect()
                                fitnessHealthSync = status == .allowed || status == .partly
                            }
                        } else {
                            fitnessHealthSync = false
                        }
                    }
                ))
            }
            divider
            row("heart.text.square", tint: Theme.Metric.red, title: "Manage access in Health", detail: "What Veya Health may read and save is changed in the Health app", value: nil) {
                if let url = URL(string: "x-apple-health://") { UIApplication.shared.open(url) }
            }
    }

    /// Connections › Care+: where answers are written, and starting its notes afresh.
    @ViewBuilder private var careRows: some View {
            row("sparkles", tint: Theme.Metric.purple, title: "Care+", detail: CareAdvisor.isAvailable ? "Answers and insights are written on your iPhone" : CareServer.isPaused ? "Care+ on Veya Health's servers is switched off for now" : "Answers come from Veya Health's servers until Apple Intelligence is on", value: CareAdvisor.isAvailable ? "On this iPhone" : CareServer.isPaused ? "Paused" : "Online", action: nil)
            divider
            row("arrow.counterclockwise", tint: Theme.Metric.purple, title: clearedCare ? "Care+ notes cleared" : "Clear Care+ notes", detail: "Care+ writes its notes on insights again, fresh", value: nil) {
                CareTakes.shared.clear()
                withAnimation { clearedCare = true }
            }
    }

    /// Daily goals (Features): steps and water a day, as the app's ink-drop chips.
    private var goalsPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            group("Steps a day") {
                GlideChips(
                    chips: DailyGoals.stepChoices.map { GlideChips.Chip(id: "\(Int($0))", title: Int($0).formatted(), color: photoTheme?.cream ?? Theme.good) },
                    selection: Binding(get: { "\(Int(DailyGoals.steps))" }, set: { stepGoal = Double($0) ?? 10_000 }),
                    margin: 0, again: .stay
                )
                .padding(.vertical, 12)
            }
            group("Water a day") {
                GlideChips(
                    chips: DailyGoals.waterChoices.map { GlideChips.Chip(id: "\(Int($0))", title: Self.litres($0), color: photoTheme?.cream ?? Theme.Card.metrics) },
                    selection: Binding(get: { "\(Int(DailyGoals.waterMl))" }, set: { waterGoal = Double($0) ?? 2_400 }),
                    margin: 0, again: .stay
                )
                .padding(.vertical, 12)
            }
            // How much each drink's small glass on Water holds, on Construct's bead rail (a bead a step): how full
            // it looks, and how much can be moved into it.
            group("Glass sizes on Water") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Drink.allCases) { drink in
                        let _ = glassSizes
                        let beads = DrinkLimits.count(drink)
                        HStack(alignment: .firstTextBaseline) {
                            Text(drink.title)
                                .font(Typography.subtext)
                            Spacer()
                            Text(DrinkLimits.label(Double(beads) * DrinkLimits.step(drink)))
                                .font(Typography.subtext)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                                .foregroundStyle(photoTheme?.cream ?? Theme.ink)
                        }
                        .padding(.top, 14)
                        BeadRail(value: beads, count: DrinkLimits.beads(drink), tone: Theme.Card.metrics,
                                 label: "\(drink.title) glass", minimum: 1,
                                 spoken: { DrinkLimits.label(Double($0) * DrinkLimits.step(drink)) }) { picked in
                            DrinkLimits.set(drink, Double(picked) * DrinkLimits.step(drink))
                            withAnimation(.snappy) { glassSizes += 1 }
                        }
                        .padding(.top, 8)
                    }
                }
                .padding(.bottom, 14)
            }
            Text("Activity, the Health Profile and Water measure against these. Glass sizes set how full each drink's glass on Water looks and how much can be moved into it. Sleep's goal comes from your bedtime and wake time in Your health; calories and protein from My Fitness.")
                .font(Typography.caption)
                .foregroundStyle(photoTheme?.soft ?? Theme.subtle)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
        }
    }

    /// About › Credits: the designs, models and art the app is made with.
    @ViewBuilder private var creditRows: some View {
            row("square.stack.3d.up.fill", tint: Theme.Card.myHealth, title: "Construct Design", detail: "Many of the app's moving parts and screens are ported from Construct Design by Tobia Donadon", value: nil, action: nil)
            divider
            row("figure.strengthtraining.traditional", tint: FitnessStyle.accent, title: "MakeHuman", detail: "The exercise demos' figures are built on MakeHuman's CC0 base mesh, rendered in Blender", value: nil, action: nil)
            divider
            row("sparkles.rectangle.stack.fill", tint: Theme.Metric.orange, title: "Lottie", detail: "Animations play with Airbnb's Lottie (Apache 2.0)", value: nil, action: nil)
            divider
            row("applelogo", tint: (photoTheme?.soft ?? Theme.subtle), title: "Apple", detail: "SF Pro and SF Compact type, SF Symbols, HealthKit and Apple Intelligence", value: nil, action: nil)
    }

    /// "2.4 L", "1.5 L".
    static func litres(_ ml: Double) -> String {
        "\((ml / 1000).formatted(.number.precision(.fractionLength(0...1)))) L"
    }

    @ViewBuilder private var privacyRows: some View {
            row("lock.shield.fill", tint: Theme.good, title: "Your data is encrypted", detail: "Notes, reports, prescriptions and logs are kept on this iPhone and in your Veya Health account, encrypted on our servers.", value: nil, action: nil)
            divider
            // With no passcode on the iPhone the lock can't work: the switch says so and stays off (AppLock).
            toggleRow("faceid", tint: (photoTheme?.cream ?? Theme.ink), title: AppLock.switchTitle, detail: AppLock.switchDetail, isOn: Binding(get: { lockOn && AppLock.canLock }, set: { value in
                Task { @MainActor in
                    // Confirm it's you before turning it on or off.
                    if await AppLock.confirm(turningOn: value) { lockOn = value }
                }
            }))
            .disabled(!AppLock.canLock)
            divider
            row("square.and.arrow.up.fill", tint: Theme.Card.metrics, title: exportFailed ? "Couldn't export, try again" : "Export my data", detail: "Everything in your account as one file to keep or share", value: nil) {
                do {
                    exportFile = ExportFile(url: try DataExport.file(in: context))
                    exportFailed = false
                } catch {
                    exportFailed = true
                }
            }
            divider
            row("trash.fill", tint: Theme.Metric.red, title: "Delete all my data", detail: "Every record, log, plan and profile detail, here and in your account", value: nil, destructive: true) {
                confirmingDelete = true
            }
            divider
            row("person.crop.circle.badge.xmark", tint: Theme.Metric.red, title: "Delete account", detail: "Your account and everything in it, for good. Explains what's removed first", value: nil, destructive: true) {
                deletingAccount = true
            }
    }

    @ViewBuilder private var aboutRows: some View {
            ForEach(Array(LegalDocument.allCases.enumerated()), id: \.element) { index, document in
                if index > 0 { divider }
                row(document.symbol, tint: Theme.Card.myHealth, title: document.title, detail: nil, value: nil) {
                    onOpenLegal(document)
                }
            }
            divider
            row("heart.circle.fill", tint: Theme.Card.myHealth, title: "Credits", detail: "The designs, models and art Veya Health is made with", value: nil) {
                show(.credits)
            }
            divider
            row("info.circle.fill", tint: (photoTheme?.soft ?? Theme.subtle), title: "Version", detail: nil, value: version, action: nil)
    }

    // MARK: Pieces

    private func hero(_ profile: CrossProfile) -> some View {
        VStack(spacing: 12) {
            ZStack {
                ProgressRing(progress: Double(profile.score) / 100, lineWidth: 6, color: Theme.scoreColor(profile.score), track: Theme.scoreColor(profile.score).opacity(0.16))
                UserAvatar(size: 92)
            }
            .frame(width: 118, height: 118)
            .accessibilityHidden(true)
            Text(name.isEmpty ? "Your profile" : name)
                .font(Typography.heading)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("Health score \(profile.score) · \(profile.band)")
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
            // (Edit profile and the Health Card buttons were here; they're rows on Profile's page now, 7 Dec.)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }


    /// Age, height, weight and BMI; "Add" where they're not set.
    private func facts(_ person: UserProfile) -> some View {
        let age: String = {
            guard let born = Birthday.stored(birthday) else { return "Add" }
            let years = Birthday.age(born)
            return "\(years)"
        }()
        return HStack(spacing: 0) {
            fact(age, label: "Age")
            Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 36)
            fact(heightCm > 0 ? "\(heightCm)" : "Add", label: heightCm > 0 ? "Height, cm" : "Height")
            Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 36)
            fact(weightKg > 0 ? weightKg.formatted(.number.precision(.fractionLength(0...1))) : "Add", label: weightKg > 0 ? "Weight, kg" : "Weight")
            Rectangle().fill((photoTheme?.cream ?? Theme.ink).opacity(0.08)).frame(width: 1, height: 36)
            fact(person.bmi.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "Add", label: person.bmi.map { UserProfile.band(bmi: $0).capitalized(with: nil).replacingOccurrences(of: " Range", with: "") } ?? "BMI")
        }
        .padding(.vertical, 14)
        .adaptiveGlass(radius: 24)
        .contentShape(Rectangle())
        .onTapGesture { editing = .about }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Edit profile")
    }

    /// How much of Edit profile is answered, and where to pick up.
    private func completeness(_ person: UserProfile) -> some View {
        let done = person.answered == person.checklist.count
        let next = person.checklist.first { !$0.done }?.title
        return Button { editing = tab(for: next) } label: {
            HStack(spacing: 14) {
                ZStack {
                    ProgressRing(progress: person.completeness, lineWidth: 5, color: Theme.Depth.metrics.light, track: .white.opacity(0.7))
                    Text("\(Int((person.completeness * 100).rounded()))%")
                        .font(Typography.caption)
                }
                .frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 2) {
                    Text(done ? "Health details complete" : "\(person.answered) of \(person.checklist.count) health details")
                        .font(Typography.subtext)
                    Text(done ? "Workouts, goals, challenges and Care+ are built around them." : "Next: \(next?.lowercased() ?? ""). The more you add, the better workouts, goals and Care+ fit you.")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.7))
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(16)
            .adaptiveGlass(radius: 24, shadow: false)
        }
        .buttonStyle(CardButtonStyle())
    }

    /// Which Edit profile tab holds a checklist item.
    private func tab(for item: String?) -> ProfileEditSheet.Tab {
        switch item ?? "" {
        case "", "Sex at birth", "Date of birth", "Height", "Weight": .about
        case "Conditions", "Injuries", "Allergies", "Family history": .health
        default: .lifestyle
        }
    }

    /// The health details at a glance; each opens its Edit profile tab.
    @ViewBuilder private func healthRows(_ person: UserProfile, readOnly: Bool = false, blood: Bool = true) -> some View {
        let d = person.details
        let conditions = (d.conditions ?? []).map(\.title).sorted() + (d.otherConditions ?? [])
        let allergies = (d.medicineAllergies ?? []) + (d.otherAllergies ?? [])
        let lifestyle = [d.activity?.title, d.work?.title ?? d.otherWork, d.diet?.title ?? d.otherDiet, d.smoking.map { $0 == .yes ? "Smokes" : $0 == .sometimes ? "Smokes sometimes" : $0 == .quit ? "Quit smoking" : "Never smoked" }, d.alcohol.map { $0 == .none ? "No alcohol" : "Alcohol \($0.title.lowercased())" }].compactMap { $0 }
        let contacts = [d.doctorName.map { "Doctor: \($0)" }, d.emergencyName.map { "Emergency: \($0)" }].compactMap { $0 }

        healthRow("cross.case.fill", tint: Theme.Metric.red, title: "Conditions", summary: conditions.isEmpty ? (d.conditions == nil ? nil : "None") : conditions.joined(separator: ", "), tab: .health, readOnly: readOnly)
        divider
        healthRow("bandage.fill", tint: Theme.Metric.orange, title: "Injuries and body limits", summary: listed(d.injuries.map { $0.map(\.title).sorted() }, d.otherInjuries), tab: .health, readOnly: readOnly)
        divider
        healthRow("allergens", tint: Theme.Metric.purple, title: "Allergies", summary: allergies.isEmpty ? (d.medicineAllergies == nil && d.otherAllergies == nil ? nil : "None") : allergies.joined(separator: ", "), tab: .health, readOnly: readOnly)
        if person.womensHealthEnabled {
            divider
            healthRow("figure.stand.dress", tint: Theme.Card.labs, title: "Women's health", summary: person.stage.map { stage in
                [stage.title, d.contraception.flatMap { $0 == .nothing ? nil : $0.title }].compactMap { $0 }.joined(separator: " · ")
            }, tab: .health, readOnly: readOnly)
        }
        divider
        healthRow("person.2.fill", tint: Theme.Card.metrics, title: "Family history", summary: listed(d.family.map { $0.map(\.title).sorted() }, d.otherFamily), tab: .health, readOnly: readOnly)
        divider
        healthRow("target", tint: Theme.good, title: "Main focus", summary: listed(d.focus.map { $0.map(\.title) }, d.otherFocus, none: nil, separator: " and "), tab: .lifestyle, readOnly: readOnly)
        divider
        healthRow("figure.walk", tint: Theme.Card.symptoms, title: "Lifestyle", summary: lifestyle.isEmpty ? nil : lifestyle.joined(separator: " · "), tab: .lifestyle, readOnly: readOnly)
        divider
        healthRow("moon.zzz.fill", tint: Theme.Card.metrics, title: "Sleep", summary: d.bedtime.flatMap { bed in d.wakeTime.map { "\(UserProfile.clock(bed)) to \(UserProfile.clock($0))" } }, tab: .lifestyle, readOnly: readOnly)
        divider
        if blood {
        healthRow("drop.fill", tint: Theme.Metric.red, title: "Blood group", summary: person.bloodGroup, tab: .about, readOnly: readOnly)
        }
        divider
        healthRow("phone.fill", tint: Theme.good, title: "Care contacts", summary: contacts.isEmpty ? nil : contacts.joined(separator: " · "), tab: .lifestyle, readOnly: readOnly)
    }

    /// A list answer with your own entries: nil when unanswered, "None" when none.
    private func listed(_ picked: [String]?, _ own: [String]?, none: String? = "None", separator: String = ", ") -> String? {
        let all = (picked ?? []) + (own ?? [])
        if !all.isEmpty { return all.joined(separator: separator) }
        return picked == nil ? nil : none
    }

    /// A health detail: tap to edit it, or just shown (View profile).
    @ViewBuilder private func healthRow(_ symbol: String, tint: Color, title: String, summary: String?, tab: ProfileEditSheet.Tab, readOnly: Bool = false) -> some View {
        if readOnly {
            row(symbol, tint: tint, title: title, detail: summary, value: summary == nil ? "Not added" : nil, action: nil)
        } else {
            row(symbol, tint: tint, title: title, detail: summary, value: summary == nil ? "Add" : nil) {
                editing = tab
            }
        }
    }

    private func fact(_ value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(value == "Add" ? Typography.subtext : Typography.numeral(22))
                .foregroundStyle(value == "Add" ? (photoTheme?.tone ?? Sky.myHealth.eyebrow) : (photoTheme?.cream ?? Theme.ink))
            Text(label)
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Typography.eyebrow)
                .eyebrowStyle()
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .padding(.leading, 6)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 14)
                .adaptiveGlass(radius: 24, shadow: false)
        }
        .padding(.top, 26)
    }

    private var divider: some View {
        Divider().overlay((photoTheme?.cream ?? Theme.ink).opacity(0.06)).padding(.leading, 48)
    }

    private func icon(_ symbol: String, tint: Color) -> some View {
        // On a photograph a tile in its light (Face ID, Version) gets a deep symbol: white on cream vanished.
        let light = photoTheme.map { tint == $0.cream || tint == $0.soft } ?? false
        return Image(systemName: symbol)
            .font(Typography.caption)
            .foregroundStyle(light ? (photoTheme?.deep ?? .white) : .white)
            .frame(width: 34, height: 34)
            .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func row(_ symbol: String, tint: Color, title: String, detail: String?, value: String?, destructive: Bool = false, action: (() -> Void)?) -> some View {
        let content = HStack(spacing: 12) {
            icon(symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.subtext)
                    .foregroundStyle(destructive ? Theme.Metric.red : (photoTheme?.cream ?? Theme.ink))
                if let detail {
                    Text(detail)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if action != nil {
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle).opacity(0.7))
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())

        return Group {
            if let action {
                Button(action: action) { content }
                    .buttonStyle(.plain)
            } else {
                content
                    .accessibilityElement(children: .combine)
            }
        }
    }

    private func toggleRow(_ symbol: String, tint: Color, title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                icon(symbol, tint: tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Typography.subtext)
                    Text(detail)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tint(Theme.good)
        .padding(.vertical, 12)
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    // MARK: Delete

    /// Removes every record, file, reminder and profile detail, here and (through
    /// sync) on the server. Deleting the account deletes it on the server first; only
    /// once that worked is this iPhone cleared and signed out.
    private func deleteEverything(signOut: Bool) {
        guard signOut else {
            // Each record's deletion is noted first, so sync deletes the same records in the account.
            SyncEngine.shared.markEverythingDeleted(in: context)
            clearDevice()
            // Offline, the deletions wait on this iPhone. Say so: deleting the app now would leave the account as it was.
            Task { @MainActor in
                let waiting = await SyncEngine.shared.pushBeforeSignOut()
                if waiting > 0 {
                    Toasts.shared.warning("Not deleted from your account yet",
                                          "Veya Health can\u{2019}t be reached. Keep the app installed and open it once you\u{2019}re online to finish.",
                                          id: "delete-all-pending")
                }
            }
            return
        }
        Task { @MainActor in
            do {
                try await SyncEngine.shared.deleteAccount()
            } catch {
                Toasts.shared.error("Nothing was deleted", SyncEngine.describe(error), id: "delete-account", action: "Try again",
                                    then: ("Account deleted", "Signing you out")) {
                    try await SyncEngine.shared.deleteAccount()
                    clearDevice()
                    onSignOut()
                }
                return
            }
            clearDevice()
            onSignOut()
        }
    }

    private func clearDevice() {
        let documentIDs = ((try? context.fetch(FetchDescriptor<MedicalDocument>())) ?? []).map(\.fileID)
        for id in documentIDs { DocumentStore.delete(id) }
        try? context.delete(model: DoseLog.self)
        try? context.delete(model: Medication.self)
        try? context.delete(model: ChallengeLog.self)
        try? context.delete(model: PersonalChallenge.self)
        try? context.delete(model: WorkoutLog.self)
        try? context.delete(model: WorkoutPlan.self)
        try? context.delete(model: CycleEntry.self)
        try? context.delete(model: MensLog.self)
        try? context.delete(model: MindLog.self)
        try? context.delete(model: FoodEntry.self)
        try? context.delete(model: WeightEntry.self)
        try? context.delete(model: FoodRecipe.self)
        try? context.delete(model: GoalLog.self)
        try? context.delete(model: PersonalGoal.self)
        try? context.delete(model: SymptomNote.self)
        try? context.delete(model: MedicalDocument.self)
        try? context.delete(model: ScoreSnapshot.self)
        try? context.save()
        // Scheduled and delivered alike, so nothing about the deleted records shows on the lock screen.
        LocalNotifications.removeAll()
        CareTakes.shared.clear()
        let defaults = UserDefaults.standard
        for key in [ProfileKeys.name, ProfileKeys.gender, ProfileKeys.birthday, ProfileKeys.heightCm, ProfileKeys.weightKg, ProfileKeys.bloodGroup, ProfileKeys.watchConnected, HealthDetails.key, "healthCard.finish", NotificationPrefs.earlyKey, NotificationPrefs.morningMinuteKey, NotificationPrefs.soundKey, "onboarding.done", AppLock.key, "cycle.summary", "mens.summary", "mind.summary", "fitness.summary", MoodBoosters.key, FoodFavourites.key, FitnessHealth.key, "checks.fired", "checks.fired.local", "fitness.healthProblem", "fitness.skippedWeighIns",
                    HiddenCards.myHealthKey, HiddenCards.myFitnessKey, HiddenCards.editingKey, AppSounds.key, DailyGoals.stepsKey, DailyGoals.waterKey] + NotificationPrefs.Kind.allCases.map(\.key) {
            defaults.removeObject(forKey: key)
        }
        clearedCare = false
    }
}

/// Delete account: what goes, what to know first, then Construct's confirm pop (no typing): the pill divides
/// into Keep and Delete; Delete deletes the account on the server, says "Deleted", then the sheet closes and
/// this iPhone is cleared. If it fails, nothing is deleted and a toast says why, with Try again.
/// Deleting the account removes it and everything in it from the server
/// (`DELETE /v1/me`) and from this iPhone, and signs out. See DESIGN.md › Profile & Settings.
private struct DeleteAccountSheet: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    let name: String
    /// The account is gone from the server: clear this iPhone and sign out.
    let onDeleted: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .font(Typography.button)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                }

                Image(systemName: "person.crop.circle.badge.xmark")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 76, height: 76)
                    .background(Theme.Metric.red, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .padding(.top, 8)
                    .accessibilityHidden(true)

                Text("Delete your account?")
                    .font(Typography.heading)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 18)
                    .accessibilityAddTraits(.isHeader)
                Text("\(name.isEmpty ? "Your" : "\(name), your") Veya Health account and everything in it will be permanently removed from our servers and this iPhone. This can't be undone.")
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                group("What's removed") {
                    item("doc.text.fill", "Lab reports and prescriptions, with their scans")
                    item("note.text", "Symptom notes and your Care+ conversations")
                    item("pills.fill", "Medicines, dose logs and reminders")
                    item("target", "Goals, checks, workout plans and challenges")
                    item("person.fill", "Your profile, health details and Health Card")
                }
                .padding(.top, 24)

                group("Before you go") {
                    item("square.and.arrow.up", "Share or save anything you want to keep first, like your Health Card or a report's scans.")
                    item("applewatch", "Apple Health keeps its own data. Veya Health only stops reading it.")
                    item("person.badge.key.fill", "If you signed in with Apple, you can also remove Veya Health in Settings › your name › Sign in with Apple.")
                }
                .padding(.top, 16)

                // Construct's confirm pop: press it and it divides into Keep and Delete.
                ConfirmPop(label: "Delete my account", symbol: "trash.fill", confirmLabel: "Delete", cancelLabel: "Keep",
                           workingLabel: "Deleting…", doneLabel: "Deleted", tone: Color(hex: 0xE5484D),
                           failure: "Nothing was deleted") {
                    try await SyncEngine.shared.deleteAccount()
                    // "Deleted" shows for a moment, then the sheet closes and everything here goes.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(900))
                        dismiss()
                        try? await Task.sleep(for: .milliseconds(350))
                        onDeleted()
                    }
                }
                .padding(.top, 28)

                Button("Keep my account") { dismiss() }
                    .font(Typography.subtext)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .padding(.top, 4)
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .skyBackground(.myHealth)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Typography.eyebrow)
                .eyebrowStyle()
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) { content() }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .adaptiveGlass(radius: 22, shadow: false)
        }
    }

    private func item(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(Typography.caption)
                .foregroundStyle(Theme.Metric.red)
                .frame(width: 22)
            Text(text)
                .font(Typography.subtext)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Profile's main sections (7 Dec): each a row on the main list that opens its own page.
enum ProfileSection: String, CaseIterable, Identifiable {
    /// The main list (7 Dec audit): Profile, then Notifications (a row of its own), Features, Connections,
    /// Privacy & data and About. Your profile and Your health open from Profile, Daily goals from Features,
    /// Credits from About.
    case profile, view, health, features, goals, connections, privacy, about, credits

    /// The sections on the main list.
    static let main: [ProfileSection] = [.profile, .features, .connections, .privacy, .about]

    var id: Self { self }

    /// Where back goes from here.
    var parent: ProfileSection? {
        switch self {
        case .view, .health: .profile
        case .goals: .features
        case .credits: .about
        default: nil
        }
    }

    var title: String {
        switch self {
        case .profile: "Profile"
        case .view: "Your profile"
        case .health: "Your health"
        case .features: "Features"
        case .goals: "Daily goals"
        case .connections: "Connections"
        case .privacy: "Privacy & data"
        case .about: "About"
        case .credits: "Credits"
        }
    }

    var detail: String {
        switch self {
        case .profile: "Your profile, Health Profile, Health Card and health details"
        case .view: "Who you are, as Veya Health has it"
        case .health: "Conditions, allergies, family history, lifestyle, sleep and care contacts"
        case .features: "Women- and Men-friendly, My Fitness, daily goals, cards and sounds"
        case .goals: "What your steps and water are measured against"
        case .connections: "Apple Health, Care+ and the ways you sign in"
        case .privacy: "Encryption, Face ID, exporting and deleting your data"
        case .about: "Terms, privacy policy, medical disclaimer, credits and version"
        case .credits: "What Veya Health is made with"
        }
    }

    var symbol: String {
        switch self {
        case .profile: "person.crop.circle.fill"
        case .view: "person.text.rectangle"
        case .health: "heart.text.square.fill"
        case .features: "square.grid.2x2.fill"
        case .goals: "flag.checkered"
        case .connections: "link"
        case .privacy: "lock.shield.fill"
        case .about: "info.circle.fill"
        case .credits: "heart.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .profile: Theme.Card.metrics
        case .view: Theme.Card.metrics
        case .health: Theme.Metric.red
        case .features: Theme.Metric.orange
        case .goals: Theme.good
        case .connections: Theme.Metric.purple
        case .privacy: Theme.good
        case .about: Theme.Card.myHealth
        case .credits: Theme.Card.myHealth
        }
    }
}

/// The exported file, for the share sheet.
struct ExportFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The system share sheet, for a file.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
