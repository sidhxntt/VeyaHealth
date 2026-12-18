import Inject
import SwiftData
import SwiftUI
import UserNotifications

/// Care+ chat about one symptom note or one insight (`CareTopic`: a lab trend, a
/// dose change, a connection, a Daily Metrics insight), all of it inside the screen
/// of a talk box (Construct Design's talk-box, `TalkBox`) that fills the phone: only
/// the conversation as bubbles (yours black on the right, Care+ white on the left;
/// nothing before you ask) and suggested questions; you type on the white key. The
/// device's keys work the chat: the keyboard key types, holding the white key listens
/// (real speech, `CareSpeech`) and sends when you let go, the dark key sends. Before
/// you've asked anything, a few quiet seconds and it plays its demo on the screen.
/// Every answer is grounded in the Health Profile (`HealthContext`): the records it
/// used show as chips under it. Answers come from Apple's on-device model.
/// See DESIGN.md › Care+ chat and › Care+ everywhere.
struct CareChatView: View {
    /// Never on a photograph: everything here is on the talk box's own pale screen, so the words are ink (the
    /// photograph's cream made "Ask Care+", the topic and the suggested questions white on white). Nil on purpose,
    /// and cleared for everything inside too.
    private let photoTheme: PhotoTheme? = nil
    enum Subject {
        case note(SymptomNote)
        case topic(CareTopic)
    }

    let subject: Subject
    var name = "there"

    init(note: SymptomNote, name: String = "there") {
        self.subject = .note(note)
        self.name = name
    }

    init(topic: CareTopic, name: String = "there") {
        self.subject = .topic(topic)
        self.name = name
    }

    private struct Message: Identifiable, Equatable {
        let id = UUID()
        let fromCare: Bool
        /// Grows as the answer is written, word by word.
        var text: String
        /// The profile records this answer drew on.
        var references: [HealthContext.Reference] = []
        /// Your first question carries the reference you came from ("ALT rise · …").
        var reference: String?
        /// Numbers to call, under the answer: once Care+ has shown them they stay for
        /// the rest of the chat (`CareSafety`).
        var lines: [CareSafety.HelpLine] = []
        /// This week's magazine story on what the answer is about, under it ("Read more in The Health Edit").
        var story: StoryLink?
    }

    /// A story in the kept issue: its position there and its headline.
    private struct StoryLink: Equatable {
        let index: Int
        let headline: String
    }

    /// What you opened Care+ from (a card's take, an insight, a note): shown as a reference chip above
    /// the questions until you ask your first one.
    private struct Attached {
        let title: String
        let text: String
        let symbol: String
        let color: Color
    }

    private var attached: Attached? {
        switch subject {
        case let .note(note):
            let first = note.text.split(whereSeparator: \.isNewline).first.map(String.init) ?? note.text
            return Attached(title: first, text: note.text, symbol: note.category.symbol, color: HealthSource.symptoms.color)
        case let .topic(topic):
            // Ask Care+ about the whole profile isn't about one thing: no chip.
            guard topic.id != "profile" else { return nil }
            if topic.isMagazine {
                // A story from The Health Edit: its headline and standfirst.
                let dek = topic.summary.components(separatedBy: "\n\n").dropFirst().first ?? ""
                return Attached(title: topic.title, text: dek, symbol: "newspaper", color: topic.source.color)
            }
            let take = CareTakes.shared.text(for: topic) ?? topic.take
            return Attached(title: topic.title, text: take.isEmpty ? topic.summary : take, symbol: topic.source.symbol, color: topic.source.color)
        }
    }

    /// The chip shows until your first question.
    private var askedAnything: Bool { messages.contains { !$0.fromCare } }

    static let firstQuestion = "What could this be, and what helps?"
    private static let reminderQuestion = "Remind me to log tomorrow"
    private static let noteSuggestions = [firstQuestion, "What can I eat?", "When should I see a doctor?", "Is it contagious?", reminderQuestion]

    private var suggestions: [String] {
        switch subject {
        case let .note(note):
            // Women-friendly and Men-friendly: one question each, second in the list.
            let person = UserProfile.current
            var list = Self.noteSuggestions
            if person.mensHealthEnabled {
                list.insert(note.category == .urinary ? "Could this be my prostate?" : "Could this be linked to my blood pressure?", at: 1)
            }
            if person.womensHealthEnabled {
                let stage = person.stage ?? .periods
                let her = note.category == .period
                    ? "Is this normal for a period?"
                    : stage == .pregnant ? "Is this normal in pregnancy?" : "Could this be linked to my cycle?"
                list.insert(her, at: 1)
            }
            return list
        case let .topic(topic): return topic.questions
        }
    }

    /// The talk box in the paper pool's blue, the same as Ask Care+'s punch grill on My Health: deep teal
    /// holes, shading and send key, and a pale aqua light through the grill.
    static let tone = Color(hex: 0x1FA5BA)
    private static let ink = Color(hex: 0x042630)
    private static let glint = Color(red: 176 / 255, green: 236 / 255, blue: 246 / 255)

    @ObserveInjection private var inject
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.openURL) private var openURL
    @Environment(\.openMagazine) private var openMagazine
    @Query(sort: \SymptomNote.createdAt) private var notes: [SymptomNote]
    @Query private var documents: [MedicalDocument]
    @Query(sort: \Medication.createdAt) private var medications: [Medication]
    @Query(sort: \ScoreSnapshot.day, order: .reverse) private var snapshots: [ScoreSnapshot]
    @State private var messages: [Message] = []
    @State private var context: HealthContext.Context?
    @State private var draft = ""
    @State private var thinking = false
    @State private var asked: Set<String> = []
    @FocusState private var typing: Bool
    @State private var speech = CareSpeech()
    @State private var demo = TalkDemo()
    /// Last touch anywhere on the device; six quiet seconds later the demo may play.
    @State private var lastTouch = Date.now
    @State private var quiet = true
    /// You've asked something in this visit: the demo stays away from then on.
    @State private var askedHere = false
    @State private var answers = 0
    @State private var answeredAt: Date?
    @State private var sendDown = false
    @State private var referenceOpen = false
    @State private var referenceHeight: CGFloat = 0

    /// The demo plays only before you've asked anything, after six untouched seconds, and never under
    /// Reduce Motion.
    private var demoOn: Bool {
        !reduced && quiet && !askedHere && !typing && !speech.listening && !thinking && draft.isEmpty
    }

    /// The talk box, filling the display, with `edges` kept clear for the status bar and the home indicator.
    private func talkBox(edges: EdgeInsets) -> some View {
        TalkBox(
            tone: Self.tone,
            ink: Self.ink,
            glint: Self.glint,
            hearing: hearing,
            editing: typing,
            level: speech.listening ? speech.level : nil,
            glyph: thinking ? .thinking : .none,
            ping: answers + demo.shown,
            sending: sendDown || (demoOn && demo.phase == .send),
            edges: edges,
            onBack: { dismiss() },
            onType: {
                touched()
                typing = true
            },
            onHoldStart: {
                touched()
                typing = false
                Task { await speech.start() }
            },
            onHoldEnd: {
                touched()
                Task {
                    let said = await speech.stop()
                    draft = ""
                    if !said.isEmpty { send(said) }
                }
            },
            onSend: {
                touched()
                withAnimation(.easeOut(duration: 0.1)) { sendDown = true }
                send(draft)
                Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    withAnimation(.easeOut(duration: 0.1)) { sendDown = false }
                }
            }
        ) {
            field
        } screen: {
            screen
        }
    }

    private var hearing: Bool { speech.listening || (demoOn && demo.hearing) }

    var body: some View {
        // The box fills the whole display, under the status bar and the home indicator; its screen starts just
        // under the status bar (14pt into its room, `edges`). The keys sit low, 24pt into the home indicator's room (keys bottom 10pt above
        // the strip's own bottom margin), so the screen gets that height too. The keyboard still pushes it up.
        GeometryReader { geo in
            // With the keyboard up the bottom inset is the keyboard's (the box already ends at its top): the keys sit
            // right on it. Counting it as the home indicator's room pushed the grill and keys up to the screen's top.
            let bottom = geo.safeAreaInsets.bottom
            let keyboardUp = bottom > 60
            talkBox(edges: EdgeInsets(top: max(0, geo.safeAreaInsets.top - 14), leading: 0,
                                      bottom: keyboardUp ? 0 : max(0, bottom - 24), trailing: 0))
                .ignoresSafeArea(.container)
        }
        .background(Self.tone.ignoresSafeArea())
        .environment(\.photoTheme, nil)
        .toolbar(.hidden, for: .navigationBar)
        .preferredColorScheme(.light)
        .onAppear {
            start()
            // Every time you land here, it opens playing the demo, made from your records.
            demo.asks = demoAsks()
            askedHere = false
            quiet = true
        }
        .task(id: lastTouch) {
            // It opens playing the demo; after a touch, six quiet seconds bring it back.
            guard !quiet else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { quiet = true }
        }
        .task(id: demoOn) {
            if demoOn { await demo.play() } else { demo.stop() }
        }
        .task(id: answeredAt) {
            guard answeredAt != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { answeredAt = nil }
        }
        .onChange(of: speech.transcript) {
            // The request writes itself into the field while you speak.
            if speech.listening { draft = speech.transcript }
        }
        .onChange(of: typing) { if typing { touched() } }
        .onChange(of: speech.trouble) {
            // With no status line on the screen, Care+ says it in the chat.
            guard let trouble = speech.trouble else { return }
            let text = trouble == .denied
                ? "I can't hear you yet. Turn on the microphone and speech recognition for Veya Health in Settings, or tap Ask Care+ to type."
                : "Speaking isn't available right now. Tap Ask Care+ to type your question."
            withAnimation(.snappy) { messages.append(Message(fromCare: true, text: text)) }
        }
        .enableInjection()
    }

    private func touched() {
        lastTouch = .now
        quiet = false
    }

    // MARK: The screen

    /// Everything Care+ is, inside the talk box's screen.
    private var screen: some View {
        VStack(spacing: 0) {
            ZStack {
                conversation
                    .opacity(demoOn ? 0 : 1)
                if demoOn {
                    TalkDemoScreen(demo: demo, tone: Self.tone)
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.3), value: demoOn)
            composer
                .padding(.bottom, 14)
        }
    }

    private var conversation: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Only what you ask and what Care+ answers: nothing is there before you ask.
                    ForEach(messages) { message in
                        bubble(message)
                            .id(message.id)
                            .transition(.scale(scale: 0.92, anchor: message.fromCare ? .bottomLeading : .bottomTrailing).combined(with: .opacity))
                    }

                    // What "scroll to the end" aims at.
                    Color.clear
                        .frame(height: 1)
                        .id(Self.bottomID)
                }
                .padding(.horizontal, 14)
                .padding(.top, 16)
                .padding(.bottom, 10)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            // Opens on the latest messages and stays there as they grow, but a
            // short chat sits at the top, right under the header.
            .defaultScrollAnchor(.top, for: .alignment)
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .defaultScrollAnchor(.bottom, for: .sizeChanges)
            .onScrollPhaseChange { _, phase in
                // Only your own scrolling counts: the chat scrolls itself to the end when it opens,
                // which mustn't stop the demo.
                if phase == .interacting { touched() }
            }
            .task { scrollToEnd(proxy) }
            .onChange(of: messages) { scrollToEnd(proxy) }
            .onChange(of: thinking) { scrollToEnd(proxy) }
        }
    }

    // MARK: Messages

    private func bubble(_ message: Message) -> some View {
        let shape = message.fromCare
            ? UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 6, bottomTrailingRadius: 20, topTrailingRadius: 20, style: .continuous)
            : UnevenRoundedRectangle(topLeadingRadius: 20, bottomLeadingRadius: 20, bottomTrailingRadius: 6, topTrailingRadius: 20, style: .continuous)
        return HStack(alignment: .bottom, spacing: 8) {
            if !message.fromCare {
                Spacer(minLength: 48)
            }
            VStack(alignment: .leading, spacing: 10) {
                if let reference = message.reference {
                    // The reference this first question was asked with.
                    Label(reference, systemImage: "paperclip")
                        .font(Typography.caption)
                        .foregroundStyle(.white.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(message.text)
                    .font(Typography.subtext)
                    .foregroundStyle(message.fromCare ? (photoTheme?.cream ?? Theme.ink) : (photoTheme?.deep ?? .white))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if message.fromCare && !message.lines.isEmpty {
                    helpLines(message.lines)
                }
                if message.fromCare && !message.references.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Based on")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        FlowLayout(spacing: 6) {
                            ForEach(message.references) { reference in
                                Label(reference.title, systemImage: reference.source.symbol)
                                    .font(Typography.caption)
                                    .foregroundStyle(reference.source.color)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(reference.source.color.opacity(0.12), in: Capsule())
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                if message.fromCare, let story = message.story {
                    // This week's magazine has a story on it: it opens there.
                    Button { openMagazine(story.index) } label: {
                        Label("Read more in The Health Edit: \(story.headline)", systemImage: "newspaper")
                            .font(Typography.caption)
                            .foregroundStyle(photoTheme?.cream ?? Theme.ink)
                            .multilineTextAlignment(.leading)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background((photoTheme?.cream ?? Theme.ink).opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Read more in The Health Edit: \(story.headline)")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            // On a photograph Care+ speaks on the glass, you on a cream bubble.
            .background(message.fromCare ? (photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white) : (photoTheme?.cream ?? Theme.ink), in: shape)
            if message.fromCare { Spacer(minLength: 32) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel((message.fromCare ? "Care+: " : "You: ") + message.text)
    }

    /// Numbers to call, under a Care+ answer: one row each, and a tap dials it. Shown
    /// for anything safety screened (`CareSafety`), and they stay for the rest of the chat.
    private func helpLines(_ lines: [CareSafety.HelpLine]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(lines) { line in
                Button {
                    if let url = line.callURL { openURL(url) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "phone.fill")
                            .font(Typography.caption)
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Self.tone, in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(line.name) \u{00B7} \(line.number)")
                                .font(Typography.caption)
                                .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                                .fixedSize(horizontal: false, vertical: true)
                            if !line.detail.isEmpty {
                                Text(line.detail)
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(Typography.caption)
                            .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Self.tone.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(CardButtonStyle())
                .accessibilityLabel("Call \(line.name) on \(line.number)")
            }
            // Nowhere near them has a crisis line of its own in our list: the worldwide
            // directory does, and it's free.
            if let directory = CareSafety.directory() {
                Link(destination: directory) {
                    Label("Find a free helpline in your country", systemImage: "globe")
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.tone ?? Sky.pool.eyebrow))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: Composer

    /// Suggested questions that haven't been asked. The field is on the device's white key.
    private var composer: some View {
        let remaining = suggestions.filter { !asked.contains($0) }
        return VStack(spacing: 8) {
            if let attached, !askedAnything {
                referenceChip(attached)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            if !remaining.isEmpty && !thinking {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(remaining, id: \.self) { question in
                            Button {
                                touched()
                                send(question)
                            } label: {
                                Text(question)
                                    .font(Typography.caption)
                                    .foregroundStyle((photoTheme?.tone ?? Sky.pool.eyebrow))
                                    .padding(.horizontal, 14)
                                    .frame(height: 34)
                                    .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white), in: Capsule())
                                    .overlay(Capsule().strokeBorder(Self.tone.opacity(0.35), lineWidth: 1))
                            }
                            .buttonStyle(CardButtonStyle())
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
                .transition(.opacity)
            }
        }
        .padding(.top, 6)
        .animation(.snappy, value: thinking)
        .animation(.snappy, value: askedAnything)
    }

    /// What you opened Care+ from, beside its source icon; tap to read it all.
    private func referenceChip(_ ref: Attached) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Reading the reference doesn't stop the demo.
            Button {
                withAnimation(.snappy) { referenceOpen.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: ref.symbol)
                        .font(Typography.caption)
                        .foregroundStyle(.white)
                        .frame(width: 24, height: 24)
                        .background(ref.color, in: Circle())
                    // Wraps rather than cut off with "…".
                    Text(ref.title)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.cream ?? Theme.ink))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.down")
                        .font(Typography.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .rotationEffect(.degrees(referenceOpen ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reference: \(ref.title)")
            .accessibilityHint(referenceOpen ? "Hides the full text" : "Shows the full text")

            if referenceOpen {
                ScrollView {
                    Text(ref.text)
                        .font(Typography.caption)
                        .foregroundStyle((photoTheme?.soft ?? Theme.subtle))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { referenceHeight = $0 }
                }
                // As tall as the text, up to 140pt (then it scrolls): no empty space under short text.
                .frame(height: min(140, max(16, referenceHeight)))
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background((photoTheme.map { $0.cream.opacity(0.1) } ?? Color.white), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Self.tone.opacity(0.35), lineWidth: 1))
        .padding(.horizontal, 14)
    }

    /// What you type, on the device's white key beside its mic. Return or the dark key sends.
    private var field: some View {
        // The prompt in ink, not the system's pale grey.
        TextField("Ask Care+", text: $draft, prompt: Text("Ask Care+").foregroundStyle((photoTheme?.cream ?? Theme.ink)))
            .font(Typography.subtext)
            .foregroundStyle((photoTheme?.cream ?? Theme.ink))
            .lineLimit(1)
            .focused($typing)
            .submitLabel(.send)
            .onSubmit { send(draft) }
            .disabled(speech.listening)
    }

    /// This week's magazine story on what was asked (or, failing that, on what Care+ answered), one this person's
    /// records point to first; never the story the chat is about, one already linked, or a sensitive one. Worked out
    /// on this iPhone from the kept issue. See DESIGN.md › Health magazine.
    private func storyLink(question: String, answer: String) -> StoryLink? {
        guard AppConfig.shared.magazine, let issue = MagazineIssue.saved else { return nil }
        var current: Int?
        var about = question
        switch subject {
        case let .topic(topic):
            if topic.isMagazine { current = topic.id.split(separator: ":").last.flatMap { Int($0) } }
            if topic.id != "profile" { about = "\(topic.title). \(question)" }
        case let .note(note):
            about = "\(note.category.title). \(question)"
        }
        let match = MagazineMatch(notes: notes, documents: documents)
        let asked = HealthTopic.in(about)
        guard let index = match.story(on: asked, in: issue, except: current)
            ?? match.story(on: HealthTopic.in(answer), in: issue, except: current),
            !messages.contains(where: { $0.story?.index == index }) else { return nil }
        return StoryLink(index: index, headline: issue.stories[index].headline)
    }

    private func buildContext() -> HealthContext.Context {
        switch subject {
        case let .note(note): HealthContext.build(for: note, notes: notes, documents: documents, medications: medications)
        case let .topic(topic): HealthContext.build(topic: topic, notes: notes, documents: documents, medications: medications)
        }
    }

    private static let bottomID = "chat.bottom"

    /// Scrolls to the end now and again after the layout settles: the
    /// suggestions coming back change the composer's height after a reply lands.
    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        Task { @MainActor in
            for delay in [60, 380] {
                try? await Task.sleep(for: .milliseconds(delay))
                withAnimation(.snappy) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
        }
    }

    // MARK: The demo, from your records

    /// The talk box's demo, made from your own records: your health score as a ring, how each part of
    /// the Health Profile is doing as a split, today's medicines as a list, and your symptom notes over
    /// the last four weeks as a calendar. Parts with nothing in them are left out; with no records at
    /// all it plays the starter list.
    private func demoAsks() -> [TalkDemo.Ask] {
        var asks: [TalkDemo.Ask] = []
        let calendar = Day.calendar
        let today = calendar.startOfDay(for: .now)
        let todayKey = Day.key(of: today, calendar: calendar)

        if let snap = snapshots.first {
            asks.append(TalkDemo.Ask(
                say: "How is my health score doing?", kind: .ring,
                title: "Health score · \(snap.band)",
                big: "\(snap.score)", unit: "out of 100",
                filled: max(1, min(8, Int((Double(snap.score) / 100 * 8).rounded()))),
                action: "\(snap.helping) helping · \(snap.watch) to watch"
            ))
            let parts: [(HealthSource, Double)] = [
                (.metrics, snap.metrics), (.labs, snap.labs), (.prescriptions, snap.prescriptions), (.symptoms, snap.symptoms),
            ]
            asks.append(TalkDemo.Ask(
                say: "How is each part of my health doing?", kind: .split,
                title: "Your Health Profile", sub: "\(snap.score)",
                rows: parts.map { source, value in
                    TalkDemo.Row(label: source.short, value: "\(Int((value * 100).rounded()))", fraction: value, color: source.color)
                }
            ))
        }

        if !medications.isEmpty {
            let due = medications.filter { $0.isDue(on: todayKey) }
            let done = due.filter { med in med.dueTimes(on: todayKey).allSatisfy { med.log(at: $0, on: todayKey)?.takenAt != nil } }
            let ordered = due + medications.filter { !$0.isDue(on: todayKey) }
            asks.append(TalkDemo.Ask(
                say: "Which medicines are due today?", kind: .list,
                title: "Medicines today",
                sub: due.isEmpty ? "None due today" : "\(done.count) of \(due.count) taken",
                rows: ordered.prefix(4).map { med in
                    let isDue = med.isDue(on: todayKey)
                    return TalkDemo.Row(
                        label: "\(med.name) \(med.doseText)",
                        ticked: done.contains { $0 === med },
                        struck: !isDue,
                        note: isDue ? "" : (med.schedule == .asNeeded ? "as needed" : "not today")
                    )
                }
            ))
        }

        // The last four weeks, from the Monday three weeks before this one.
        let weekday = (calendar.component(.weekday, from: today) + 5) % 7 // Monday 0
        if let start = calendar.date(byAdding: .day, value: -(weekday + 21), to: today) {
            let recent = notes.filter { $0.createdAt >= start }
            if !recent.isEmpty {
                let marks = Set(recent.compactMap { calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: $0.createdAt)).day })
                let last = recent.map(\.createdAt).max() ?? today
                asks.append(TalkDemo.Ask(
                    say: "When did I note symptoms lately?", kind: .month,
                    title: "Symptom notes", sub: "Last 4 weeks",
                    marks: marks.sorted(),
                    foot: "Last: \(last.formatted(.dateTime.weekday(.wide)))",
                    footSub: "\(recent.count) note\(recent.count == 1 ? "" : "s")"
                ))
            }
        }

        return asks.isEmpty ? TalkDemo.starter : asks
    }

    // MARK: Talking

    /// Gets the Health Profile ready for answers. The chat starts empty: no greeting, no pinned card,
    /// nothing until you ask.
    private func start() {
        if context == nil { context = buildContext() }
    }

    private func send(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !thinking else { return }
        askedHere = true
        typing = false
        draft = ""
        asked.insert(question)
        // The chat so far, before this question joins it: Care+ reads it, so a follow-up
        // ("what about the second one?") has something to mean, and so a crisis said
        // earlier keeps its help lines on screen.
        let history = messages.map { CareSafety.Turn(fromCare: $0.fromCare, text: $0.text) }
        // Numbers Care+ has already shown stay with every answer after them.
        let shown = messages.last { !$0.lines.isEmpty }?.lines ?? []
        withAnimation(.snappy) {
            messages.append(Message(fromCare: false, text: question, reference: askedAnything ? nil : attached?.title))
            thinking = true
        }
        let profile = context ?? buildContext()
        context = profile
        let about = subject
        let first = question == Self.firstQuestion
        Task {
            // The reminder is the app's own work, not a question for a model.
            if case let .note(note) = about, question == Self.reminderQuestion {
                land(Message(fromCare: true, text: await scheduleReminder(for: note), lines: shown), at: nil)
                return
            }
            let kind: CareAdvisor.Subject = switch about {
            case let .note(note): first ? .firstRead(note.text) : .note(note.text)
            case let .topic(topic): topic.isMagazine
                ? .story(id: topic.id, headline: topic.title, text: topic.summary)
                : .insight("\(topic.title). \(topic.summary)")
            }
            // The answer's bubble appears with its first words and grows as more arrive.
            var growing: Int?
            let answer = await CareAdvisor.answer(question, history: history, about: kind, profile: profile.text) { soFar in
                if let growing, messages.indices.contains(growing) {
                    messages[growing].text = soFar
                } else {
                    withAnimation(.snappy) {
                        messages.append(Message(fromCare: true, text: soFar, lines: shown))
                        thinking = false
                    }
                    growing = messages.count - 1
                }
            }
            // The crisis reply stands on its own: no record chips under it.
            let references = answer.isCrisis ? [] : profile.references
            let story = answer.isCrisis || !answer.lines.isEmpty ? nil : storyLink(question: question, answer: answer.text)
            land(
                Message(fromCare: true, text: answer.text, references: references, lines: answer.lines.isEmpty ? shown : answer.lines, story: story),
                at: growing
            )
            if first, case let .note(note) = about { note.careResponse = answer.text }
        }
    }

    /// Puts an answer on screen, either in the bubble that's been growing or as a new one.
    private func land(_ message: Message, at index: Int?) {
        withAnimation(.snappy) {
            if let index, messages.indices.contains(index) {
                // The bubble keeps its own identity, so the words settle rather than
                // the whole row being replaced.
                messages[index].text = message.text
                messages[index].references = message.references
                messages[index].lines = message.lines
                messages[index].story = message.story
            } else {
                messages.append(message)
            }
            thinking = false
        }
        // The grill sends a ring of light, and a rising pair says it's done.
        answers += 1
        answeredAt = .now
        BoardSound.talk(.done)
    }

    /// A one-off nudge tomorrow at the time this note was written.
    private func scheduleReminder(for note: SymptomNote) async -> String {
        guard NotificationPrefs.isOn(.followUps) else {
            return "Symptom follow-ups are turned off. Turn them on in Profile › Notifications and I can remind you."
        }
        guard await MedicationReminders.requestPermission() else {
            return "Notifications are off for Veya Health. Turn them on in Settings and I can remind you."
        }
        let calendar = Day.calendar
        let time = calendar.dateComponents([.hour, .minute], from: note.createdAt)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)),
              let fire = calendar.date(bySettingHour: time.hour ?? 20, minute: time.minute ?? 0, second: 0, of: tomorrow)
        else { return "I couldn't set that reminder. Please try again." }

        let content = UNMutableNotificationContent()
        content.title = "How are you feeling today?"
        content.body = "Add a note to your Symptom Registry so Care+ can spot what's changing."
        content.sound = NotificationPrefs.sound
        let request = UNNotificationRequest(
            identifier: "note.reminder.\(Int(fire.timeIntervalSince1970))",
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: Day.trigger(fire), repeats: false)
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
        return "Done. I'll remind you tomorrow at \(fire.formatted(date: .omitted, time: .shortened)) to log how you feel."
    }
}
