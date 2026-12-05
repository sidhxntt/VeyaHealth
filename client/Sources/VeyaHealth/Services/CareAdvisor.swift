import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Care+: short, cautious reads from Apple's on-device model on a symptom note or
/// an insight (a lab trend, a dose change, a connection), grounded in the user's
/// Health Profile when it's given (see `HealthContext`). Needs iOS 26 with Apple
/// Intelligence; otherwise it says so. See DESIGN.md › Care+ everywhere.
/// Without it, the backend answers instead (`CareServer`, /v1/care/*).
///
/// Every question is screened first (`CareSafety`), before either model sees it: a
/// message about self-harm gets the same fixed reply and the same help lines whether
/// the iPhone answers, the server answers or neither can. Signs of a medical
/// emergency get "get help now" in front of the answer, and an answer that reads as
/// suggesting a medicine or a dose gets the line about asking a doctor after it.
enum CareAdvisor {
    /// One answer, and what has to stay on screen with it.
    struct Answer: Sendable {
        var text: String
        /// Numbers to call, shown under the answer and tappable.
        var lines: [CareSafety.HelpLine] = []
        /// This is the fixed crisis reply: no model wrote it.
        var isCrisis = false
    }

    /// What the chat is about, so each model is told the right thing.
    enum Subject: Sendable {
        /// A symptom note, and a follow-up question about it.
        case note(String)
        /// The same note, read for the first time: the note is all they've said.
        case firstRead(String)
        /// One insight from the Health Profile (a lab trend, a dose change, a connection).
        case insight(String)

        /// What the chat is about, as the backend's `topic`.
        var topic: JSON {
            switch self {
            case let .note(text), let .firstRead(text):
                ["id": "note", "source": "symptoms", "title": String(text.prefix(300)), "summary": String(text.prefix(4000))]
            case let .insight(text):
                ["id": "insight", "source": "insight", "title": String(text.prefix(300)), "summary": String(text.prefix(4000))]
            }
        }

        /// What the on-device model is asked to do.
        var task: String {
            switch self {
            case .firstRead:
                "Reply in plain text, 3 to 5 short sentences: what in their records could be linked to this, likely common causes, simple self-care, and clear signs that mean they should see a doctor."
            case .note:
                "They wrote a symptom note and ask a follow-up question about it. Answer in plain text, 2 to 4 short sentences."
            case .insight:
                "They are looking at an insight from their health records and ask about it. Answer in plain text, 2 to 4 short sentences."
            }
        }

        /// How the question is put to the on-device model.
        func prompt(_ question: String) -> String {
            switch self {
            case let .firstRead(note): "How I feel: \(note)"
            case let .note(note): "My note: \(note)\nMy question: \(question)"
            case let .insight(insight): "The insight: \(insight)\nMy question: \(question)"
            }
        }
    }

    /// Whether the on-device model can answer right now.
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// Whether Care+ can answer at all: on this iPhone, or through the backend.
    @MainActor static var canAnswer: Bool { isAvailable || CareServer.isReachable }

    /// Care+'s take on one insight for its card, or nil when neither model can write one.
    static func take(on insight: String, profile: String?) async -> String? {
        // An insight carries a symptom note's own words in its summary. If they read as
        // self-harm, no take is written: a card is the wrong place for it, and the chat
        // is where the help lines belong.
        guard !CareSafety.isCrisis(insight) else { return nil }
        if isAvailable, let text = await generate(
            task: "Give your take on one insight from their health records. Plain text, at most 2 short sentences and under 40 words. Do not repeat the numbers back; say what it may mean for them, using their other records where they help, give more than one possible reading when it is uncertain, and end with one gentle next step.",
            prompt: "The insight: \(insight)",
            profile: profile
        ) {
            return CareSafety.withDoctorNote(text)
        }
        return await CareServer.take(on: insight, profile: profile).map(CareSafety.withDoctorNote)
    }

    /// One answer in the Care+ chat. `onProgress` is handed the whole answer so far,
    /// each time more of it arrives, so the words appear as they're written; the
    /// iPhone's own model writes all of it at once, so it's called once.
    @MainActor
    static func answer(
        _ question: String,
        history: [CareSafety.Turn] = [],
        about subject: Subject,
        profile: String?,
        onProgress: (String) -> Void = { _ in }
    ) async -> Answer {
        // Safety first, before either model. The fixed reply needs no network and no
        // Apple Intelligence, so it's there on a phone with neither.
        let verdict = screen(question, history: history, about: subject)
        if verdict.isCrisis {
            onProgress(CareSafety.crisisReply)
            return Answer(text: CareSafety.crisisReply, lines: verdict.lines, isCrisis: true)
        }

        // On this iPhone when Apple Intelligence is there.
        if isAvailable, let text = await generate(
            task: subject.task,
            prompt: subject.prompt(question),
            profile: profile,
            history: history,
            verdict: verdict
        ) {
            let whole = wrapped(text, in: verdict)
            onProgress(whole)
            return Answer(text: whole, lines: verdict.lines)
        }

        // Otherwise the server writes it, a few words at a time. It screens the same way
        // and adds the same notes itself, so nothing is wrapped around it twice here.
        var written = ""
        var lines = verdict.lines
        var trouble: String?
        for await piece in CareServer.stream(question, history: history, profile: profile, topic: subject.topic) {
            switch piece {
            case let .text(text):
                written += text
                onProgress(written)
            case let .done(serverLines, _):
                if !serverLines.isEmpty { lines = serverLines }
            case let .trouble(message):
                trouble = message
            }
        }
        if !written.isEmpty { return Answer(text: written, lines: lines) }
        if let trouble { return Answer(text: trouble, lines: lines) }

        // Nothing streamed: the whole-answer route, and then our own wording.
        switch await CareServer.answer(question, history: history, profile: profile, topic: subject.topic) {
        case let .answer(text, serverLines):
            return Answer(text: text, lines: serverLines.isEmpty ? lines : serverLines)
        case let .said(message):
            return Answer(text: message, lines: lines)
        case .nothing:
            break
        }
        if CareServer.isReachable || isAvailable { return Answer(text: tryAgain, lines: lines) }
        return Answer(text: CareServer.isPaused ? paused : unavailable, lines: lines)
    }

    /// What safety says, reading the question together with the chat and with the note
    /// or insight it hangs off. A note's first read is screened as the note itself,
    /// because the note is the only thing the person has written.
    private static func screen(_ question: String, history: [CareSafety.Turn], about subject: Subject) -> CareSafety.Verdict {
        switch subject {
        case let .firstRead(note):
            return CareSafety.read(note, history: history)
        case let .note(note):
            return CareSafety.read(question, history: history + [CareSafety.Turn(fromCare: false, text: note)])
        case .insight:
            return CareSafety.read(question, history: history)
        }
    }

    /// The on-device model's words with safety's around them: the urgent note in front,
    /// the line about asking a doctor and the reminder about the numbers after. The
    /// server does this itself for the answers it writes.
    private static func wrapped(_ text: String, in verdict: CareSafety.Verdict) -> String {
        var parts: [String] = []
        if verdict.reading == .urgent, let message = verdict.message { parts.append(message) }
        parts.append(CareSafety.withDoctorNote(text))
        if verdict.reading == .earlierCrisis, let message = verdict.message { parts.append(message) }
        return parts.joined(separator: "\n\n")
    }

    /// The model's reply, or nil when it isn't available or fails.
    private static func generate(
        task: String,
        prompt: String,
        profile: String?,
        history: [CareSafety.Turn] = [],
        verdict: CareSafety.Verdict = CareSafety.Verdict()
    ) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            do {
                let session = LanguageModelSession(instructions: """
                    You are Care+, a calm, careful health assistant in the Veya Health app. \
                    \(task) \
                    You may be given the user's health profile: their sleep and heart data, prescriptions with start dates and \
                    dose changes, lab results and how they moved, symptom notes, and links the app found between them. \
                    When it helps, point to the specific records by name and date (for example a prescription that started \
                    a few days before, or nights of short sleep) and say how they could be related. Only use what is in the \
                    profile; never invent results or dates. Do not diagnose. You may mention medicines that appear in their own \
                    prescriptions, including that a new medicine can cause side effects, but never suggest new medicines or doses, \
                    and never tell them to stop or change a medicine; say to ask their doctor or pharmacist instead. \
                    A higher dose can be a planned step-up or a sign the condition needed more control, and a lab value can move \
                    for several reasons: when you can't tell, give the likely readings and say what would tell them apart. \
                    When two records point different ways, such as a lab result that looks fine next to weeks of poor sleep, or a \
                    note that does not fit a medicine's dates, say so plainly, say which records disagree, and say what would tell \
                    them apart. Do not smooth it over. If a number is marked in the profile as a sample number, say it is not \
                    theirs yet rather than reading it back as if it were. \
                    \(CareSafety.profileRule) \
                    \(verdict.reading == .earlierCrisis ? Self.gentleRule : "") \
                    Do not use lists or headings. If anything sounds urgent, such as chest pain, trouble breathing, fainting \
                    or confusion, tell them to get medical help right away.
                    """)
                let quoted = profile.map { CareSafety.quotedProfile($0, limit: 3_400) + "\n\n" } ?? ""
                let full = quoted + transcript(history) + prompt
                let response = try await session.respond(to: full)
                return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    /// The chat so far, so "what about the second one?" has something to mean. The last
    /// ten turns: the on-device model reads only a few thousand words at once.
    private static func transcript(_ history: [CareSafety.Turn]) -> String {
        guard !history.isEmpty else { return "" }
        let turns = history.suffix(10).map { "\($0.fromCare ? "Care+" : "Me"): \($0.text)" }
        return "Our chat so far:\n" + turns.joined(separator: "\n") + "\n\n"
    }

    private static let gentleRule = """
        Earlier in this chat they said something about wanting to harm themselves. Answer the question they asked, and \
        keep it gentle and unhurried. Somewhere in the answer, warmly encourage them to talk to one of the help numbers \
        the app is showing them, or to someone they trust. Never give any method or means, and never treat self-harm as \
        a way through anything.
        """

    private static let tryAgain = "Care+ couldn\u{2019}t answer just now. Please try again in a moment."
    private static let unavailable =
        "Care+ needs Apple Intelligence, which isn\u{2019}t available on this device right now."
    /// Without Apple Intelligence, while Care+ is switched off on the server (`AppConfig.care`).
    private static let paused =
        "Care+ is paused for now. Try again later."
}
