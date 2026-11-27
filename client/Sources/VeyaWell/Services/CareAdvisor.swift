import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Care+: short, cautious reads from Apple's on-device model on a symptom note or
/// an insight (a lab trend, a dose change, a connection), grounded in the user's
/// Health Profile when it's given (see `HealthContext`). Needs iOS 26 with Apple
/// Intelligence; otherwise it says so. See DESIGN.md › Care+ everywhere.
/// Without it, the backend answers instead (`CareServer`, /v1/care/*).
enum CareAdvisor {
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
        if isAvailable, let text = await generate(
            task: "Give your take on one insight from their health records. Plain text, at most 2 short sentences and under 40 words. Do not repeat the numbers back; say what it may mean for them, using their other records where they help, give more than one possible reading when it is uncertain, and end with one gentle next step.",
            prompt: "The insight: \(insight)",
            profile: profile
        ) {
            return text
        }
        return await CareServer.take(on: insight, profile: profile)
    }

    /// A question about an insight, in the Care+ chat.
    static func answer(_ question: String, aboutInsight insight: String, profile: String?) async -> String {
        await respond(
            task: "They are looking at an insight from their health records and ask about it. Answer in plain text, 2 to 4 short sentences.",
            prompt: "The insight: \(insight)\nMy question: \(question)",
            profile: profile
        )
    }

    /// Care+'s first read on a note: what it could be, what helps, when to see a doctor.
    static func advice(for symptoms: String, profile: String? = nil) async -> String {
        await respond(
            task: "Reply in plain text, 3 to 5 short sentences: what in their records could be linked to this, likely common causes, simple self-care, and clear signs that mean they should see a doctor.",
            prompt: "How I feel: \(symptoms)",
            profile: profile
        )
    }

    /// A follow-up question about a note.
    static func answer(_ question: String, about symptoms: String, profile: String? = nil) async -> String {
        await respond(
            task: "They wrote a symptom note and ask a follow-up question about it. Answer in plain text, 2 to 4 short sentences.",
            prompt: "My note: \(symptoms)\nMy question: \(question)",
            profile: profile
        )
    }

    /// On this iPhone when Apple Intelligence is there, otherwise from the backend.
    private static func respond(task: String, prompt: String, profile: String?) async -> String {
        if isAvailable, let text = await generate(task: task, prompt: prompt, profile: profile) { return text }
        if let text = await CareServer.answer(prompt, profile: profile) { return text }
        return await CareServer.isReachable || isAvailable ? "Care+ couldn't answer just now. Please try again in a moment." : unavailable
    }

    /// The model's reply, or nil when it isn't available or fails.
    private static func generate(task: String, prompt: String, profile: String?) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            do {
                let session = LanguageModelSession(instructions: """
                    You are Care+, a calm, careful health assistant in the VeyaWell app. \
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
                    Do not use lists or headings. If anything sounds urgent, such as chest pain, trouble breathing, fainting \
                    or confusion, tell them to get medical help right away.
                    """)
                let full = (profile.map { "My health profile:\n\($0)\n\n" } ?? "") + prompt
                let response = try await session.respond(to: full)
                return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }

    private static let unavailable =
        "Care+ needs Apple Intelligence, which isn't available on this device right now."
}
