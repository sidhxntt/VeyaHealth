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

    var stamp: String { "\(details.count)-\(details.hashValue)-\(height)-\(weight)-\(gender)-\(cycle)-\(mens)-\(mind)-\(fitness)" }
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
/// name and score, the body facts, then grouped glass lists (Health data,
/// Privacy & data, About) and sign out. See DESIGN.md › Profile & Settings.
struct ProfileView: View {
    var onOpenLegal: (LegalDocument) -> Void = { _ in }
    var onSignOut: () -> Void = {}
    var onOpenNotifications: () -> Void = {}
    var onOpenHealthCard: () -> Void = {}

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

    @State private var editing: ProfileEditSheet.Tab?
    @State private var notificationsOn: Bool?
    @State private var confirmingDelete = false
    @State private var confirmingSignOut = false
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
            birthday: birthday > 0 ? Date(timeIntervalSince1970: birthday) : nil,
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
                Button { dismiss() } label: {
                    Image(systemName: "arrow.left")
                        .font(Typography.button)
                        .foregroundStyle(Theme.ink)
                        .frame(width: 44, height: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back")
                Spacer()
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    hero(profile)
                    facts(person)
                        .padding(.top, 16)
                    completeness(person)
                        .padding(.top, 10)

                    group("Your health") {
                        healthRows(person)
                    }

                    group("Health data") {
                        toggleRow("heart.circle.fill", tint: CyclePhase.menstrual.color, title: "Women-friendly", detail: womenFriendlyDetail, isOn: womenFriendly)
                        divider
                        toggleRow("figure.stand", tint: MenStyle.accent, title: "Men-friendly", detail: menFriendlyDetail, isOn: menFriendly)
                        divider
                        toggleRow("figure.run", tint: FitnessStyle.accent, title: "My Fitness", detail: fitnessMode.wrappedValue ? "Workouts, food, weight and activity, next to My Health" : "Turn on for workouts, food and calories, weight and activity", isOn: fitnessMode)
                        if fitnessMode.wrappedValue {
                            divider
                            row("target", tint: FitnessStyle.accent, title: "Fitness goal and targets", detail: "Goal, goal weight, calories, protein and Apple Health", value: (UserProfile.resolvedDetails(detailsJSON, gender: genderRaw).fitnessGoal ?? .keepFit).title) {
                                fitnessSettings = true
                            }
                        }
                        divider
                        toggleRow("applewatch", tint: Theme.Card.metrics, title: "Apple Health and watch", detail: "Sleep, steps and heart rate in Daily Metrics", isOn: $watchConnected)
                        divider
                        row("bell.badge.fill", tint: Theme.Metric.orange, title: "Notifications", detail: "Reminders, alerts, timing and sound", value: notificationsOn.map { $0 ? "On" : "Off in iOS" } ?? "…", action: onOpenNotifications)
                        divider
                        row("sparkles", tint: Theme.Metric.purple, title: "Care+", detail: CareAdvisor.isAvailable ? "Answers and insights are written on your iPhone" : "Answers come from VeyaWell's servers until Apple Intelligence is on", value: CareAdvisor.isAvailable ? "On this iPhone" : "Online", action: nil)
                    }

                    group("Privacy & data") {
                        row("lock.shield.fill", tint: Theme.good, title: "Your data is encrypted", detail: "Notes, reports, prescriptions and logs are kept on this iPhone and in your VeyaWell account, encrypted on our servers.", value: nil, action: nil)
                        divider
                        toggleRow("faceid", tint: Theme.ink, title: "Lock with \(AppLock.biometryName)", detail: "Asks every time VeyaWell comes back from the background", isOn: Binding(get: { lockOn }, set: { value in
                            Task { @MainActor in
                                // Confirm it's you before turning it on or off.
                                if await AppLock.unlock(reason: value ? "Turn on the app lock" : "Turn off the app lock") { lockOn = value }
                            }
                        }))
                        divider
                        row("arrow.counterclockwise", tint: Theme.Metric.purple, title: clearedCare ? "Care+ notes cleared" : "Clear Care+ notes", detail: "Care+ writes its notes on insights again, fresh", value: nil) {
                            CareTakes.shared.clear()
                            withAnimation { clearedCare = true }
                        }
                        divider
                        row("trash.fill", tint: Theme.Metric.red, title: "Delete all my data", detail: "Every record, log, plan and profile detail, here and in your account", value: nil, destructive: true) {
                            confirmingDelete = true
                        }
                    }

                    group("About") {
                        ForEach(Array(LegalDocument.allCases.enumerated()), id: \.element) { index, document in
                            if index > 0 { divider }
                            row(document.symbol, tint: Theme.Card.myHealth, title: document.title, detail: nil, value: nil) {
                                onOpenLegal(document)
                            }
                        }
                        divider
                        row("info.circle.fill", tint: Theme.subtle, title: "Version", detail: nil, value: version, action: nil)
                    }

                    AsyncButton(label: "Sign out", leadingSymbol: "rectangle.portrait.and.arrow.right", tone: .white.opacity(0.75), ink: Theme.ink, instant: true, showsLine: false) {
                        confirmingSignOut = true
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 26)

                    AsyncButton(label: "Delete account", leadingSymbol: "person.crop.circle.badge.xmark", tone: Theme.Metric.red.opacity(0.1), ink: Theme.Metric.red, instant: true, showsLine: false) {
                        deletingAccount = true
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                    .accessibilityHint("Explains what's removed, then asks you to confirm")

                    Text("VeyaWell gives general information, not medical advice.")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 14)
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
        }
        .skyBackground(.myHealth)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
        .sheet(isPresented: $deletingAccount) {
            // The sheet deletes the account on the server itself (its confirm pop); then this iPhone is cleared.
            DeleteAccountSheet(name: name, onDeleted: {
                clearDevice()
                onSignOut()
            })
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .sheet(isPresented: $fitnessSettings) {
            FitnessSettingsSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .sheet(item: $editing) { tab in
            ProfileEditSheet(tab: tab)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        .confirmationDialog("Delete all your data?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) { deleteEverything(signOut: false) }
        } message: {
            Text("Every note, report, prescription, medicine, goal, challenge, workout plan and food and weight log is removed from this iPhone and your account, along with your profile details. You stay signed in. This can't be undone.")
        }
        .confirmationDialog("Sign out of VeyaWell?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive, action: onSignOut)
        } message: {
            Text("Your records stay in your VeyaWell account and come back when you sign in again. This iPhone's copy is removed.")
        }
        .task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            notificationsOn = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        }
        .enableInjection()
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
                .foregroundStyle(Theme.subtle)
            // Edit profile and the Health Card side by side (stacked with large text).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { heroButtons }
                VStack(spacing: 10) { heroButtons }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    @ViewBuilder
    private var heroButtons: some View {
        AsyncButton(label: "Edit profile", leadingSymbol: "pencil", tone: Theme.ink, instant: true, showsLine: false, compact: true) {
            editing = .about
        }
        AsyncButton(label: "Health Card", leadingSymbol: "person.text.rectangle.fill", tone: .white, ink: Theme.ink, instant: true, showsLine: false, compact: true) {
            onOpenHealthCard()
        }
    }

    /// Age, height, weight and BMI; "Add" where they're not set.
    private func facts(_ person: UserProfile) -> some View {
        let age: String = {
            guard birthday > 0 else { return "Add" }
            let years = Calendar.current.dateComponents([.year], from: Date(timeIntervalSince1970: birthday), to: .now).year ?? 0
            return "\(years)"
        }()
        return HStack(spacing: 0) {
            fact(age, label: "Age")
            Rectangle().fill(Theme.ink.opacity(0.08)).frame(width: 1, height: 36)
            fact(heightCm > 0 ? "\(heightCm)" : "Add", label: heightCm > 0 ? "Height, cm" : "Height")
            Rectangle().fill(Theme.ink.opacity(0.08)).frame(width: 1, height: 36)
            fact(weightKg > 0 ? weightKg.formatted(.number.precision(.fractionLength(0...1))) : "Add", label: weightKg > 0 ? "Weight, kg" : "Weight")
            Rectangle().fill(Theme.ink.opacity(0.08)).frame(width: 1, height: 36)
            fact(person.bmi.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "Add", label: person.bmi.map { UserProfile.band(bmi: $0).capitalized(with: nil).replacingOccurrences(of: " Range", with: "") } ?? "BMI")
        }
        .padding(.vertical, 14)
        .glassCard(radius: 24)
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
                    ProgressRing(progress: person.completeness, lineWidth: 5, color: Sky.myHealth.eyebrow, track: .white.opacity(0.7))
                    Text("\(Int((person.completeness * 100).rounded()))%")
                        .font(Typography.caption)
                        .fontWeight(.semibold)
                }
                .frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 2) {
                    Text(done ? "Health details complete" : "\(person.answered) of \(person.checklist.count) health details")
                        .font(Typography.subtext)
                        .fontWeight(.semibold)
                    Text(done ? "Workouts, goals, challenges and Care+ are built around them." : "Next: \(next?.lowercased() ?? ""). The more you add, the better workouts, goals and Care+ fit you.")
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.subtle.opacity(0.7))
            }
            .foregroundStyle(Theme.ink)
            .padding(16)
            .glassCard(radius: 24, shadow: false)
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
    @ViewBuilder private func healthRows(_ person: UserProfile) -> some View {
        let d = person.details
        let conditions = (d.conditions ?? []).map(\.title).sorted() + (d.otherConditions ?? [])
        let allergies = (d.medicineAllergies ?? []) + (d.otherAllergies ?? [])
        let lifestyle = [d.activity?.title, d.work?.title ?? d.otherWork, d.diet?.title ?? d.otherDiet, d.smoking.map { $0 == .yes ? "Smokes" : $0 == .sometimes ? "Smokes sometimes" : $0 == .quit ? "Quit smoking" : "Never smoked" }, d.alcohol.map { $0 == .none ? "No alcohol" : "Alcohol \($0.title.lowercased())" }].compactMap { $0 }
        let contacts = [d.doctorName.map { "Doctor: \($0)" }, d.emergencyName.map { "Emergency: \($0)" }].compactMap { $0 }

        healthRow("cross.case.fill", tint: Theme.Metric.red, title: "Conditions", summary: conditions.isEmpty ? (d.conditions == nil ? nil : "None") : conditions.joined(separator: ", "), tab: .health)
        divider
        healthRow("bandage.fill", tint: Theme.Metric.orange, title: "Injuries and body limits", summary: listed(d.injuries.map { $0.map(\.title).sorted() }, d.otherInjuries), tab: .health)
        divider
        healthRow("allergens", tint: Theme.Metric.purple, title: "Allergies", summary: allergies.isEmpty ? (d.medicineAllergies == nil && d.otherAllergies == nil ? nil : "None") : allergies.joined(separator: ", "), tab: .health)
        if person.womensHealthEnabled {
            divider
            healthRow("figure.stand.dress", tint: Theme.Card.labs, title: "Women's health", summary: person.stage.map { stage in
                [stage.title, d.contraception.flatMap { $0 == .nothing ? nil : $0.title }].compactMap { $0 }.joined(separator: " · ")
            }, tab: .health)
        }
        divider
        healthRow("person.2.fill", tint: Theme.Card.metrics, title: "Family history", summary: listed(d.family.map { $0.map(\.title).sorted() }, d.otherFamily), tab: .health)
        divider
        healthRow("target", tint: Theme.good, title: "Main focus", summary: listed(d.focus.map { $0.map(\.title) }, d.otherFocus, none: nil, separator: " and "), tab: .lifestyle)
        divider
        healthRow("figure.walk", tint: Theme.Card.symptoms, title: "Lifestyle", summary: lifestyle.isEmpty ? nil : lifestyle.joined(separator: " · "), tab: .lifestyle)
        divider
        healthRow("moon.zzz.fill", tint: Theme.Card.metrics, title: "Sleep", summary: d.bedtime.flatMap { bed in d.wakeTime.map { "\(UserProfile.clock(bed)) to \(UserProfile.clock($0))" } }, tab: .lifestyle)
        divider
        healthRow("drop.fill", tint: Theme.Metric.red, title: "Blood group", summary: person.bloodGroup, tab: .about)
        divider
        healthRow("phone.fill", tint: Theme.good, title: "Care contacts", summary: contacts.isEmpty ? nil : contacts.joined(separator: " · "), tab: .lifestyle)
    }

    /// A list answer with your own entries: nil when unanswered, "None" when none.
    private func listed(_ picked: [String]?, _ own: [String]?, none: String? = "None", separator: String = ", ") -> String? {
        let all = (picked ?? []) + (own ?? [])
        if !all.isEmpty { return all.joined(separator: separator) }
        return picked == nil ? nil : none
    }

    private func healthRow(_ symbol: String, tint: Color, title: String, summary: String?, tab: ProfileEditSheet.Tab) -> some View {
        row(symbol, tint: tint, title: title, detail: summary, value: summary == nil ? "Add" : nil) {
            editing = tab
        }
    }

    private func fact(_ value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(value == "Add" ? Typography.subtext : Typography.numeral(22))
                .foregroundStyle(value == "Add" ? Sky.myHealth.eyebrow : Theme.ink)
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Theme.subtle)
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
                .foregroundStyle(Theme.subtle)
                .padding(.leading, 6)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 14)
                .glassCard(radius: 24, shadow: false)
        }
        .padding(.top, 26)
    }

    private var divider: some View {
        Divider().overlay(Theme.ink.opacity(0.06)).padding(.leading, 48)
    }

    private func icon(_ symbol: String, tint: Color) -> some View {
        Image(systemName: symbol)
            .font(Typography.caption)
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func row(_ symbol: String, tint: Color, title: String, detail: String?, value: String?, destructive: Bool = false, action: (() -> Void)?) -> some View {
        let content = HStack(spacing: 12) {
            icon(symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typography.subtext)
                    .foregroundStyle(destructive ? Theme.Metric.red : Theme.ink)
                if let detail {
                    Text(detail)
                        .font(Typography.caption)
                        .foregroundStyle(Theme.subtle)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let value {
                Text(value)
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.subtle)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if action != nil {
                Image(systemName: "chevron.right")
                    .font(Typography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.subtle.opacity(0.7))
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
                        .foregroundStyle(Theme.subtle)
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
        guard signOut else { return clearDevice() }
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
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        CareTakes.shared.clear()
        let defaults = UserDefaults.standard
        for key in [ProfileKeys.name, ProfileKeys.gender, ProfileKeys.birthday, ProfileKeys.heightCm, ProfileKeys.weightKg, ProfileKeys.bloodGroup, ProfileKeys.watchConnected, HealthDetails.key, "healthCard.finish", NotificationPrefs.earlyKey, NotificationPrefs.morningMinuteKey, NotificationPrefs.soundKey, "onboarding.done", AppLock.key, "cycle.summary", "mens.summary", "mind.summary", "fitness.summary", MoodBoosters.key, FoodFavourites.key, FitnessHealth.key] + NotificationPrefs.Kind.allCases.map(\.key) {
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
                        .foregroundStyle(Theme.ink)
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
                Text("\(name.isEmpty ? "Your" : "\(name), your") VeyaWell account and everything in it will be permanently removed from our servers and this iPhone. This can't be undone.")
                    .font(Typography.subtext)
                    .foregroundStyle(Theme.subtle)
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
                    item("applewatch", "Apple Health keeps its own data. VeyaWell only stops reading it.")
                    item("person.badge.key.fill", "If you signed in with Apple, you can also remove VeyaWell in Settings › your name › Sign in with Apple.")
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
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .padding(.top, 4)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, ScreenLayout.margin)
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .skyBackground(.myHealth)
        .preferredColorScheme(.light)
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Typography.eyebrow)
                .eyebrowStyle()
                .foregroundStyle(Theme.subtle)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) { content() }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(radius: 22, shadow: false)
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
