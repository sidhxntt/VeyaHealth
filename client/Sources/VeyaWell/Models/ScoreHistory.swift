import Foundation
import SwiftData

/// One day's Health Profile score, kept so the trend can be drawn. Saved each
/// day the app is opened, and filled in backwards from the records (each past
/// day scored from only what existed by then).
@Model
final class ScoreSnapshot {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    var day: Date
    var score: Int
    var helping: Int
    var watch: Int
    var connections: Int
    var metrics: Double
    var labs: Double
    var prescriptions: Double
    var symptoms: Double

    /// A blank day for a copy arriving from the server; SyncEngine fills in the rest.
    init(day: Date) {
        self.day = day
        score = 0
        helping = 0
        watch = 0
        connections = 0
        metrics = 0
        labs = 0
        prescriptions = 0
        symptoms = 0
    }

    init(day: Date, profile: CrossProfile) {
        self.day = Calendar.current.startOfDay(for: day)
        score = profile.score
        helping = profile.insights.filter { $0.effect == .helping }.count
        watch = profile.insights.filter { $0.effect == .watch }.count
        connections = profile.insights.count
        metrics = profile.standing[.metrics] ?? 0.72
        labs = profile.standing[.labs] ?? 0.72
        prescriptions = profile.standing[.prescriptions] ?? 0.72
        symptoms = profile.standing[.symptoms] ?? 0.72
    }

    func update(from profile: CrossProfile) {
        score = profile.score
        helping = profile.insights.filter { $0.effect == .helping }.count
        watch = profile.insights.filter { $0.effect == .watch }.count
        connections = profile.insights.count
        metrics = profile.standing[.metrics] ?? 0.72
        labs = profile.standing[.labs] ?? 0.72
        prescriptions = profile.standing[.prescriptions] ?? 0.72
        symptoms = profile.standing[.symptoms] ?? 0.72
    }

    var band: String {
        switch score {
        case 85...: "Excellent"
        case 70..<85: "Good"
        case 50..<70: "Fair"
        default: "Needs attention"
        }
    }
}

/// Keeps the daily scores: today's is refreshed every time, and missing days
/// over the last 90 are filled in from the records as they were on that day.
@MainActor
enum ScoreHistory {
    static let days = 90

    static func update(in context: ModelContext, now: Date = .now) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let first = calendar.date(byAdding: .day, value: -(days - 1), to: today) else { return }
        let notes = (try? context.fetch(FetchDescriptor<SymptomNote>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let documents = (try? context.fetch(FetchDescriptor<MedicalDocument>())) ?? []
        let saved = (try? context.fetch(FetchDescriptor<ScoreSnapshot>(predicate: #Predicate { $0.day >= first }))) ?? []
        var byDay: [Date: ScoreSnapshot] = [:]
        for snapshot in saved { byDay[snapshot.day] = snapshot }

        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: first) else { continue }
            let isToday = day == today
            if byDay[day] != nil, !isToday { continue }
            let end = isToday ? now : (calendar.date(byAdding: DateComponents(day: 1, second: -1), to: day) ?? day)
            let profile = CrossProfile.build(
                notes: notes.filter { $0.createdAt <= end },
                documents: documents.filter { $0.createdAt <= end },
                now: end
            )
            if let existing = byDay[day] {
                existing.update(from: profile)
            } else {
                context.insert(ScoreSnapshot(day: day, profile: profile))
            }
        }
        try? context.save()
    }
}
