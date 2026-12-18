import Foundation
import SwiftData
import UserNotifications

// MARK: - Kinds

/// The challenges on offer. Each has its own card art, card gradient and the
/// questions its setup and daily log ask.
enum ChallengeKind: String, Codable, CaseIterable, Identifiable {
    case quitSmoking, quitAlcohol, digitalDetox, dailyMove, custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quitSmoking: "Quit Smoking"
        case .quitAlcohol: "Quit Alcohol"
        case .digitalDetox: "Digital Detox"
        case .dailyMove: "Move Every Day"
        case .custom: "Your Own Challenge"
        }
    }

    var tagline: String {
        switch self {
        case .quitSmoking: "Fight the cravings one smoke-free day at a time."
        case .quitAlcohol: "Build a run of alcohol-free days."
        case .digitalDetox: "Unplug and keep screen time under your cap."
        case .dailyMove: "Hit your step goal every single day."
        case .custom: "Pick a habit and make it stick."
        }
    }

    /// Lottie file in Resources/Lottie.
    var art: String {
        switch self {
        // Made for these challenges: client/scripts/fitness-art (see DESIGN.md › Illustrations).
        case .quitSmoking: "QuitSmoking"
        case .quitAlcohol: "QuitAlcohol"
        case .digitalDetox: "DigitalDetox"
        case .dailyMove: "MoveEveryDay"
        case .custom: "YourOwnChallenge"
        }
    }

    /// Index into `Theme.Profile.insightGradients`.
    var gradientIndex: Int {
        switch self {
        case .quitSmoking: 0
        case .quitAlcohol: 1
        case .dailyMove: 2
        case .digitalDetox: 3
        case .custom: 4
        }
    }

    /// The daily question on Log Today.
    var logQuestion: String {
        switch self {
        case .quitSmoking: "Did you stay smoke-free today?"
        case .quitAlcohol: "Did you stay alcohol-free today?"
        case .digitalDetox: "Did you stay under your screen-time cap?"
        case .dailyMove: "Did you hit your step goal today?"
        case .custom: "Did you keep it up today?"
        }
    }

    var winLabel: String {
        switch self {
        case .quitSmoking: "Smoke-free"
        case .quitAlcohol: "Alcohol-free"
        case .digitalDetox: "Stayed under"
        case .dailyMove: "Goal hit"
        case .custom: "Done"
        }
    }

    var slipLabel: String {
        switch self {
        case .quitSmoking: "I smoked"
        case .quitAlcohol: "I had a drink"
        case .digitalDetox: "I went over"
        case .dailyMove: "I fell short"
        case .custom: "I missed it"
        }
    }

    /// The setup question about where the user is starting from. Nil for custom.
    var baseline: GoalMetric? {
        switch self {
        case .quitSmoking:
            GoalMetric(id: "cigarettes", name: "Cigarettes a day", phrase: "cigarettes", unit: "a day", input: .number(1...60, step: 1, start: 10))
        case .quitAlcohol:
            GoalMetric(id: "drinks", name: "Drinks a week", phrase: "drinks", unit: "a week", input: .number(1...70, step: 1, start: 8))
        case .digitalDetox:
            GoalMetric(id: "screen", name: "Screen time a day", phrase: "screen time", unit: "hours", input: .number(1...16, step: 0.5, start: 5))
        case .dailyMove:
            GoalMetric(id: "steps", name: "Steps a day", phrase: "steps", unit: "steps", input: .number(1000...30000, step: 500, start: 4000))
        case .custom:
            nil
        }
    }

    var baselineQuestion: String {
        switch self {
        case .quitSmoking: "How many cigarettes a day right now?"
        case .quitAlcohol: "How many drinks in a typical week?"
        case .digitalDetox: "How much screen time on a normal day?"
        case .dailyMove: "How many steps on a normal day?"
        case .custom: ""
        }
    }

    /// The daily limit or target the user commits to. Nil when the target is zero.
    var target: GoalMetric? {
        switch self {
        case .digitalDetox:
            GoalMetric(id: "cap", name: "Daily cap", phrase: "screen time", unit: "hours", input: .number(0.5...12, step: 0.5, start: 2))
        case .dailyMove:
            GoalMetric(id: "stepGoal", name: "Daily goal", phrase: "steps", unit: "steps", input: .number(2000...30000, step: 500, start: 8000))
        default:
            nil
        }
    }

    var targetQuestion: String {
        switch self {
        case .digitalDetox: "What's your daily cap?"
        case .dailyMove: "What's your daily step goal?"
        default: ""
        }
    }

    /// Motivations offered at setup.
    static let reasons = ["My health", "My family", "Save money", "More energy", "Better sleep", "Prove I can"]
}

/// Stopping alcohol suddenly after drinking heavily can be dangerous (withdrawal can bring
/// shaking, hallucinations and seizures), so the quit challenge says so at setup and while
/// it runs.
enum AlcoholSafety {
    /// About two drinks a day.
    static let heavyPerWeek: Double = 15

    static func isHeavy(kind: ChallengeKind, drinksAWeek: Double) -> Bool { kind == .quitAlcohol && drinksAWeek >= heavyPerWeek }

    static let advice = "Stopping suddenly after drinking this much can bring on withdrawal: shaking, sweats, feeling sick or anxious, seeing things and, at worst, seizures. Talk to a doctor before you stop; they can help you cut down safely, sometimes with medicine."

    /// While the challenge runs.
    static let warningSigns = "Shaking, sweats, a racing heart or seeing things after stopping? Get medical help straight away."
}

/// How the user wants to stop, asked only for heavy smokers.
enum QuitApproach: String, Codable, CaseIterable, Identifiable {
    case coldTurkey, easeOff
    var id: String { rawValue }
    var title: String {
        switch self {
        case .coldTurkey: "Stop completely from day one"
        case .easeOff: "Halve it in week one, then stop"
        }
    }
}

// MARK: - Rewards

/// Badges and power-ups, unlocked by a challenge's best streak.
struct ChallengeReward: Identifiable, Hashable {
    enum Effect: Hashable {
        /// Just a badge.
        case badge
        /// Adds days to the streak and to days completed.
        case tonic(days: Int)
        /// Takes days off the goal.
        case bomb(days: Int)
        /// Turns up to `days` recently missed days back into kept days.
        case protect(days: Int)
        /// A Thrivewell+ discount, live once subscriptions exist.
        case deal(percent: Int)
    }

    let id: String
    let name: String
    /// Lottie file in Resources/Lottie.
    let art: String
    let unlockDays: Int
    let effect: Effect

    var detail: String {
        switch effect {
        case .badge: "Unlock at \(unlockDays) day streak"
        case let .tonic(days): "\(days) day\(days == 1 ? "" : "s") extra streak"
        case let .bomb(days): "Reduce goal by \(days) day\(days == 1 ? "" : "s")"
        case let .protect(days): "Restore streak up to \(days) day\(days == 1 ? "" : "s")"
        case let .deal(percent): "\(percent)% discount for Thrivewell+"
        }
    }

    var isPowerUp: Bool { effect != .badge }

    /// Two pages, as in the design.
    static let pages: [[ChallengeReward]] = [
        [
            ChallengeReward(id: "star", name: "Star Streaker", art: "RewardMedal", unlockDays: 3, effect: .badge),
            ChallengeReward(id: "king", name: "King Streaker", art: "RewardCrown", unlockDays: 30, effect: .badge),
            ChallengeReward(id: "champion", name: "Champion Streaker", art: "RewardTrophy", unlockDays: 90, effect: .badge),
            ChallengeReward(id: "diamond", name: "Diamond Streaker", art: "RewardDiamond", unlockDays: 300, effect: .badge),
            ChallengeReward(id: "deal1", name: "Streaker Deal 1", art: "RewardMoney", unlockDays: 60, effect: .deal(percent: 20)),
            ChallengeReward(id: "protect1", name: "Streaker Protect 1", art: "RewardShield", unlockDays: 7, effect: .protect(days: 1)),
        ],
        [
            ChallengeReward(id: "tonic1", name: "Streaker Tonic 1", art: "RewardPotion", unlockDays: 70, effect: .tonic(days: 1)),
            ChallengeReward(id: "kingBomb", name: "King Streaker Bomb", art: "RewardBombDouble", unlockDays: 30, effect: .bomb(days: 2)),
            ChallengeReward(id: "bomb1", name: "Streaker Bomb 1", art: "RewardBomb", unlockDays: 30, effect: .bomb(days: 1)),
            ChallengeReward(id: "tonic2", name: "Streaker Tonic 2", art: "RewardPotion", unlockDays: 150, effect: .tonic(days: 2)),
            ChallengeReward(id: "deal2", name: "Streaker Deal 2", art: "RewardMoney", unlockDays: 120, effect: .deal(percent: 30)),
            ChallengeReward(id: "protect2", name: "Streaker Protect 2", art: "RewardShield", unlockDays: 14, effect: .protect(days: 2)),
        ],
    ]

    static var all: [ChallengeReward] { pages.flatMap { $0 } }
}

// MARK: - Model

/// A personal challenge: keep a habit for `goalDays` days in a row.
/// Every day in the window has to be kept to pass; power-ups can add days,
/// shorten the goal or restore missed days.
@Model
final class PersonalChallenge {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var reminderID: UUID
    var kindID: String
    var customTitle: String
    var goalDays: Int
    var startDate: Date
    var createdAt: Date
    var baseline: Double
    var target: Double
    var approachID: String
    var reasons: [String]
    /// Minutes after midnight for the daily check-in, or -1 for none.
    var reminderMinute: Int
    /// Days off the goal from bombs.
    var goalReduction: Int
    /// Extra days from tonics, counted towards days completed.
    var bonusDays: Int
    /// Tonic days added to the streak, while the run that started on `bonusRunStart` lasts.
    var streakBonus: Int
    var bonusRunStart: Date?
    var usedRewardIDs: [String]
    /// Set once the pass or fail screen has been shown.
    var resultSeen: Bool
    /// Set when the user ends the challenge early.
    var abandoned: Bool
    @Relationship(deleteRule: .cascade, inverse: \ChallengeLog.challenge) var logs: [ChallengeLog] = []

    /// Starts on the day `startDate` (a key), today by default.
    init(draft: ChallengeDraft, startDate: Date = Day.today) {
        self.reminderID = UUID()
        self.kindID = draft.kind.rawValue
        self.customTitle = draft.customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        self.goalDays = draft.goalDays ?? 31
        self.startDate = Day.key(fromKey: startDate)
        self.createdAt = .now
        self.baseline = draft.baseline
        self.target = draft.target
        self.approachID = (draft.approach ?? .coldTurkey).rawValue
        self.reasons = draft.reasons.sorted()
        self.reminderMinute = draft.wantsReminder == true ? draft.reminderMinute : -1
        self.goalReduction = 0
        self.bonusDays = 0
        self.streakBonus = 0
        self.bonusRunStart = nil
        self.usedRewardIDs = []
        self.resultSeen = false
        self.abandoned = false
    }

    var kind: ChallengeKind { ChallengeKind(rawValue: kindID) ?? .custom }
    var approach: QuitApproach { QuitApproach(rawValue: approachID) ?? .coldTurkey }
    var title: String { kind == .custom && !customTitle.isEmpty ? customTitle : kind.title }
    var gradientIndex: Int { kind.gradientIndex }

    /// The goal after bombs.
    var effectiveGoal: Int { max(1, goalDays - goalReduction) }

    // Days here are day keys (see `Day`): the start, every log, today and the end. Stepping a day is
    // `Day.adding`, so a flight or a clock change never breaks a streak or counts a day twice.
    private var today: Date { Day.today }

    /// Last day of the challenge window, as a key. Show it with `Day.local(_:)`.
    var endDate: Date { Day.adding(goalDays - 1, to: startDate) }

    /// The log of the day `date` (a key: `Day.today`, or `Day.key(of:)` for an instant).
    func log(on date: Date) -> ChallengeLog? {
        let day = Day.key(fromKey: date)
        return logs.first { $0.date == day }
    }

    /// Logs that count: not dated past tomorrow (made while the phone's date was moved forward).
    private var countedLogs: [ChallengeLog] { logs.filter { Day.counts($0.date) } }

    func kept(on date: Date) -> Bool { log(on: date)?.kept ?? false }

    /// Days from the start up to today (or the end), inclusive.
    var elapsedDays: Int {
        let last = min(today, endDate)
        let days = Day.distance(from: startDate, to: last) + 1
        return max(0, min(days, goalDays))
    }

    /// Kept days in the window, each date once (two phones can log the same day).
    var keptDays: Int { Set(countedLogs.filter { $0.kept && $0.date >= startDate && $0.date <= endDate }.map(\.date)).count }

    /// Kept days plus tonic days, capped at the goal.
    var daysCompleted: Int { min(effectiveGoal, keptDays + bonusDays) }

    /// Kept days out of the days so far.
    var achieved: Double {
        let elapsed = elapsedDays
        guard elapsed > 0 else { return 0 }
        return min(1, Double(keptDays + bonusDays) / Double(elapsed))
    }

    /// Kept days in a row, ending today (or yesterday while today is unlogged).
    var currentRun: (days: Int, start: Date?) {
        var day = today
        if log(on: day) == nil { day = Day.adding(-1, to: day) }
        var count = 0
        var start: Date?
        while day >= startDate, kept(on: day) {
            count += 1
            start = day
            day = Day.adding(-1, to: day)
        }
        return (count, start)
    }

    var streak: Int {
        let run = currentRun
        guard run.days > 0 else { return 0 }
        if let bonusRunStart, let start = run.start, Day.key(fromKey: bonusRunStart) == start {
            return run.days + streakBonus
        }
        return run.days
    }

    /// The longest run so far, which is what unlocks rewards.
    var bestStreak: Int {
        var best = 0, count = 0
        var day = startDate
        while day <= today {
            count = kept(on: day) ? count + 1 : 0
            best = max(best, count)
            day = Day.adding(1, to: day)
        }
        return max(best, streak)
    }

    /// Past days with no kept log, oldest first. Today doesn't count until it ends.
    var missedDays: [Date] {
        var days: [Date] = []
        var day = startDate
        while day < today, day <= endDate {
            if !kept(on: day) { days.append(day) }
            day = Day.adding(1, to: day)
        }
        return days
    }

    enum Outcome { case active, passed, failed }

    var outcome: Outcome {
        if daysCompleted >= effectiveGoal { return .passed }
        if abandoned { return .failed }
        // Every day in the window has to be kept, less any bomb and tonic days.
        let slack = (goalDays - effectiveGoal) + bonusDays
        let slippedToday = log(on: today).map { !$0.kept } ?? false
        if missedDays.count + (slippedToday ? 1 : 0) > slack { return .failed }
        if today > endDate { return .failed }
        return .active
    }

    /// Whether logging a slip today would end the challenge: no day to spare and no power-up to restore it.
    /// The log sheet asks twice before it does (18 Dec).
    var slipEndsIt: Bool {
        let slack = (goalDays - effectiveGoal) + bonusDays
        return rescue == nil && missedDays.count + 1 > slack
    }

    var finishedDate: Date {
        if let last = countedLogs.map(\.date).max(), outcome == .passed { return last }
        return min(today, endDate)
    }

    // MARK: Rewards

    func isUnlocked(_ reward: ChallengeReward) -> Bool { bestStreak >= reward.unlockDays }
    func isUsed(_ reward: ChallengeReward) -> Bool { usedRewardIDs.contains(reward.id) }

    /// Why a power-up can't be used right now, or nil if it can.
    func blocker(for reward: ChallengeReward) -> String? {
        guard reward.isPowerUp else { return nil }
        if !isUnlocked(reward) { return "Unlock at \(reward.unlockDays) day streak" }
        if isUsed(reward) { return "Used" }
        switch reward.effect {
        case .deal:
            return "Comes with Thrivewell+"
        case let .protect(days):
            // Protect can still rescue a challenge that a slip has just ended.
            if abandoned || outcome == .passed || today > endDate { return "Challenge has ended" }
            return restorableDays(limit: days).isEmpty ? "No missed days to restore" : nil
        default:
            return outcome == .active ? nil : "Challenge has ended"
        }
    }

    /// A Protect power-up that could restore the latest missed days right now.
    var rescue: ChallengeReward? {
        ChallengeReward.all.first { reward in
            if case .protect = reward.effect { return blocker(for: reward) == nil }
            return false
        }
    }

    /// The most recent missed days (up to `limit`) since the last kept day.
    func restorableDays(limit: Int) -> [Date] {
        var days: [Date] = []
        var day = Day.adding(-1, to: today)
        // Today's slip can be restored too.
        if let todayLog = log(on: today), !todayLog.kept { days.append(today) }
        while day >= startDate, !kept(on: day), days.count < limit {
            days.append(day)
            day = Day.adding(-1, to: day)
        }
        return Array(days.prefix(limit))
    }

    // MARK: Changes

    /// Logs the day `date` (a key, today by default). Never later than tomorrow by the real clock (`Day.clamped`).
    func record(kept: Bool, on date: Date = Day.today, in context: ModelContext) {
        let day = Day.clamped(date)
        if let existing = log(on: day) {
            existing.kept = kept
            existing.restored = false
        } else {
            let entry = ChallengeLog(date: day, kept: kept)
            context.insert(entry)
            entry.challenge = self
        }
    }

    func use(_ reward: ChallengeReward, in context: ModelContext) {
        guard blocker(for: reward) == nil else { return }
        switch reward.effect {
        case let .tonic(days):
            let run = currentRun
            // Tonic days ride on the current run; a new run starts the bonus over.
            bonusDays += days
            if let start = run.start, let bonusRunStart, Day.key(fromKey: bonusRunStart) == start {
                streakBonus += days
            } else {
                streakBonus = days
                bonusRunStart = run.start ?? today
            }
        case let .bomb(days):
            goalReduction = min(goalDays - 1, goalReduction + days)
        case let .protect(days):
            for day in restorableDays(limit: days) {
                if let existing = log(on: day) {
                    existing.kept = true
                    existing.restored = true
                } else {
                    let entry = ChallengeLog(date: day, kept: true, restored: true)
                    context.insert(entry)
                    entry.challenge = self
                }
            }
        case .badge, .deal:
            return
        }
        usedRewardIDs.append(reward.id)
    }
}

/// One day's answer to Log Today.
@Model
final class ChallengeLog {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var date: Date
    var kept: Bool
    /// Kept thanks to a Protect power-up.
    var restored: Bool
    var challenge: PersonalChallenge?

    /// `date` is a day key.
    init(date: Date, kept: Bool, restored: Bool = false) {
        self.date = Day.key(fromKey: date)
        self.kept = kept
        self.restored = restored
    }
}

// MARK: - Draft

/// Answers collected by the setup form.
struct ChallengeDraft {
    var kind: ChallengeKind
    var customTitle = ""
    var goalDays: Int?
    var baseline: Double
    var target: Double
    var approach: QuitApproach?
    /// Heavy drinkers confirm they've read the advice to talk to a doctor.
    var acknowledgedAdvice = false
    var reasons: Set<String> = []
    var wantsReminder: Bool?
    var reminderMinute = 20 * 60

    init(kind: ChallengeKind) {
        self.kind = kind
        self.baseline = kind.baseline?.start ?? 0
        self.target = kind.target?.start ?? 0
    }

    /// Smokers on 15 or more a day are offered a gentler start.
    var asksApproach: Bool { kind == .quitSmoking && baseline >= 15 }
    /// 15 or more drinks a week (about two a day) is heavy drinking: stopping suddenly can
    /// bring on withdrawal, so they read the advice and say they've understood it.
    var needsDoctorAdvice: Bool { AlcoholSafety.isHeavy(kind: kind, drinksAWeek: baseline) }

    var title: String {
        kind == .custom ? (customTitle.trimmingCharacters(in: .whitespaces).isEmpty ? kind.title : customTitle) : kind.title
    }

    /// One line describing the plan, shown under each step.
    var summary: String {
        var parts = [title]
        if let goalDays { parts.append("\(goalDays) days") }
        if let target = kind.target { parts.append("\(target.format(self.target)) a day") }
        if approach == .easeOff { parts.append("easing off in week one") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Reminders

/// One repeating local notification per challenge for its daily check-in.
@MainActor
enum ChallengeReminders {
    static func identifier(for challenge: PersonalChallenge) -> String { "challenge.\(challenge.reminderID)" }

    /// Reminders are one per day, for the next `datedDays` days or up to the last day when that's sooner, and
    /// topped up whenever the app opens (`refreshAll`). Never a repeating one: it would keep coming after the
    /// challenge ended, for as long as the app wasn't opened again.
    static let datedDays = 7
    /// All challenges together take at most this many of iOS's 64 pending notifications, so medicine reminders
    /// (`MedicationReminders.budget`) keep most of them: with many running, each is reminded fewer days ahead.
    static let sharedPlaces = 14

    /// How many days ahead each challenge is reminded with `active` challenges reminding: at least tomorrow's.
    static func days(active: Int) -> Int { max(1, min(datedDays, sharedPlaces / max(active, 1))) }
    /// Every identifier a challenge's reminders have had: its dated ones (up to 14 in earlier versions) and the
    /// repeating one earlier versions used.
    private static let clearedDays = 14

    private static func identifiers(for challenge: PersonalChallenge) -> [String] {
        let base = identifier(for: challenge)
        return [base] + (0..<clearedDays).map { "\(base).\($0)" }
    }

    static func schedule(_ challenge: PersonalChallenge) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers(for: challenge))
        guard challenge.reminderMinute >= 0, challenge.outcome == .active, NotificationPrefs.isOn(.challenges) else { return }
        let content = UNMutableNotificationContent()
        content.title = challenge.title
        content.body = "\(challenge.kind.logQuestion) Log today to keep your streak."
        content.sound = NotificationPrefs.sound
        let hour = challenge.reminderMinute / 60
        let minute = challenge.reminderMinute % 60
        let left = Day.distance(from: Day.today, to: challenge.endDate)
        let all = (try? challenge.modelContext?.fetch(FetchDescriptor<PersonalChallenge>())) ?? []
        let active = all.filter { $0.reminderMinute >= 0 && $0.outcome == .active }.count
        for offset in 0...min(max(left, 0), days(active: active) - 1) {
            let parts = Day.trigger(Day.time(hour * 60 + minute, on: Day.adding(offset, to: Day.today)))
            let request = UNNotificationRequest(identifier: "\(identifier(for: challenge)).\(offset)", content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
            center.add(request, withCompletionHandler: nil)
        }
    }

    static func cancel(_ challenge: PersonalChallenge) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers(for: challenge))
    }

    /// Every challenge's reminder again: ended or failed ones are cleared (a challenge can end by
    /// the calendar or by missed days while the app is closed), running ones rescheduled. Safe to
    /// call on every launch and foreground.
    static func refreshAll(in context: ModelContext) {
        for challenge in (try? context.fetch(FetchDescriptor<PersonalChallenge>())) ?? [] { schedule(challenge) }
    }
}

// MARK: - Women-friendly and Men-friendly

/// Ready-made "Your Own Challenge"s shown under "For women" and "For men" in
/// the chooser while those switches are on. See DESIGN.md › Women-friendly and
/// › Men-friendly.
struct PresetChallenge: Identifiable, Hashable {
    let title: String
    let reason: String
    let symbol: String
    let days: Int
    /// Ticked by Veya Health from the food log (`FitnessChallenges`), not by you.
    var checksItself = false
    var id: String { title }

    @MainActor
    static var women: [PresetChallenge] {
        let person = UserProfile.current
        guard person.womensHealthEnabled else { return [] }
        // No challenge to take a vitamin or supplement (7 Dec): Veya never suggests starting one. A medicine
        // someone already takes gets its reminders in Medicines.
        var out: [PresetChallenge] = []
        out += [
            PresetChallenge(title: "Iron-Rich Week", reason: "An iron-rich food every day, with vitamin C to help it absorb", symbol: "leaf.fill", days: 7),
            PresetChallenge(title: "Pelvic Floor 30", reason: "Three short sets a day for 30 days", symbol: "figure.core.training", days: 30),
            PresetChallenge(title: "Calcium Every Day", reason: "Milk, curd, ragi, tofu or greens, for strong bones", symbol: "takeoutbag.and.cup.and.straw.fill", days: 30),
        ]
        if person.stage?.tracksCycle ?? true {
            out.append(PresetChallenge(title: "Cycle Logging Streak", reason: "Log your period and body every day: better predictions", symbol: "circle.dashed", days: 30))
        }
        return out
    }

    @MainActor
    static var men: [PresetChallenge] {
        let person = UserProfile.current
        guard person.mensHealthEnabled else { return [] }
        return [
            PresetChallenge(title: "Alcohol-Free Weekdays", reason: "Monday to Friday without a drink: better sleep, blood pressure and waist", symbol: "wineglass", days: 21),
            PresetChallenge(title: "Strength Twice a Week", reason: "Two strength sessions a week hold on to muscle as you age", symbol: "dumbbell.fill", days: 31),
            PresetChallenge(title: "Monthly Self-Check", reason: "A two-minute testicular check, done and logged", symbol: "hand.raised.fill", days: 90),
            PresetChallenge(title: "Call a Mate Every Week", reason: "A real conversation with a friend: one of the best things for mood", symbol: "phone.fill", days: 31),
            PresetChallenge(title: "10,000 Steps a Day", reason: "A simple daily target for heart, waist and blood sugar", symbol: "figure.walk", days: 21),
            PresetChallenge(title: "Salt Down Week", reason: "No added salt and fewer salty snacks: lowers blood pressure", symbol: "takeoutbag.and.cup.and.straw.fill", days: 7),
        ]
    }

    // MARK: My Fitness

    static let logEveryMeal = "Log Every Meal"
    static let noAddedSugar = "No Added Sugar"
    static let noFriedFood = "No Fried Food"
    static let kitchenClosed = "Kitchen Closed After 9"

    /// Fitness challenges for everyone: the chooser's "Fitness" row when it's opened from My Fitness.
    /// None repeats a Fitness Goal or Check, or the presets above. See DESIGN.md › My Fitness › Challenges.
    static let fitness: [PresetChallenge] = [
        PresetChallenge(title: logEveryMeal, reason: "Breakfast, lunch and dinner logged: ticks itself from your food log", symbol: "fork.knife", days: 14, checksItself: true),
        PresetChallenge(title: noAddedSugar, reason: "No sweets, mithai, sugary drinks or sugar in chai: ticks itself from your food log", symbol: "cube.fill", days: 21, checksItself: true),
        PresetChallenge(title: noFriedFood, reason: "No samosa, pakora, puri or other fried food: ticks itself from your food log", symbol: "flame", days: 14, checksItself: true),
        PresetChallenge(title: kitchenClosed, reason: "Nothing eaten from 9 PM: ticks itself from your food log", symbol: "moon.zzz.fill", days: 14, checksItself: true),
        PresetChallenge(title: "Push-Up Ladder", reason: "One more push-up than yesterday, at home, no equipment", symbol: "figure.strengthtraining.functional", days: 30),
    ]

    /// Fitness challenges for women: "For women" when the chooser is opened from My Fitness.
    @MainActor
    static var fitnessWomen: [PresetChallenge] {
        let person = UserProfile.current
        guard person.womensHealthEnabled else { return [] }
        var out = [PresetChallenge(title: "Bone Builder", reason: "10 minutes of skipping, jumping or stairs: impact keeps bones strong, more so from your 30s and around menopause", symbol: "figure.jumprope", days: 30)]
        if person.stage?.tracksCycle ?? true {
            out.append(PresetChallenge(title: "Cycle-Smart Training", reason: "The session that suits your phase: harder mid-cycle, gentler on period days", symbol: "circle.dashed", days: 28))
        }
        out.append(PresetChallenge(title: "Squat Ladder", reason: "One more squat than yesterday, for hips, knees and pelvic stability", symbol: "figure.cross.training", days: 30))
        if person.isPostpartum {
            out.append(PresetChallenge(title: "Postpartum Walk Back", reason: "A gentle walk, building from 10 to 30 minutes over 4 weeks, once your doctor says it's fine", symbol: "figure.walk", days: 28))
        }
        return out
    }

    /// Fitness challenges for men: "For men" when the chooser is opened from My Fitness.
    @MainActor
    static var fitnessMen: [PresetChallenge] {
        guard UserProfile.current.mensHealthEnabled else { return [] }
        return [
            PresetChallenge(title: "Pull-Up Progress", reason: "A dead hang or slow negatives each day, building to your first full pull-up", symbol: "figure.climbing", days: 30),
            PresetChallenge(title: "Back Saver", reason: "10 minutes of hip and lower-back mobility, for desk-job backs", symbol: "figure.flexibility", days: 21),
            PresetChallenge(title: "Grip and Carry", reason: "2 minutes carrying heavy bags or weights: grip, core and posture", symbol: "figure.strengthtraining.traditional", days: 21),
        ]
    }

    /// Every fitness challenge's title, whatever the switches, so running ones are found.
    static let fitnessTitles: Set<String> = [logEveryMeal, noAddedSugar, noFriedFood, kitchenClosed, "Push-Up Ladder", "Bone Builder",
                                             "Cycle-Smart Training", "Squat Ladder", "Postpartum Walk Back", "Pull-Up Progress", "Back Saver", "Grip and Carry"]

    @MainActor
    static func named(_ title: String) -> PresetChallenge? { (women + men + fitness + fitnessWomen + fitnessMen).first { $0.title == title } }
}
