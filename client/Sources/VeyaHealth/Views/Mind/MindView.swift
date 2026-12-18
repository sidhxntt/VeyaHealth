import Inject
import SwiftData
import SwiftUI

/// Mindfulness, from My Health and the Care+ chat: today's mood (a face, a few
/// words, a note), the last 30 days, help that's always one tap away, the
/// check-ins doctors use (PHQ-9, GAD-7, and the Edinburgh scale in pregnancy and
/// after birth, a men's reflection), what's linked to your mood, and tools
/// (breathing, grounding, a thought check, a wind-down). Tailored by
/// Women-friendly and Men-friendly. See DESIGN.md › Mind.
struct MindView: View {
    /// On a photograph (DESIGN.md › Home › On the photograph): its light for the words, its glass.
    @Environment(\.photoTheme) private var photoTheme
    /// Opens Women's Health, to log a period.
    var onOpenWomensHealth: () -> Void = {}

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openCare) private var openCare
    @Environment(\.openURL) private var openURL
    @Query(sort: \MindLog.day) private var logs: [MindLog]
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]
    @AppStorage(HealthDetails.key) private var detailsJSON = ""
    @AppStorage(ProfileKeys.gender) private var genderRaw = Gender.male.rawValue
    @AppStorage(ProfileKeys.name) private var name = ""
    @AppStorage(MoodBoosters.key) private var boostersJSON = "[]"
    @State private var thoughtOffset = 0
    @State private var boosterPick: String?
    private let profileWatch = ProfileWatch()

    @State private var mood: Int?
    @State private var tags: Set<String> = []
    @State private var note = ""
    @State private var editingMood = false
    @State private var checking: MindCheck?
    @State private var tool: Tool?
    @State private var appeared = false
    @State private var tab: MindTab = .today
    @State private var showingHelp = false
    /// Taps, for the Bloom scene behind (a tap on the water drops a ring).
    @State private var sceneInput = SceneInput()

    enum MindTab: Hashable { case today, checks, insights, tools }

    enum Tool: String, Identifiable { case breathe, ground, thought, windDown, panic, gratitude, boosters, sleep; var id: Self { self } }

    private let accent = MindStyle.accent

    /// Mind's teal: `sky` on a sky, its light mint on a dark photograph, its deep teal on the bright Bloom scene.
    private func mint(sky: Color) -> Color {
        guard let photoTheme else { return sky }
        return photoTheme.light ? MindStyle.deep : MindStyle.light
    }

    private var details: HealthDetails { UserProfile.resolvedDetails(detailsJSON, gender: genderRaw) }

    var body: some View {
        let _ = profileWatch.stamp
        let summary = MindSummary(entries: logs.map(\.snapshot))
        let person = UserProfile.current

        VStack(spacing: 0) {
            HStack(spacing: 10) {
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
                // Help is one tap away on every tab.
                Button { showingHelp = true } label: {
                    Label("Get help", systemImage: "phone.fill")
                        .font(Typography.caption)
                        .foregroundStyle(.white)
                        .fixedSize()
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                        .background(summary.safetyFlag ? Theme.Metric.red : accent, in: Capsule())
                }
                .buttonStyle(CardButtonStyle())
                ScoreAvatar()
            }
            .padding(.horizontal, ScreenLayout.margin)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("Mind", color: photoTheme?.tone ?? MindStyle.deep)
                    // "Hi Sid," on one line as the heading; the question under it.
                    SplitHeading(greeting)
                        .padding(.top, 6)

                    sosButton
                        .padding(.top, 16)

                    // After a check-in that mentioned self-harm, help leads every tab.
                    if summary.safetyFlag {
                        helpCard(flagged: true)
                            .padding(.top, 16)
                    }

                    SubTabs(selection: $tab, tabs: [
                        SubTab(value: .today, title: "Today"),
                        // "Checks" fits on one line in a quarter-width tab; the count shows only once there is one.
                        SubTab(value: .checks, title: "Checks", count: checkCount(summary)),
                        SubTab(value: .insights, title: "Insights"),
                        SubTab(value: .tools, title: "Tools"),
                    ])
                    .padding(.top, 20)

                    Group {
                        switch tab {
                        case .today:
                            sleepBanner
                            moodCard(summary)
                                .padding(.top, 16)
                                .opacity(appeared ? 1 : 0)
                                .scaleEffect(appeared ? 1 : 0.94)
                            boosterCard(summary)
                            thoughtCard(summary)
                            gratitudeCard(summary)
                            monthSection(summary)
                            careButton(summary)
                        case .checks:
                            checksSection(summary, person: person)
                            privacySection
                        case .insights:
                            tailored(summary, person: person)
                            linkedSection(summary, person: person)
                            careButton(summary)
                        case .tools:
                            toolsSection
                        }
                    }
                    .transition(.opacity)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(.horizontal, ScreenLayout.margin)
                .padding(.bottom, 36)
                .animation(.snappy, value: tab)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .skyBackground(.symptoms)
        .environment(\.sceneInput, sceneInput)
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .global).onEnded { sceneInput.touch($0.location) })
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(photoTheme?.scheme ?? .light)
        .sheet(isPresented: $showingHelp) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("You're not alone")
                        .font(Typography.cardTitle)
                        .accessibilityAddTraits(.isHeader)
                    Text("Talking to someone helps, even when it feels like it won't. These calls are free and confidential.")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                    helpCard(flagged: summary.safetyFlag)
                    careButton(summary)
                }
                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                .padding(ScreenLayout.margin)
            }
            .skyBackground(.symptoms, entrance: .zoom)
            .presentationDetents([.medium, .large])
            .photoSheet(photoTheme)
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
        }
        .sheet(item: $checking) { check in
            MindCheckSheet(check: check)
                .presentationDetents([.large])
                .photoSheet(photoTheme)
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
        }
        // Every tool takes the whole screen.
        .fullScreenCover(item: $tool) { tool in
            switch tool {
            case .breathe: BreathingSheet()
            case .ground: GroundingScreen()
            case .thought: ThoughtCheckScreen()
            case .windDown: WindDownScreen()
            case .panic: PanicScreen()
            case .gratitude: GratitudeScreen()
            case .boosters: BoostersScreen()
            case .sleep: SleepSoundsScreen()
            }
        }
        .onAppear {
            MindCache.refresh(in: context)
            withAnimation(.spring(duration: 0.8, bounce: 0.25).delay(0.1)) { appeared = true }
        }
        .enableInjection()
    }

    // MARK: SOS and Today cards

    /// Panic SOS: one tap to a full-screen calm-down.
    private var sosButton: some View {
        Button { tool = .panic } label: {
            HStack(spacing: 12) {
                Image(systemName: "bolt.heart.fill")
                    .font(.system(size: 18, weight: .bold))
                    .frame(width: 42, height: 42)
                    .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.22)), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("Panic SOS")
                        .font(Typography.button)
                    Text("Feeling overwhelmed? Calm down now")
                        .font(Typography.caption)
                        .opacity(0.9)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Color(hex: 0xF0907A), Color(hex: 0xD9667A)], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .chunky()
        }
        .buttonStyle(CardButtonStyle())
        .accessibilityHint("Opens a guided calm-down with breathing and help lines")
    }

    /// While sleep sounds play: when they fade, and Stop.
    @ViewBuilder
    private var sleepBanner: some View {
        if let end = CalmSound.shared.sleepEnd {
            HStack(spacing: 12) {
                Image(systemName: "moon.stars.fill")
                    .foregroundStyle(Color(hex: 0x8F7CF0))
                Text("Sleep sounds until \(end.formatted(date: .omitted, time: .shortened))")
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Button("Stop") { CalmSound.shared.cancelSleep() }
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.deep ?? .white))
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background((photoTheme?.cream ?? Theme.ink), in: Capsule())
            }
            .padding(14)
            .adaptiveGlass(radius: 20, shadow: false)
            .padding(.top, 16)
        }
    }

    /// Today's thought: a kind line picked for how the week has felt, with stickers to throw at it
    /// (Construct's reactions, `ThoughtStickersCard`).
    private func thoughtCard(_ summary: MindSummary) -> some View {
        ThoughtStickersCard(thought: Affirmations.today(summary, offset: thoughtOffset)) {
            withAnimation(.easeInOut(duration: 0.3)) { thoughtOffset += 1 }
        }
        .padding(.top, 14)
    }

    /// Three good things: today's, or a nudge to write them, with the streak.
    private func gratitudeCard(_ summary: MindSummary) -> some View {
        let today = summary.gratitudeToday
        let streak = summary.gratitudeStreak
        let gold = Color(hex: 0xE0A93B)
        return Button { tool = .gratitude } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "sun.max.fill")
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(gold, in: Circle())
                    Text("Three good things")
                        .font(Typography.button)
                    Spacer(minLength: 6)
                    if streak > 0 {
                        Label("\(streak)", systemImage: "flame.fill")
                            .font(Typography.caption)
                            .foregroundStyle(gold)
                    }
                }
                if let today {
                    ForEach(Array(today.lines.prefix(3).enumerated()), id: \.offset) { _, line in
                        Label(line, systemImage: "sparkle")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(streak > 0 ? "Keep your \(streak)-day streak: what went well today?" : "What went well today? Noticing good things trains your mind to find more.")
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .multilineTextAlignment(.leading)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .adaptiveGlass(radius: 24, shadow: false)
        }
        .buttonStyle(CardButtonStyle())
        .padding(.top, 14)
    }

    /// On a low day: one thing from your mood boosters, or a nudge to make the list.
    @ViewBuilder
    private func boosterCard(_ summary: MindSummary) -> some View {
        if summary.lowToday {
            let list = MoodBoosters.decode(boostersJSON)
            let warm = Color(hex: 0xE0805A)
            VStack(alignment: .leading, spacing: 10) {
                Label("Something that helps you", systemImage: "heart.fill")
                    .font(Typography.caption)
                    .foregroundStyle(warm)
                if let pick = boosterPick ?? list.first {
                    Text(pick)
                        .font(Typography.cardTitle)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button {
                            context.insert(MindLog(kind: .booster, note: pick))
                            try? context.save()
                            MindCache.refresh(in: context)
                            withAnimation(.snappy) { boosterPick = nil }
                        } label: {
                            Label("Done it", systemImage: "checkmark")
                                .font(Typography.caption)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background(warm, in: Capsule())
                        }
                        .buttonStyle(CardButtonStyle())
                        Button {
                            withAnimation(.snappy) { boosterPick = list.filter { $0 != pick }.randomElement() ?? pick }
                        } label: {
                            Label("Another", systemImage: "shuffle")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.8)), in: Capsule())
                        }
                        .buttonStyle(CardButtonStyle())
                    }
                } else {
                    Text("A rough day. Make a short list of small things that help you, and Mind will suggest one when you need it.")
                        .font(Typography.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                    Button { tool = .boosters } label: {
                        Label("Make my list", systemImage: "plus")
                            .font(Typography.caption)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(warm, in: Capsule())
                    }
                    .buttonStyle(CardButtonStyle())
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(warm.opacity(0.14), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(warm.opacity(0.3), lineWidth: 1))
            .padding(.top, 14)
        }
    }

    private func checkCount(_ summary: MindSummary) -> Int? {
        let count = summary.entries.filter { MindCheck.check($0.kind) != nil }.count
        return count > 0 ? count : nil
    }

    private func careButton(_ summary: MindSummary) -> some View {
        AsyncButton(label: "Talk it through with Care+", leadingSymbol: "sparkles", tone: (photoTheme?.cream ?? Theme.ink), instant: true, showsLine: false) {
            showingHelp = false
            openCare(.mind(summary: summary.careText))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 20)
    }

    private var greeting: String {
        let first = name.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        return "\(first.isEmpty ? "Hello" : "Hi \(first)"),\nhow are you, really?"
    }

    // MARK: Mood

    @ViewBuilder
    private func moodCard(_ summary: MindSummary) -> some View {
        let today = summary.today
        VStack(alignment: .leading, spacing: 14) {
            if let today, !editingMood, let value = today.values.first {
                HStack(spacing: 14) {
                    Text(MindStyle.faces[min(max(Int(value) - 1, 0), 4)])
                        .font(Typography.numeral(48))
                        .frame(width: 76, height: 76)
                        .background(MindStyle.color(value).opacity(0.22), in: Circle())
                        .overlay(Circle().stroke(MindStyle.color(value), lineWidth: 3))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Today: \(MindStyle.words[min(max(Int(value) - 1, 0), 4)].lowercased())")
                            .font(Typography.cardTitle)
                            .fixedSize(horizontal: false, vertical: true)
                        if !today.tags.isEmpty {
                            Text(today.tags.joined(separator: " · "))
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(summary.streak > 1 ? "\(summary.streak) days in a row" : "Logged")
                            .font(Typography.caption)
                            .foregroundStyle(mint(sky: accent))
                    }
                    Spacer(minLength: 0)
                }
                Button("Change today's mood") {
                    mood = Int(value)
                    tags = Set(today.tags)
                    withAnimation(.snappy) { editingMood = true }
                }
                .font(Typography.caption)
                .foregroundStyle(mint(sky: MindStyle.deep))
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    Text("How are you feeling today?")
                        .font(Typography.cardTitle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // Construct's marble pick: a marble in a track of five dips, one per mood. Roll it, flick it,
                // or tap a word; where it settles is today's mood. It wears the colour of the mood it's over.
                // Nothing is picked until you touch it: it waits, faded, in the middle.
                MarblePick(
                    options: MindStyle.words,
                    marks: MindStyle.faces.map { Text($0) },
                    colors: MindStyle.colors,
                    selected: mood.map { $0 - 1 },
                    label: "How you're feeling today"
                ) { index in
                    withAnimation(.snappy) { mood = index + 1 }
                }
                .padding(.vertical, 4)
                if mood != nil {
                    Text("What's going on? (optional)")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    FlowLayout(spacing: 6) {
                        ForEach(MindStyle.tags, id: \.self) { tag in
                            let isOn = tags.contains(tag)
                            Button {
                                withAnimation(.snappy) { if isOn { tags.remove(tag) } else { tags.insert(tag) } }
                            } label: {
                                Text(tag)
                                    .font(Typography.caption)
                                    .foregroundStyle(isOn ? (photoTheme?.deep ?? Color.white) : (photoTheme?.cream ?? Theme.ink))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(isOn ? (photoTheme?.cream ?? accent) : (photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: Capsule())
                            }
                            .buttonStyle(CardButtonStyle())
                        }
                    }
                    TextField("A few words, if you like", text: $note, axis: .vertical)
                        .font(Typography.subtext)
                        .lineLimit(1...4)
                        .padding(12)
                        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white.opacity(0.7)), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    AsyncButton(
                        label: "Save",
                        symbol: "checkmark",
                        tone: accent,
                        savingLine: "Saving your mood…",
                        savedLine: "Mood saved",
                        action: { try saveMood() },
                        onSaved: resetMood
                    )
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // A soft wash of the chosen (or logged) mood's colour.
            if let shade = mood.map({ Double($0) }) ?? (editingMood ? nil : today?.values.first) {
                LinearGradient(colors: [MindStyle.color(shade).opacity(0.18), .clear], startPoint: .top, endPoint: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            }
        }
        .adaptiveGlass(radius: 30)
    }

    /// Saves today's mood; the button then shows "Saved" and `resetMood` closes the editor.
    private func saveMood() throws {
        guard let mood else { return }
        // One mood a day: changing it replaces today's.
        for log in logs where log.kind == .mood && Day.calendar.isDateInToday(log.day) { context.delete(log) }
        context.insert(MindLog(kind: .mood, values: [Double(mood)], tags: MindStyle.tags.filter(tags.contains), note: note.trimmingCharacters(in: .whitespacesAndNewlines)))
        try context.save()
        MindCache.refresh(in: context)
    }

    private func resetMood() {
        withAnimation(.snappy) {
            editingMood = false
            self.mood = nil
            tags = []
            note = ""
        }
    }

    // MARK: Help

    private func helpCard(flagged: Bool) -> some View {
        let lines = MindHelp.lines
        let contact = details.emergencyName.flatMap { name in details.emergencyPhone.map { (name, $0) } }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "phone.fill")
                    .font(Typography.caption)
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(flagged ? Theme.Metric.red : accent, in: Circle())
                Text(flagged ? "You don't have to carry this alone" : "Need someone to talk to now?")
                    .font(Typography.button)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if flagged {
                Text("A recent check-in mentioned thoughts of harming yourself. Please reach out today: a call is free and confidential. If you're in danger right now, call emergency services.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(lines, id: \.self) { line in
                Button {
                    if let url = MindHelp.url(line.number) { openURL(url) }
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(line.name)
                                .font(Typography.subtext)
                            if !line.detail.isEmpty {
                                Text(line.detail)
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Label(line.number, systemImage: "phone.fill")
                            .font(Typography.caption)
                            .foregroundStyle(.white)
                            .fixedSize()
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(line.name == "Emergency" ? Theme.Metric.red : accent, in: Capsule())
                    }
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                }
                .buttonStyle(CardButtonStyle())
            }
            // Outside the countries listed, the directory finds a free line where they are.
            if !MindHelp.hasLocalLine {
                Link(destination: MindHelp.directory) {
                    Label("Find a free helpline in your country", systemImage: "globe")
                        .font(Typography.caption)
                        .foregroundStyle(mint(sky: accent))
                }
            }
            if let contact {
                Button {
                    if let url = MindHelp.url(contact.1) { openURL(url) }
                } label: {
                    HStack(spacing: 10) {
                        Text("Call \(contact.0), your trusted contact")
                            .font(Typography.subtext)
                            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Image(systemName: "phone.arrow.up.right.fill")
                            .foregroundStyle(mint(sky: accent))
                    }
                }
                .buttonStyle(CardButtonStyle())
            } else {
                Text("Add a trusted contact in Edit profile › About you to call them from here.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((flagged ? Theme.Metric.red : accent).opacity(0.1), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke((flagged ? Theme.Metric.red : accent).opacity(0.3), lineWidth: 1))
    }

    // MARK: Month

    private func monthSection(_ summary: MindSummary) -> some View {
        let days = summary.days(30)
        return section("Your last 30 days", symbol: "calendar") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 10), spacing: 6) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, item in
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(item.mood.map { MindStyle.color($0) } ?? (photoTheme?.cream ?? Theme.ink).opacity(0.06))
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            if Day.calendar.isDateInToday(item.day) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous).stroke((photoTheme?.cream ?? Theme.ink), lineWidth: 1.5)
                            }
                        }
                        .accessibilityLabel("\(item.day.formatted(.dateTime.day().month())): \(item.mood.map { MindStyle.words[Int($0) - 1] } ?? "not logged")")
                }
            }
            HStack(spacing: 10) {
                ForEach(0..<5, id: \.self) { index in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 3).fill(MindStyle.colors[index]).frame(width: 10, height: 10)
                        Text(MindStyle.words[index])
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .fixedSize()
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { stats(summary) }
                VStack(alignment: .leading, spacing: 4) { stats(summary) }
            }
            if !summary.topTags.isEmpty {
                Text("Most often: " + summary.topTags.map { "\($0.0.lowercased()) (\($0.1))" }.joined(separator: ", "))
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func stats(_ summary: MindSummary) -> some View {
        Text(summary.average.map { "Average \(MindStyle.words[min(max(Int($0.rounded()) - 1, 0), 4)].lowercased())" } ?? "No moods yet")
            .font(Typography.caption)
        Text("· \(summary.days(30).compactMap { $0.mood }.count) of 30 days logged")
            .font(Typography.caption)
            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        if summary.streak > 1 {
            Text("· \(summary.streak)-day streak")
                .font(Typography.caption)
                .foregroundStyle(mint(sky: accent))
        }
    }

    // MARK: Check-ins

    private func checks(for person: UserProfile) -> [MindCheck] {
        var out: [MindCheck] = []
        if person.womensHealthEnabled, person.isPregnant || person.isPostpartum { out.append(.epds) }
        out += [.phq9, .gad7]
        if person.mensHealthEnabled { out.append(.menSigns) }
        return out
    }

    private func checksSection(_ summary: MindSummary, person: UserProfile) -> some View {
        section("Check-ins", symbol: "checklist") {
            Text("Every couple of weeks is enough. Your scores are private to your account.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(checks(for: person)) { check in
                let last = summary.latest(check.kind)
                let history = summary.history(check.kind).suffix(4)
                Button { checking = check } label: {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(check.title)
                                .font(Typography.subtext)
                                .fixedSize(horizontal: false, vertical: true)
                            if let last {
                                let band = check.band(last.score)
                                Text("\(last.score) of \(check.maxScore) · \(band.title) · \(last.day.formatted(.dateTime.day().month(.abbreviated)))")
                                    .font(Typography.caption)
                                    .foregroundStyle(band.color)
                                    .fixedSize(horizontal: false, vertical: true)
                                if history.count > 1 {
                                    Text("Before: " + history.dropLast().map { "\($0.score)" }.joined(separator: " → "))
                                        .font(Typography.caption)
                                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                }
                            } else {
                                Text(check.kind == .epds ? "Recommended in pregnancy and the year after birth" : "Not done yet")
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 8)
                        Text(last == nil ? "Start" : "Again")
                            .font(Typography.caption)
                            .foregroundStyle(.white)
                            .fixedSize()
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(accent, in: Capsule())
                    }
                    .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                    .padding(.vertical, 6)
                }
                .buttonStyle(CardButtonStyle())
            }
        }
    }

    // MARK: Tailored

    @ViewBuilder
    private func tailored(_ summary: MindSummary, person: UserProfile) -> some View {
        if person.womensHealthEnabled {
            section("Mood and your body", symbol: "heart.circle.fill") {
                ForEach(Array(womensLines(summary, person: person).enumerated()), id: \.offset) { _, line in
                    bullet(line)
                }
                // Where each half of this is logged, one tap away.
                if (person.stage ?? .periods).tracksCycle {
                    HStack(spacing: 8) {
                        if summary.today == nil { logLink("Log today's mood", symbol: "face.smiling") { tab = .today } }
                        logLink("Log your period", symbol: "drop.fill", tint: CyclePhase.menstrual.color, action: onOpenWomensHealth)
                    }
                    .padding(.top, 4)
                }
            }
        }
        if person.mensHealthEnabled {
            section("For men", symbol: "figure.stand") {
                bullet("Low mood in men often looks like anger, drinking more, working all hours or going quiet, not sadness. The \"How it can show up in men\" check-in above looks for those.")
                if person.details.alcohol == .often {
                    bullet("Alcohol, from your profile: it lifts mood for an hour and lowers it for days. Try a few alcohol-free days and see how your mood logs change.")
                }
                if let mood = MensCache.summary.mood, mood.score >= 3 {
                    bullet("Your Men's Health mood check-in on \(mood.day.formatted(.dateTime.day().month(.abbreviated))) was low. The longer PHQ-9 above shows more.")
                }
                bullet("A call with a mate counts. Pick one person and message them today: it doesn't have to be about how you feel.")
            }
        }
    }

    /// Women's mood against the cycle (the 5 days before a period against the
    /// rest), pregnancy, after birth and menopause.
    private func womensLines(_ summary: MindSummary, person: UserProfile) -> [String] {
        var out: [String] = []
        let stage = person.stage ?? .periods
        switch stage {
        case .pregnant:
            out.append("Worry and mood swings are common in pregnancy, but low mood that lasts 2 weeks or more is worth telling your midwife or doctor. The Edinburgh check above is the one they use.")
        case .postpartum:
            out.append("The baby blues (tearful, up and down) usually pass by 2 weeks. If it lasts longer, or feels heavier, that can be postnatal depression: common, not your fault, and treatable. The Edinburgh check above is the one your doctor uses.")
        case .perimenopause, .menopause:
            out.append("Hormone changes around menopause can bring low mood, anxiety and poor sleep. Hot flushes at night make it worse; your doctor has treatments that help both.")
        default:
            break
        }
        if stage.tracksCycle {
            let cycle = CycleCache.summary
            let calendar = Day.calendar
            let moods = summary.days(90).compactMap { item in item.mood.map { (item.day, $0) } }
            if cycle.starts.count >= 2, moods.count >= 10 {
                let before = moods.filter { item in cycle.starts.contains { start in
                    let gap = calendar.dateComponents([.day], from: item.0, to: start).day ?? 99
                    return gap >= 1 && gap <= 5
                } }.map { $0.1 }
                let rest = moods.filter { item in !cycle.starts.contains { start in
                    let gap = calendar.dateComponents([.day], from: item.0, to: start).day ?? 99
                    return gap >= 1 && gap <= 5
                } }.map { $0.1 }
                if before.count >= 3, !rest.isEmpty {
                    let a = before.reduce(0, +) / Double(before.count)
                    let b = rest.reduce(0, +) / Double(rest.count)
                    if b - a >= 0.8 {
                        out.append("Your mood dips in the 5 days before your period: \(String(format: "%.1f", a)) against \(String(format: "%.1f", b)) on other days. That's PMS for many women; if it's severe enough to disrupt your life, ask your doctor about PMDD.")
                    } else {
                        out.append("Your mood holds steady across your cycle, from \(moods.count) days logged.")
                    }
                }
            } else {
                out.append("Log your mood most days and your periods in Women's Health: after two cycles, this shows whether your mood follows your cycle.")
            }
        }
        if out.isEmpty { out.append("Sleep, movement and time with people help mood most. Your logs above show what works for you.") }
        return out
    }

    // MARK: Linked

    private func linkedSection(_ summary: MindSummary, person: UserProfile) -> some View {
        let lines = linked(summary, person: person)
        return section("What's linked to your mood", symbol: "point.3.connected.trianglepath.dotted") {
            if lines.isEmpty {
                Text("Log your mood for a week and this shows how it moves with your sleep, steps and notes.")
                    .font(Typography.caption)
                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                    .fixedSize(horizontal: false, vertical: true)
                if summary.today == nil {
                    logLink("Log today's mood", symbol: "face.smiling") { tab = .today }
                        .padding(.top, 2)
                }
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: line.symbol)
                        .font(Typography.caption)
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(line.color, in: Circle())
                    Text(line.text)
                        .font(Typography.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private struct Linked { let symbol: String; let color: Color; let text: String }

    /// Mood against sleep, steps, symptom notes, new mind medicines and alcohol.
    /// Sleep and steps are sample data until Apple Health is connected.
    private func linked(_ summary: MindSummary, person: UserProfile) -> [Linked] {
        var out: [Linked] = []
        let days = summary.days(30).compactMap { item in item.mood.map { (item.day, $0) } }
        func mean(_ list: [Double]) -> Double { list.reduce(0, +) / Double(max(list.count, 1)) }
        if days.count >= 7 {
            let calendar = Day.calendar
            let short = days.filter { SampleDaily.values(for: calendar.date(byAdding: .day, value: -1, to: $0.0) ?? $0.0).sleep < 6.5 }.map { $0.1 }
            let long = days.filter { SampleDaily.values(for: calendar.date(byAdding: .day, value: -1, to: $0.0) ?? $0.0).sleep >= 7 }.map { $0.1 }
            if short.count >= 2, long.count >= 2 {
                let gap = mean(long) - mean(short)
                out.append(Linked(symbol: "moon.zzz.fill", color: Theme.Metric.purple, text: gap >= 0.5
                    ? "Your mood is better after 7+ hours of sleep (\(String(format: "%.1f", mean(long))) against \(String(format: "%.1f", mean(short))) after short nights)."
                    : "Your mood is about the same after short and long nights."))
            }
            let active = days.filter { SampleDaily.values(for: $0.0).steps >= 8000 }.map { $0.1 }
            let still = days.filter { SampleDaily.values(for: $0.0).steps < 5000 }.map { $0.1 }
            if active.count >= 2, still.count >= 2, mean(active) - mean(still) >= 0.5 {
                out.append(Linked(symbol: "figure.walk", color: Theme.Metric.orange, text: "More active days are better days: \(String(format: "%.1f", mean(active))) on 8,000+ steps against \(String(format: "%.1f", mean(still))) under 5,000."))
            }
        }
        let since = Day.calendar.date(byAdding: .day, value: -30, to: .now) ?? .now
        let related = notes.filter { $0.createdAt >= since && [.mood, .sleep, .fatigue, .head].contains($0.category) }
        if related.count >= 2 {
            out.append(Linked(symbol: "note.text", color: Theme.Card.symptoms, text: "\(related.count) mood, sleep, tiredness or headache notes in 30 days. They often travel together; Care+ can read them with your mood."))
        }
        let sixty = Day.calendar.date(byAdding: .day, value: -60, to: .now) ?? .now
        if let rx = documents.first(where: { $0.kind == .prescription && $0.category == .mind && $0.createdAt >= sixty }) {
            out.append(Linked(symbol: "pills.fill", color: Theme.Card.medicines, text: "\(rx.items.first?.name ?? rx.displayTitle) started on \(rx.createdAt.formatted(.dateTime.day().month(.abbreviated))). The first weeks can feel up and down; tell your doctor how your mood changes, and don't stop it suddenly."))
        }
        if person.details.alcohol == .often, !person.mensHealthEnabled {
            out.append(Linked(symbol: "wineglass", color: Theme.Metric.red, text: "Alcohol most weeks, from your profile. It can lower mood and sleep for days after."))
        }
        if summary.lowRun >= 3 {
            out.append(Linked(symbol: "exclamationmark.circle.fill", color: Theme.Metric.orange, text: "\(summary.lowRun) low days in a row. That's a good moment for the mood check above, or a word with someone you trust."))
        }
        return out
    }

    // MARK: Tools

    /// One Mind tool as a card in the deck: a Tonic tile (`ToolTile`) in its screen's colours, and what
    /// it does for the panel.
    private struct ToolCard {
        let tool: Tool
        let title: String
        let detail: String
        let symbol: String
        let colors: [Color]
        let about: String
        let number: String
        let unit: String
        let words: [String]
        let drawing: ToolTile.Drawing
        let ground: ToolTile.Ground
        let value: Double
    }

    private static func lobe(_ hex: UInt32, _ opacity: Double = 1, core: Double, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> ToolTile.Lobe {
        ToolTile.Lobe(color: Color(hex: hex).opacity(opacity), core: core, box: CGRect(x: x, y: y, width: w, height: h))
    }

    private var toolCards: [ToolCard] {
        let journal = logs.filter { $0.kind == .journal && !$0.tags.contains("Tomorrow") }.count
        let streak = MindSummary(entries: logs.map(\.snapshot)).gratitudeStreak
        let boosters = MoodBoosters.decode(UserDefaults.standard.string(forKey: MoodBoosters.key) ?? "[]").count
        let sleepEnd = CalmSound.shared.sleepEnd
        let sleepLeft = max(0, sleepEnd.map { $0.timeIntervalSinceNow } ?? 0)
        // The boosters tile heats with your list, from Tonic's cool mauve toward its hot ember.
        let heat = min(1, Double(boosters) / 10)
        let warmth = Color(hex: 0x5D5674).mix(with: Color(hex: 0xC2452A), by: heat)
        return [
            ToolCard(tool: .breathe, title: "Breathe", detail: "1–5 minutes, with calm sound", symbol: "wind", colors: [Color(hex: 0x2E9C8F), Color(hex: 0x1F6E66)],
                     about: "Box 4·4·4·4, Relax 4·7·8 or Even 5·5. A soft shape fills as you breathe in and empties as you breathe out.",
                     number: "3", unit: "min", words: ["Breath and pulse"], drawing: .wave,
                     ground: .init(colors: [Color(hex: 0x18A7A0), Color(hex: 0x0C6F78)], start: UnitPoint(x: 0.3, y: 0), end: UnitPoint(x: 0.7, y: 1), lobes: [
                         Self.lobe(0x7DF3E6, core: 0.18, 40, -70, 230, 230), Self.lobe(0x06454F, core: 0.3, -90, 90, 240, 240), Self.lobe(0x28BEE6, 0.7, core: 0.2, 60, 110, 190, 170),
                     ]), value: 0),
            ToolCard(tool: .ground, title: "Ground", detail: "5-4-3-2-1, when your mind races", symbol: "hand.raised.fill", colors: [Color(hex: 0x3E7C8C), Color(hex: 0x2E3F66)],
                     about: "Five things you can see, four you can touch, three you can hear, two you can smell, one you can taste.",
                     number: "", unit: "", words: ["See", "Taste"], drawing: .bubbles,
                     ground: .init(colors: [Color(hex: 0x071226), Color(hex: 0x030812)], start: .top, end: .bottom, lobes: [
                         Self.lobe(0x1C60D6, 0.62, core: 0.18, -4, 20, 200, 200), Self.lobe(0x1496AA, 0.3, core: 0.2, 70, 120, 170, 150), Self.lobe(0x3E7C8C, 0.35, core: 0.2, -60, -80, 220, 180),
                     ]), value: 0),
            ToolCard(tool: .thought, title: "Thought check", detail: journal > 0 ? "\(journal) written so far" : "Catch a thought, find a kinder one", symbol: "text.bubble.fill", colors: [Color(hex: 0x4A64A8), Color(hex: 0x1C2C4A)],
                     about: "What happened, the thought, how much you believe it, a kinder way to see it, and how much you believe it now. Saved to your journal.",
                     number: "\(journal)", unit: "written", words: [journal > 0 ? "Kinder each time" : "Catch a thought"], drawing: .bars,
                     ground: .init(colors: [Color(hex: 0x4A64A8), Color(hex: 0x2E3F7A), Color(hex: 0x1C2C4A)], start: .top, end: .bottom, lobes: [
                         Self.lobe(0x0E1830, core: 0.34, -9, 24, 200, 210), Self.lobe(0x8FA8F0, 0.8, core: 0.3, -60, -120, 300, 200), Self.lobe(0x6A5BC4, 0.5, core: 0.2, 60, 120, 180, 160),
                     ]), value: 0),
            ToolCard(tool: .windDown, title: "Wind down", detail: "A guided routine before sleep", symbol: "moon.stars.fill", colors: [Color(hex: 0x6A5BC4), Color(hex: 0x2A2558)],
                     about: "Screens away, lights low, park tomorrow's thoughts, then three slow 4·7·8 breaths.",
                     number: "4", unit: "steps", words: ["Before sleep"], drawing: .ring,
                     ground: .init(colors: [Color(hex: 0x6A5BC4), Color(hex: 0x2A2558)], start: UnitPoint(x: 0.3, y: 0), end: UnitPoint(x: 0.7, y: 1), lobes: [
                         Self.lobe(0xB9A8FF, core: 0.18, 40, -70, 230, 230), Self.lobe(0x15123A, core: 0.3, -90, 90, 240, 240), Self.lobe(0x7FA8E8, 0.6, core: 0.2, 60, 110, 190, 170),
                     ]), value: 0.75),
            ToolCard(tool: .gratitude, title: "Three good things", detail: "A gentle daily habit for mood", symbol: "sun.max.fill", colors: [Color(hex: 0xD99A3B), Color(hex: 0x7A4A2E)],
                     about: "Someone who was kind, something you enjoyed, something you handled well. One entry a day, with the last few to reread.",
                     number: "\(streak)", unit: streak == 1 ? "day" : "days", words: ["Days in a row"], drawing: .dots,
                     ground: .init(colors: [Color(hex: 0xD8431A), Color(hex: 0xD99A3B), Color(hex: 0x7A4A2E)], start: .leading, end: .trailing, lobes: [
                         Self.lobe(0xFF6A1F, core: 0.26, -70, -50, 200, 200), Self.lobe(0xF2C46B, core: 0.24, 76, -34, 150, 150), Self.lobe(0x180E28, 0.6, core: 0.2, 30, 120, 150, 110),
                     ]), value: Double(min(7, streak)) / 7),
            ToolCard(tool: .boosters, title: "Mood boosters", detail: "Small things that help you", symbol: "heart.fill", colors: [Color(hex: 0xE0805A), Color(hex: 0x5A3A44)],
                     about: "Your own list of small things that help. Try one at random when you need it; on a low day, Mind suggests one.",
                     number: "\(boosters)", unit: "on your list", words: [boosters == 0 ? "Make your list" : "Try one now"], drawing: .slider,
                     ground: .init(colors: [warmth, warmth], start: .top, end: .bottom, lobes: [
                         ToolTile.Lobe(color: Color(hex: 0xC9799A).mix(with: Color(hex: 0xC2452A).mix(with: Color(hex: 0xFFA25E), by: 0.55), by: heat), core: 0.22,
                                       box: CGRect(x: -80 + heat * 150, y: -20, width: 220, height: 170)),
                         Self.lobe(0x463E60, 0.9, core: 0.3, 80, -60, 190, 170),
                         Self.lobe(0xE2A0B2, 0.5, core: 0.06, -40, 120, 260, 130),
                     ]), value: heat),
            ToolCard(tool: .sleep, title: "Sleep sounds",
                     detail: sleepEnd.map { "Playing until \($0.formatted(date: .omitted, time: .shortened))" } ?? "Soft music with a 15, 30 or 60 min timer",
                     symbol: "moon.zzz.fill", colors: [Color(hex: 0x3A2F7A), Color(hex: 0x0E1028)],
                     about: "Soft music to fall asleep to. It keeps playing with your phone locked, then fades out on its own.",
                     number: sleepEnd == nil ? "30" : "\(Int(sleepLeft / 60))", unit: "min", words: [sleepEnd == nil ? "15, 30 or 60" : "Playing"], drawing: .ring,
                     ground: .init(colors: [Color(hex: 0x3A2F7A), Color(hex: 0x0E1028)], start: .top, end: .bottom, lobes: [
                         Self.lobe(0x7F6BE0, 0.7, core: 0.18, -4, 20, 200, 200), Self.lobe(0x05061A, core: 0.3, 70, 120, 170, 150), Self.lobe(0xC7B8F5, 0.35, core: 0.2, 40, -70, 200, 180),
                     ]), value: sleepEnd == nil ? 1 : sleepLeft / max(CalmSound.shared.sleepLength, 1)),
        ]
    }

    /// The tools as the same card deck as the symptom notes (Construct's aura deck), each card a Tonic tile:
    /// flick through the pile or fan it out, tap a card to lift it and read what it does, and the pill opens it.
    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pick one for right now. Each opens full screen, with calm sound if you want it.")
                .font(Typography.subtext)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
            CardDeck(
                items: toolCards,
                key: { $0.tool.rawValue },
                cardHeight: { _ in 380 },
                glow: { $0.colors.first ?? MindStyle.accent },
                words: CardDeckWords(title: "Tools", one: "tool", many: "tools"),
                action: CardDeckAction(
                    title: { "Open \($0.title)" },
                    short: "Open",
                    ink: .white,
                    label: "Open this tool",
                    perform: { tool = $0.tool }
                ),
                describe: { "\($0.title). \($0.detail)" },
                card: { item, front in toolFace(item, front: front) },
                info: { item in
                    // One line, never cut: the tool's line, or just "Full screen" when it's too long.
                    ViewThatFits(in: .horizontal) {
                        toolInfo(item.symbol, item.detail, tint: item.colors.first ?? MindStyle.accent)
                        toolInfo(item.symbol, "Full screen, with calm sound", tint: item.colors.first ?? MindStyle.accent)
                    }
                },
                panel: { item in
                    Text(item.about)
                        .font(Typography.subtext)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .adaptiveGlass(radius: 22)
                }
            )
            .frame(height: 600)
        }
        .padding(.top, 16)
    }

    private func toolInfo(_ symbol: String, _ text: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(text).lineLimit(1)
        }
        .font(Typography.caption)
        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
        .fixedSize()
    }

    /// A tool's card: a Tonic tile in its screen's colours. Only the front card moves.
    private func toolFace(_ item: ToolCard, front: Bool) -> some View {
        ToolTile(title: item.title, line: item.detail, number: item.number, unit: item.unit, words: item.words,
                 drawing: item.drawing, ground: item.ground, value: item.value, front: front)
    }

    private var privacySection: some View {
        section("Your privacy", symbol: "lock.fill") {
            Text("Moods, check-ins and thought checks are private to your account and encrypted, and notifications never say what they're about.")
                .font(Typography.caption)
                .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                .fixedSize(horizontal: false, vertical: true)
            Toggle(isOn: Binding(get: { details.mindInReports ?? false }, set: { value in
                var copy = details
                copy.mindInReports = value
                detailsJSON = copy.json
            })) {
                Text("Include check-in scores in doctor PDFs")
                    .font(Typography.subtext)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(Theme.good)
        }
    }

    // MARK: Pieces

    /// A small pill that takes you to where something is logged.
    private func logLink(_ title: String, symbol: String, tint: Color = MindStyle.accent, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(Typography.caption)
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(tint, in: Capsule())
        }
        .buttonStyle(CardButtonStyle())
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle().fill(accent).frame(width: 6, height: 6).padding(.top, 6)
            Text(text)
                .font(Typography.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(Typography.caption)
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(accent, in: Circle())
                Text(title)
                    .font(Typography.button)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .adaptiveGlass(radius: 24, shadow: false)
        .padding(.top, 14)
    }
}
