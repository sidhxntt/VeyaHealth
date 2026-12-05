import Inject
import SwiftData
import SwiftUI

/// App root: splash and sign-in, then Home and the screens it opens.
struct ContentView: View {
    enum Route: Hashable {
        case dailyMetrics
        case symptomRegistry
        case addSymptom
        case editSymptom(PersistentIdentifier)
        case note(PersistentIdentifier)
        case careChat(PersistentIdentifier)
        /// Care+ about an insight: a lab trend, a dose change, a connection.
        case careTopic(CareTopic)
        case workoutSetup
        case workoutSession(String, Date)
        case documents(DocumentKind)
        case capture(DocumentKind)
        case document(PersistentIdentifier)
        case myHealth
        case goals(GoalProgram)
        case goalsIntro(GoalProgram)
        case goalSetup(GoalProgram, GoalSetupMode)
        case medications
        case addMedication
        case healthProfile
        case challenges
        case challengeChooser
        /// `preset`: a "For women" challenge's name, for Your Own Challenge.
        case challengeSetup(ChallengeKind, preset: String? = nil)
        case challengeStatus(PersistentIdentifier, ChallengeStatusView.Style)
        case challengeLogger(PersistentIdentifier)
        case questMap(PersistentIdentifier)
        case challengeRewards(PersistentIdentifier)
        case challengeResult(PersistentIdentifier)
        case profile
        case legal(LegalDocument)
        case healthCard
        case todayGlance
        case todayCards
        case water
        case history
        case notificationSettings
        case womensHealth
        case mensHealth
        case mind
        case metricsTab(MetricsTab)
        // My Fitness (DESIGN.md › My Fitness).
        case food
        case weight
        case activity
        case fitnessHistory
        case fitnessGoals
        case dietPlans
        case dietPlan
    }

    @ObserveInjection private var inject
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @State private var isSignedIn = false
    /// Past the intro (IntroView) to the splash. It's shown first whenever nobody is signed in (first launch, and
    /// after signing out); an iPhone with a saved session goes straight on, while the account opens.
    @State private var introPassed = SyncEngine.shared.isSignedIn || Self.signsInToDemo
    /// A session saved on this iPhone is opening at launch: the splash waits without its sign-in buttons.
    @State private var restoring = SyncEngine.shared.isSignedIn || Self.signsInToDemo
    /// Shown when sign-in or the first load from the backend fails.
    @AppStorage(AppLock.key) private var lockOn = false
    @State private var locked = AppLock.isOn
    /// The lock is on and not skipped for development (`-skipLock`, `make dev`).
    private var lockActive: Bool { lockOn && !AppLock.skipped }
    /// Set once onboarding is finished. Synced with the account's settings (SyncDefaults),
    /// and cleared when its data is deleted.
    @AppStorage("onboarding.done") private var onboarded = false
    /// The splash and onboarding music, muted with its button.
    @AppStorage(IntroSound.mutedKey) private var introMuted = false
    @AppStorage(ProfileKeys.name) private var name = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @State private var path: [Route] = []
    /// Which of the three places is the root: Home, My Health or My Fitness (`AppNavBar`).
    @State private var tab: AppTab = .home
    /// My Health's side (`MyHealthView`'s own key): set by the navbar.
    @AppStorage("myHealth.mode") private var healthMode = MyHealthView.Mode.health.rawValue
    /// The profile's answers, so the navbar's My Fitness follows its switch.
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @State private var documentsTab: DocumentsHubView.Tab = .records
    /// Which side opened Personal Challenges, for the chooser's presets.
    @State private var challengeContext: ChallengeChooserView.Context = .health

    private var introPlaying: Bool {
        !(isSignedIn && onboarded) && !introMuted && scenePhase == .active
    }

    var body: some View {
        ZStack {
            if isSignedIn && !onboarded {
                OnboardingView(onLeave: { signOut() }) { addMedicines in
                    withAnimation(.easeInOut(duration: 0.45)) { onboarded = true }
                    if addMedicines {
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(450))
                            inHealth(.medications, .addMedication)
                        }
                    }
                }
                .transition(.opacity)
            } else if isSignedIn {
                NavigationStack(path: $path) {
                    Group {
                        switch shownTab {
                        case .home:
                    HomeView(
                        name: displayName,
                        gender: gender,
                        onOpen: { section in
                            switch section {
                            // Straight to the tabs (5 Dec: the five stories before them were removed).
                            case .dailyMetrics: path.append(.dailyMetrics)
                            case .symptomRegistry: path.append(.symptomRegistry)
                            case .labReports: openDocuments(.labReport)
                            case .prescriptions: openDocuments(.prescription)
                            case .medications: inHealth(.medications)
                            case .challenges:
                                challengeContext = .health
                                inHealth(.challenges)
                            }
                        },
                        onOpenChallenge: { challenge in
                            inHealth(.challenges)
                            openChallenge(challenge)
                        },
                        onProfile: { pickTab(.health) },
                        onOpenWorkout: { path.append(.workoutSession($0, $1)) },
                        onOpenHealthProfile: { inHealth(.healthProfile) },
                        onOpenToday: { path.append(.todayGlance) },
                        onOpenTodayCards: { path.append(.todayCards) },
                        onOpenGoals: { inHealth(.goals(.health)) },
                        onOpenWomensHealth: { inHealth(.womensHealth) },
                        onOpenMensHealth: { inHealth(.mensHealth) },
                        onOpenHistory: { inHealth(.history) },
                        onOpenWater: { inHealth(.water) }
                    )
                        default:
                            myHealthScreen(asTab: true)
                        }
                    }
                    // Each place its own screen: a change of place cross-fades whole screens (photograph and all),
                    // rather than morphing one into the other (5 Dec, seamless).
                    .id(shownTab)
                    .transition(.opacity)
                    // Home | My Health | My Fitness, on the three places themselves (DESIGN.md › Navigation bar).
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        AppNavBar(tab: shownTab, fitnessOn: fitnessOn, photo: Self.photo(for: shownTab), onPick: pickTab)
                    }
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(for: Route.self) { route in
                        // Every screen a place opens stands on that place's photograph, seen from inside (5 Dec).
                        destination(for: route)
                            .environment(\.photoTheme, Self.innerPhoto(for: shownTab))
                    }
                }
                .environment(\.openCare, OpenCare { topic in openCare(.careTopic(topic)) })
                .environment(\.openProfile, OpenProfile { if path.last != .profile { path.append(.profile) } })
                .environment(\.openMind, OpenMind { if path.last != .mind { path.append(.mind) } })
                .environment(\.userGender, gender)
                .transition(.opacity)
            } else {
                // The intro, its Get started turning into Sign in with Apple and Google in place (5 Dec: no
                // separate sign-in screen). Signed out by the server, or opening a saved session: at the buttons.
                IntroView(
                    onStart: { introPassed = true },
                    startsAtSignIn: introPassed,
                    waiting: restoring,
                    onApple: { signIn(.apple) },
                    onGoogle: { signIn(.google) },
                    onDemo: { signIn(.demo) }
                )
                .transition(.opacity)
            }
        }
        .overlay {
            if locked && lockActive && isSignedIn {
                LockScreen(onUnlock: unlock)
                    .transition(.opacity)
            }
        }
        // Everything the app shows comes from the backend: SyncEngine fills the store on sign-in.
        .task {
            // Day stamps from before day keys, converted once, before anything reads them (see `Day`).
            DayMigration.run(in: modelContext)
            // Documents a closed app left half-read carry on (on this iPhone, offline too).
            DocumentProcessor.resumeUnfinished(in: modelContext)
            CareTakes.shared.attach(modelContext.container)
            if locked && lockActive { unlock() }
            // Signed in on this iPhone before (the session is in the Keychain): open that account.
            if !isSignedIn && SyncEngine.shared.isSignedIn {
                open(nil)
            } else if !isSignedIn && Self.signsInToDemo {
                signIn(.demo)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                if SyncEngine.shared.phase == .ready {
                    Task { @MainActor in
                        await SyncEngine.shared.refresh()
                        refreshDaily()
                        // The next few days of medicine reminders, topped up every time the app comes back.
                        await MedicationReminders.refreshAll(in: modelContext)
                        // Notifications may have been allowed since (a medicine reminder asks).
                        await PushNotifications.shared.register()
                    }
                }
                if locked && lockActive { unlock() }
            } else if phase == .background, lockActive {
                locked = true
            }
        }
        // A tapped push: open what it's about, now or once signed in (`signInNow`).
        .onReceive(NotificationCenter.default.publisher(for: PushNotifications.open)) { _ in
            if isSignedIn { openPushRoute() }
        }
        // The splash and onboarding play Mind's soft music (CalmSound) while they're up and the app is open,
        // unless muted; it fades out as the app opens, on mute, and when the app goes to the background.
        // Signed out (from Profile, onboarding's back, or the account going away): the intro comes first again.
        .onChange(of: isSignedIn) { _, signedIn in
            if !signedIn && !SyncEngine.shared.sessionEnded { introPassed = false }
        }
        // The server ended the session while the app was open (signed out elsewhere, the account merged or
        // deleted on another iPhone): back to sign-in, straight to its buttons. What's on this iPhone is kept for
        // when the same account signs in again.
        .onChange(of: SyncEngine.shared.sessionEnded) { _, ended in
            guard ended, isSignedIn else { return }
            withAnimation(.easeInOut(duration: 0.45)) {
                isSignedIn = false
                restoring = false
                introPassed = true
                path = []
            }
            Toasts.shared.warning("You\u{2019}ve been signed out", "Sign in again to carry on. What\u{2019}s on this iPhone is kept.", id: "session-ended")
        }
        // Opened from this iPhone's copy, then caught up with the server: rebuild what's worked out from the records.
        .onChange(of: SyncEngine.shared.catchUps) { _, _ in
            refreshDaily()
            Task { @MainActor in await MedicationReminders.refreshAll(in: modelContext) }
        }
        .onChange(of: introPlaying) { _, on in
            if on { CalmSound.shared.play() } else { CalmSound.shared.stop() }
        }
        // The app's toasts live in their own window over everything (DESIGN.md › Toasts).
        .onAppear {
            ToastOverlay.install()
            if introPlaying { CalmSound.shared.play() }
        }
        .enableInjection()
    }

    @ViewBuilder private func destination(for route: Route) -> some View {
        switch route {
        case .dailyMetrics:
            DailyMetricsView(onHome: goHome)
        case .symptomRegistry:
            SymptomRegistryView(
                onHome: goHome,
                onAdd: { path.append(.addSymptom) },
                onOpen: { path.append(.note($0.persistentModelID)) }
            )
        case .addSymptom:
            AddSymptomView(onHome: goHome) { note in
                // Swap the editor for the saved note, so Back returns to the registry.
                path.removeLast()
                path.append(.note(note.persistentModelID))
            }
        case let .editSymptom(id):
            if let note = modelContext.model(for: id) as? SymptomNote {
                AddSymptomView(editing: note, onHome: goHome) { _ in path.removeLast() }
            }
        case let .note(id):
            if let note = modelContext.model(for: id) as? SymptomNote {
                NoteDetailView(
                    note: note,
                    onHome: goHome,
                    onEdit: { path.append(.editSymptom(id)) },
                    onDeleted: { path.removeLast() },
                    onChat: { openCare(.careChat(id)) }
                )
            }
        case let .careChat(id):
            if let note = modelContext.model(for: id) as? SymptomNote {
                CareChatView(note: note, name: displayName)
            }
        case let .careTopic(topic):
            CareChatView(topic: topic, name: displayName)
        case .myHealth:
            myHealthScreen(asTab: false)
        case .profile:
            ProfileView(
                onOpenLegal: { path.append(.legal($0)) },
                onSignOut: signOut,
                onOpenNotifications: { path.append(.notificationSettings) },
                onOpenHealthCard: { path.append(.healthCard) }
            )
        case let .legal(document):
            LegalView(document: document)
        case .healthCard:
            HealthCardView()
        case .todayGlance:
            TodayGlanceView(onOpen: openGlance)
        case .todayCards:
            // Today's cards, moved off Home: the same places to go as they had there.
            TodayCardsView(
                onOpenWorkout: { path.append(.workoutSession($0, $1)) },
                onOpenChallenge: { challenge in
                    inHealth(.challenges)
                    openChallenge(challenge)
                },
                onOpenHealthProfile: { inHealth(.healthProfile) },
                onOpenMedicines: { inHealth(.medications) },
                onOpenGoals: { inHealth(.goals(.health)) },
                onOpenWomensHealth: { inHealth(.womensHealth) },
                onOpenMensHealth: { inHealth(.mensHealth) },
                onOpenGlance: { path.append(.todayGlance) }
            )
        case .water:
            WaterView()
        case .history:
            HistoryView()
        case .notificationSettings:
            NotificationSettingsView()
        case .womensHealth:
            WomensHealthView(
                onOpenMedicines: { path.append(.medications) },
                onOpenLabs: { openDocuments(.labReport) }
            )
        case .mensHealth:
            MensHealthView(onOpenLabs: { openDocuments(.labReport) })
        case .mind:
            MindView(onOpenWomensHealth: { path.append(.womensHealth) })
        case let .metricsTab(tab):
            DailyMetricsView(onHome: goHome, initialTab: tab)
        case .food:
            FoodView(onOpenDietPlans: {
                path.append(DietSettings.load(UserDefaults.standard.string(forKey: DietSettings.key) ?? "") == nil ? .dietPlans : .dietPlan)
            })
        case .dietPlans:
            DietPlansView(onOpenPlan: {
                // From Today's plan's "change the plan", go back to it; otherwise open it in the chooser's place.
                if path.last == .dietPlans { path.removeLast() }
                if path.last != .dietPlan { path.append(.dietPlan) }
            })
        case .dietPlan:
            DietPlanDayView(onChangePlan: { path.append(.dietPlans) })
        case .weight:
            WeightView()
        case .activity:
            ActivityView(onOpenDailyMetrics: { path.append(.metricsTab(.activity)) })
        case .fitnessHistory:
            FitnessHistoryView()
        case .fitnessGoals:
            GoalsHomeView(
                program: .workout,
                onStart: { path.append(.goalSetup(.workout, $0)) },
                onAdd: { path.append(.goalsIntro(.workout)) }
            )
        case .healthProfile:
            HealthProfileView()
        case .challenges:
            ChallengesHomeView(
                onChoose: { path.append(.challengeChooser) },
                onOpen: { openChallenge($0) },
                onOpenPast: { path.append(.challengeResult($0.persistentModelID)) }
            )
        case .challengeChooser:
            ChallengeChooserView(context: challengeContext, onContinue: { path.append(.challengeSetup($0)) }, onPreset: { path.append(.challengeSetup(.custom, preset: $0)) })
        case let .challengeSetup(kind, preset):
            ChallengeSetupView(kind: kind, preset: preset) { challenge in
                // Swap the chooser and form for the "Challenge is on" screen.
                popToChallenges()
                path.append(.challengeStatus(challenge.persistentModelID, .started))
            }
        case let .challengeStatus(id, style):
            if let challenge = loadChallenge(id) {
                ChallengeStatusView(style: style, gradientIndex: challenge.gradientIndex) {
                    popToChallenges()
                    if style == .started {
                        path.append(.challengeLogger(id))
                    } else {
                        challenge.resultSeen = true
                        path.append(.challengeResult(id))
                    }
                }
            }
        case let .challengeLogger(id):
            if let challenge = loadChallenge(id) {
                ChallengeLoggerView(
                    challenge: challenge,
                    onMap: { path.append(.questMap(id)) },
                    onRewards: { path.append(.challengeRewards(id)) },
                    onEnded: { style in endChallenge(id, style: style) }
                )
            }
        case let .questMap(id):
            if let challenge = loadChallenge(id) {
                QuestMapView(challenge: challenge, onEnded: { style in endChallenge(id, style: style) })
            }
        case let .challengeRewards(id):
            if let challenge = loadChallenge(id) {
                ChallengeRewardsView(challenge: challenge)
            }
        case let .challengeResult(id):
            if let challenge = loadChallenge(id) {
                ChallengeResultView(challenge: challenge) { kind in
                    popToChallenges()
                    path.append(.challengeSetup(kind))
                }
            }
        case .medications:
            MedicationsHomeView(onAdd: { path.append(.addMedication) })
        case .addMedication:
            AddMedicationView(onDone: { path.removeLast() })
        case let .goals(program):
            if program == .workout {
                // Personal Workout Plans: a tailored plan; workout goals sit under its Targets.
                WorkoutPlanView(
                    onSetup: { path.append(.workoutSetup) },
                    onOpenSession: { path.append(.workoutSession($0, $1)) },
                    onAddTarget: { path.append(.goalsIntro(.workout)) }
                )
            } else {
                GoalsHomeView(
                    program: program,
                    onStart: { path.append(.goalSetup(program, $0)) },
                    onAdd: { path.append(.goalsIntro(program)) }
                )
            }
        case .workoutSetup:
            WorkoutSetupView {
                while let last = path.last, last != .goals(.workout) { path.removeLast() }
            }
        case let .workoutSession(id, date):
            WorkoutSessionView(sessionID: id, date: date)
        case let .goalsIntro(program):
            GoalsIntroView(program: program, onStart: { path.append(.goalSetup(program, $0)) })
        case let .goalSetup(program, mode):
            GoalSetupFlow(program: program, mode: mode) {
                // Back to the list, which now shows what was just set (My Fitness's Fitness Goals too).
                while let last = path.last, last != .goals(program), last != .fitnessGoals { path.removeLast() }
            }
        case let .documents(kind):
            DocumentsHubView(
                kind: kind,
                tab: $documentsTab,
                onHome: goHome,
                onUpload: { path.append(.capture(kind)) },
                onOpen: { path.append(.document($0.persistentModelID)) }
            )
        case let .capture(kind):
            DocumentCaptureView(
                kind: kind,
                onHome: goHome,
                onRecords: { showDocuments(kind, tab: .records) },
                onTrends: { showDocuments(kind, tab: .trends) }
            ) { document in
                // Swap the capture screen for the new document, so Back returns to the list.
                path.removeLast()
                path.append(.document(document.persistentModelID))
            }
        case let .document(id):
            if let document = modelContext.model(for: id) as? MedicalDocument {
                DocumentDetailView(
                    document: document,
                    onHome: goHome,
                    onRecords: { showDocuments(document.kind, tab: .records) },
                    onUpload: { path.append(.capture(document.kind)) },
                    onTrends: { showDocuments(document.kind, tab: .trends) }
                )
            }
        }
    }

    /// My Health (or My Fitness, by `myHealth.mode`): one of the navbar's places (`asTab`), or pushed.
    private func myHealthScreen(asTab: Bool) -> some View {
            MyHealthView(name: displayName, gender: gender, asTab: asTab, onOpen: { section in
                switch section {
                case .goals: path.append(.goals(.health))
                case .workouts: path.append(.goals(.workout))
                case .medicines: path.append(.medications)
                case .overallProfile: path.append(.healthProfile)
                case .challenges:
                    challengeContext = .health
                    path.append(.challenges)
                case .fitnessChallenges:
                    challengeContext = .fitness
                    path.append(.challenges)
                case .askCare: openCareChat()
                case .healthCard: path.append(.healthCard)
                case .history: path.append(.history)
                case .womensHealth: path.append(.womensHealth)
                case .mensHealth: path.append(.mensHealth)
                case .mind: path.append(.mind)
                case .water: path.append(.water)
                case .food: path.append(.food)
                case .weight: path.append(.weight)
                case .activity: path.append(.activity)
                case .fitnessHistory: path.append(.fitnessHistory)
                case .fitnessGoals: path.append(.fitnessGoals)
                case .askCareFitness:
                    let person = UserProfile.current
                    openCare(.careTopic(.fitness(summary: FitnessCache.summary.careText(targets: FitnessTargets.today, person: person), focus: .general)))
                }
            })
    }

    private var fitnessOn: Bool { HealthDetails.decode(detailsJSON).fitnessOn ?? false }

    /// The place showing: My Fitness only while it's on.
    private var shownTab: AppTab { tab == .fitness && !fitnessOn ? .health : tab }

    /// The photograph each place stands on, for the navbar's glass: the intro's first, second and third pages.
    static func photo(for tab: AppTab) -> PhotoTheme {
        switch tab {
        case .home: .home
        case .health: .health
        case .fitness: .fitness
        }
    }

    /// The photograph the screens a place opens stand on: Home's, My Health's in icy blue, My Fitness's in peach.
    static func innerPhoto(for tab: AppTab) -> PhotoTheme {
        switch tab {
        case .home: .home
        case .health: .healthInner
        case .fitness: .fitnessInner
        }
    }

    /// The navbar: to one of the three places, at its top.
    private func pickTab(_ next: AppTab) {
        // The screens cross-fade on one even ease; the bar runs its own spring (AppNavBar).
        withAnimation(.easeInOut(duration: 0.35)) {
            if next != .home { healthMode = (next == .fitness ? MyHealthView.Mode.fitness : .health).rawValue }
            path = []
            tab = next
        }
    }

    /// A screen of My Health's (medicines, challenges, the Health Profile…), opened from anywhere: My Health becomes
    /// the place underneath it, so back lands there.
    private func inHealth(_ routes: Route...) {
        healthMode = MyHealthView.Mode.health.rawValue
        tab = .health
        path = routes
    }

    private func goHome() {
        path.removeAll()
        tab = .home
    }

    private func loadChallenge(_ id: PersistentIdentifier) -> PersonalChallenge? {
        modelContext.model(for: id) as? PersonalChallenge
    }

    /// Pops back to the Personal Challenges list.
    private func popToChallenges() {
        while let last = path.last, last != .challenges { path.removeLast() }
    }

    /// Running challenges open on the logger. Ended ones show their result first,
    /// unless a Protect power-up can still save them.
    private func openChallenge(_ challenge: PersonalChallenge) {
        let id = challenge.persistentModelID
        switch challenge.outcome {
        case .active:
            path.append(.challengeLogger(id))
        case .passed:
            path.append(.challengeStatus(id, .completed))
        case .failed:
            path.append(challenge.rescue != nil ? Route.challengeLogger(id) : Route.challengeStatus(id, .failed))
        }
    }

    /// A log ended the challenge: back to the list, then the result screen.
    private func endChallenge(_ id: PersistentIdentifier, style: ChallengeStatusView.Style) {
        popToChallenges()
        path.append(.challengeStatus(id, style))
    }

    /// Care+ itself: the chat with the whole Health Profile as its subject, on
    /// top of whatever is open.
    /// Opens a Care+ chat, unless nothing can answer: no Apple Intelligence on this iPhone and Care+ switched
    /// off on the server (`AppConfig.care`). Then a note says it's paused instead.
    private func openCare(_ route: Route) {
        guard CareAdvisor.canAnswer else {
            Toasts.shared.info("Care+ is paused", "It\u{2019}s switched off for now. Try again later.", id: "care-paused")
            return
        }
        path.append(route)
    }

    private func openCareChat() {
        let notes = (try? modelContext.fetch(FetchDescriptor<SymptomNote>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let documents = (try? modelContext.fetch(FetchDescriptor<MedicalDocument>())) ?? []
        openCare(.careTopic(.profile(CrossProfile.build(notes: notes, documents: documents))))
    }

    /// A row on Today at a glance, opened on top of it so Back returns there.
    private func openGlance(_ destination: GlanceDestination) {
        switch destination {
        case let .metrics(tab): path.append(.metricsTab(tab))
        case .medicines: path.append(.medications)
        case let .workoutSession(id, date): path.append(.workoutSession(id, date))
        case .workoutPlan: path.append(.goals(.workout))
        case .goals: path.append(.goals(.health))
        case let .challenge(challenge): openChallenge(challenge)
        case .challenges: path.append(.challenges)
        case .symptoms: path.append(.symptomRegistry)
        case .addSymptom: path.append(.addSymptom)
        case let .note(id): path.append(.note(id))
        case .labs: openDocuments(.labReport)
        case .prescriptions: openDocuments(.prescription)
        case .healthProfile: path.append(.healthProfile)
        }
    }

    private func openDocuments(_ kind: DocumentKind) {
        documentsTab = .records
        path.append(.documents(kind))
    }

    /// Pops back to the Prescriptions or Lab Reports list and switches tab.
    private func showDocuments(_ kind: DocumentKind, tab: DocumentsHubView.Tab) {
        documentsTab = tab
        while let last = path.last, last != .documents(kind) { path.removeLast() }
        if path.last != .documents(kind) { path.append(.documents(kind)) }
    }

    private var gender: Gender { Gender(rawValue: genderRaw) ?? .male }

    /// Today's score into the history (and any missing past days), and every
    /// check run, whenever the app opens or comes back.
    private func unlock() {
        Task { @MainActor in
            if await AppLock.unlock() {
                withAnimation(.easeOut(duration: 0.25)) { locked = false }
            }
        }
    }

    private func refreshDaily() {
        CycleCache.refresh(in: modelContext)
        MensCache.refresh(in: modelContext)
        MindCache.refresh(in: modelContext)
        FitnessCache.refresh(in: modelContext)
        FitnessChallenges.run(in: modelContext)
        ChallengeReminders.refreshAll(in: modelContext)
        NotificationPrefs.scheduleCycle()
        NotificationPrefs.scheduleMens()
        ScoreHistory.update(in: modelContext)
        CheckEngine.run(in: modelContext)
    }
    /// The profile name, trimmed; "there" ("Good evening, there") when it's empty.
    private var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "there" : trimmed
    }

    /// Development: `-signInToDemo` at launch (`make dev`) taps "Use the demo account", so the simulator opens
    /// straight into the demo account. Debug builds only.
    private static var signsInToDemo: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-signInToDemo")
        #else
        false
        #endif
    }

    /// Signs in with Apple, Google or (debug builds) the demo account, then loads the account and opens the app.
    private func signIn(_ method: SyncEngine.SignInMethod) {
        open { try await SyncEngine.shared.signIn(method) }
    }

    /// Runs `signIn` (nil: the session saved on this iPhone), then loads and opens the app. Closing Apple's or
    /// Google's sheet does nothing; anything else is a toast with Try again.
    private func open(_ signIn: (() async throws -> Void)?) {
        Task { @MainActor in
            // However the saved session's opening ends (in, refused, or no connection), the buttons come back.
            defer {
                if restoring { withAnimation(.easeInOut(duration: 0.35)) { restoring = false } }
            }
            do {
                if let signIn { try await signIn() }
                try await signInNow()
            } catch is CancellationError {
            } catch {
                // The sign-in failed, or the backend couldn't be reached or refused. Try again signs in again
                // only if that's what failed.
                Toasts.shared.error("Couldn't sign you in", SyncEngine.describe(error), id: "signin", action: "Try again",
                                    then: ("You're in", "Your data is loaded")) { @MainActor in
                    if let signIn, !SyncEngine.shared.isSignedIn { try await signIn() }
                    try await signInNow()
                }
            }
        }
    }

    private struct SignInFailure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Starts sync and opens the app; throws what went wrong. An account this iPhone already has opens at once
    /// from its copy, even offline. A session the server no longer accepts leaves the sign-in screen up.
    private func signInNow() async throws {
        await SyncEngine.shared.start(in: modelContext)
        if case let .failed(message) = SyncEngine.shared.phase { throw SignInFailure(message: message) }
        guard SyncEngine.shared.phase == .ready else { return }
        refreshDaily()
        withAnimation(.easeInOut(duration: 0.45)) { isSignedIn = true }
        openPushRoute()
        // The next few days of medicine reminders (topped up again on every return to the app).
        await MedicationReminders.refreshAll(in: modelContext)
        await PushNotifications.shared.register()
    }

    /// Opens the screen a tapped push is about (`route`, see server/app/services/push.py), once.
    private func openPushRoute() {
        guard let route = PushNotifications.shared.pendingRoute else { return }
        PushNotifications.shared.pendingRoute = nil
        switch route["screen"] {
        case "documents":
            openDocuments(route["kind"] == "prescription" ? .prescription : .labReport)
        case "medicines":
            inHealth(.medications)
        default:
            break
        }
    }

    private func signOut() {
        withAnimation(.easeInOut(duration: 0.45)) {
            isSignedIn = false
            path = []
            tab = .home
        }
        Task { @MainActor in await SyncEngine.shared.signOut() }
    }
}

#Preview {
    ContentView()
        .modelContainer(for: [SymptomNote.self, MedicalDocument.self, PersonalGoal.self, Medication.self, DoseLog.self, PersonalChallenge.self, ChallengeLog.self, WorkoutPlan.self, WorkoutLog.self], inMemory: true)
}
