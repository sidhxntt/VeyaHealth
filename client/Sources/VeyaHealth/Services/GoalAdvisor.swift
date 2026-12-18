import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Care+ goal and check suggestions from Apple's on-device model, or the backend
/// when it isn't available, shaped by what the user has logged. Returns nil when
/// neither can answer, so callers fall back to the built-in suggestions.
enum GoalAdvisor {
    /// `context` is the Health Profile (`GoalContext.text`); `hints` are the
    /// suggestions already built from it, which Care+ shouldn't repeat. On this
    /// iPhone when Apple Intelligence is there, otherwise from the backend (/v1/care/ideas).
    static func suggestions(for area: TrackArea, kind: GoalKind, context: String, hints: String = "") async -> [String]? {
        if let ideas = await suggestionsOnDevice(for: area, kind: kind, context: context, hints: hints) { return ideas }
        return await CareServer.ideas(kind: kind == .check ? "checks" : "goals", area: area.rawValue, profile: context, count: 6)
    }

    private static func suggestionsOnDevice(for area: TrackArea, kind: GoalKind, context: String, hints: String) async -> [String]? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            do {
                let session = LanguageModelSession(instructions: """
                    You are Care+, a careful health assistant in the Veya Health app. Suggest personal health \
                    goals or checks the user can track. Each one is a single short sentence, at most 14 words, \
                    specific and measurable. Goals are targets ("Sleep at least 7 hours on 5 nights per week."). \
                    Checks are alerts or reminders ("Alert me if I sleep less than 6 hours for 2 nights in a row."). \
                    Keep them general wellness: never suggest changing medicines or doses, never a goal or check to \
                    take or try a medicine, supplement, vitamin or remedy (a reminder only for a medicine already in \
                    their records), and for lab results \
                    focus on tracking and retesting as agreed with their doctor. For workout plans, keep progress \
                    gradual and realistic: no crash diets, extreme calorie targets or rapid weight change, and if \
                    their notes mention pain, heart trouble or other conditions, include checking with a doctor \
                    before training harder. You are given their health profile: daily metrics, current medicines and \
                    dose changes, lab results and how they moved, recent symptom notes, and links found between them. \
                    Make each suggestion fit those records where it helps (their numbers, tests, medicines and times), \
                    and never invent results. Don't repeat the suggestions already made. Don't diagnose. \
                    \(CareSafety.profileRule)
                    """)
                let prompt = """
                    Area: \(area.title) (\(area.program == .workout ? "personal workout plan" : "personal health tracking"))
                    Write: 6 \(kind.title.lowercased())
                    \(context.isEmpty ? "Their health profile:\nNothing yet." : CareSafety.quotedProfile(context, limit: 2_600))
                    Already suggested from their records (write different ones):
                    \(hints.isEmpty ? "None." : hints)
                    """
                let response = try await session.respond(to: prompt, generating: GoalSuggestionsOutput.self)
                let items = response.content.items
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && !CareSafety.suggestsAProduct($0) }
                return items.isEmpty ? nil : Array(items.prefix(6))
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

extension GoalAdvisor {
    /// More "Your Own Challenge" ideas from Care+, with the Health Profile in mind,
    /// different from `hints`. From the backend when the on-device model isn't available; nil when neither can answer.
    static func challengeIdeas(context: String, hints: String) async -> [String]? {
        if let ideas = await challengeIdeasOnDevice(context: context, hints: hints) { return ideas }
        return await CareServer.ideas(kind: "challenges", area: nil, profile: context, count: 4)
    }

    private static func challengeIdeasOnDevice(context: String, hints: String) async -> [String]? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            do {
                let session = LanguageModelSession(instructions: """
                    You are Care+, a careful health assistant in the Veya Health app. Suggest daily habit challenges \
                    the user could keep every day for a few weeks, each a short title of 2 to 5 words in title case \
                    ("No Sugary Drinks", "Walk After Dinner"). Fit them to the user's health profile where it helps. \
                    Keep them general wellness: nothing about changing medicines, never a medicine, supplement, \
                    vitamin or remedy to take or try, no extreme diets or fasting. \
                    Don't repeat the ideas already suggested. \
                    \(CareSafety.profileRule)
                    """)
                let prompt = """
                    \(CareSafety.quotedProfile(context, limit: 2_600))
                    Already suggested:
                    \(hints.isEmpty ? "None." : hints)
                    """
                let response = try await session.respond(to: prompt, generating: ChallengeIdeasOutput.self)
                let items = response.content.items
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) }
                    .filter { !$0.isEmpty && $0.count <= 32 && !CareSafety.suggestsAProduct($0) }
                return items.isEmpty ? nil : Array(items.prefix(4))
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct ChallengeIdeasOutput {
    @Guide(description: "4 short habit challenge titles, 2 to 5 words each, title case, no full stop")
    var items: [String]
}

@available(iOS 26.0, *)
@Generable
struct GoalSuggestionsOutput {
    @Guide(description: "Exactly 6 suggestions, each one short sentence ending with a full stop")
    var items: [String]
}
#endif
