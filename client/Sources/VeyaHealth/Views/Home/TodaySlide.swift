import SwiftUI

/// Today's to-dos as the lines of Home's glass slide (DESIGN.md › Home › Today on the glass slide):
/// one short line and the thing's own symbol each.
extension TodayItem {
    /// More than an hour past its time: it's late, not still to come ("Take … at 9:00 AM" at 11 PM, 18 Dec).
    private static func isLate(_ minute: Int) -> Bool {
        let parts = VeyaHealth.Day.calendar.dateComponents([.hour, .minute], from: .now)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0) > minute + 60
    }

    var slide: GlassSlide.Slide {
        switch kind {
        case let .dose(medication, minute):
            .init(id: id, symbol: medication.form.symbol, line: Self.isLate(minute) ? "\(medication.name) is late · was due \(MedicationText.time(minute))" : "Take \(medication.name) at \(MedicationText.time(minute))")
        case let .workout(_, session):
            .init(id: id, symbol: session.kind.symbol, line: "\(session.title) · \(session.minutes) min")
        case let .challenge(challenge):
            .init(id: id, symbol: "flame.fill", line: "Log \(challenge.title)")
        case let .checkIn(goal, checkIn):
            .init(id: id, symbol: goal.area.symbol, line: checkIn.question)
        case let .alert(insight):
            .init(id: id, symbol: insight.id.hasPrefix("you-allergy-") ? "exclamationmark.triangle.fill" : "testtube.2", line: insight.title)
        case let .checkAlert(_, status):
            .init(id: id, symbol: "bell.badge.fill", line: status.headline)
        case let .bodyLog(title, _):
            .init(id: id, symbol: "drop.fill", line: title)
        case let .pregnancyVisit(visit):
            .init(id: id, symbol: "stethoscope", line: visit.title)
        case let .screening(screening):
            .init(id: id, symbol: "checklist", line: screening.title)
        case let .mensLog(kind, title, _):
            .init(id: id, symbol: kind.symbol, line: title)
        case let .menScreening(screening):
            .init(id: id, symbol: "checklist", line: screening.title)
        case let .mind(title, _, urgent):
            .init(id: id, symbol: urgent ? "phone.fill" : "leaf.fill", line: title)
        case .profile:
            .init(id: id, symbol: "person.crop.circle.badge.plus", line: "Finish your profile")
        case let .allDone(done):
            .init(id: id, symbol: "checkmark.seal.fill", line: done > 0 ? "All done for today" : "Nothing due today")
        }
    }
}
