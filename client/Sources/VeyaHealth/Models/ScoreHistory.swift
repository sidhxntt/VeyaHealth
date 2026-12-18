import Foundation
import SwiftData

/// One day's Health Profile score, kept so the trend can be drawn. Saved each
/// day the app is opened, and filled in backwards from the records (each past
/// day scored from only what existed by then).
@Model
final class ScoreSnapshot {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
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

    /// `day` is a day key.
    init(day: Date, profile: CrossProfile) {
        let key = Day.key(fromKey: day)
        self.day = key
        // One id per day, the same on every phone: two phones scoring the same day write one record.
        syncID = Self.id(for: key)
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

    /// "score-2026-12-05": the day's record id, so each day has one snapshot across devices.
    static func id(for key: Date) -> String {
        let parts = Day.components(Day.key(fromKey: key))
        return String(format: "score-%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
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

    static func update(in context: ModelContext, now: Date = Day.now) {
        let calendar = Day.calendar
        let today = Day.key(of: now, calendar: calendar)
        let first = Day.adding(-(days - 1), to: today)
        let notes = (try? context.fetch(FetchDescriptor<SymptomNote>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let documents = (try? context.fetch(FetchDescriptor<MedicalDocument>())) ?? []
        let saved = (try? context.fetch(FetchDescriptor<ScoreSnapshot>(predicate: #Predicate { $0.day >= first }))) ?? []
        var byDay: [Date: ScoreSnapshot] = [:]
        // Older builds gave each phone's snapshot its own id, so a day scored on two phones has two: keep one
        // (the day's steady id if there is one) and delete the rest, which sync removes everywhere.
        for snapshot in saved {
            if let kept = byDay[snapshot.day] {
                let keepNew = snapshot.syncID == ScoreSnapshot.id(for: snapshot.day)
                context.delete(keepNew ? kept : snapshot)
                if keepNew { byDay[snapshot.day] = snapshot }
            } else {
                byDay[snapshot.day] = snapshot
            }
        }

        for offset in 0..<days {
            let day = Day.adding(offset, to: first)
            let isToday = day == today
            if byDay[day] != nil, !isToday { continue }
            let midnight = Day.local(day, calendar: calendar)
            let end = isToday ? now : (calendar.date(byAdding: DateComponents(day: 1, second: -1), to: midnight) ?? midnight)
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
