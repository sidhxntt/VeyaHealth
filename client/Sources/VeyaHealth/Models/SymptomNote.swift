import SwiftData
import SwiftUI

/// A symptom written on a sticky note.
@Model
final class SymptomNote {
    /// Its id on the server and on every other device (see SyncEngine).
    var syncID: String = UUID().uuidString
    /// A newer app's fields from the last pull, kept to send back (SyncRecords › SyncUnknown).
    var syncUnknown: String = ""
    var text: String
    var styleID: Int
    var fontID: String
    var categoryID: String
    var createdAt: Date
    /// Care+'s last answer, kept so it isn't asked again on every visit.
    var careResponse: String? = nil
    /// Body temperature logged with the note, in °C. Added in 2.0; optional, so
    /// existing stores migrate without a schema version.
    var temperature: Double? = nil

    init(text: String, styleID: Int, font: NoteFont, category: SymptomCategory, createdAt: Date = .now) {
        self.text = text
        self.styleID = styleID
        self.fontID = font.rawValue
        self.categoryID = category.rawValue
        self.createdAt = createdAt
    }

    var style: NoteStyle { NoteStyle.style(id: styleID) }
    var font: NoteFont { NoteFont(rawValue: fontID) ?? .handwritten }
    var category: SymptomCategory { SymptomCategory(rawValue: categoryID) ?? .general }
}

/// What a symptom note is about. Covers the common complaints, with General for
/// the rest. `ent`, `ortho`, `eyes` and `general` keep their original raw values,
/// so older notes keep their category.
enum SymptomCategory: String, CaseIterable, Identifiable {
    case cold, head, ent, eyes, chest, stomach, ortho, skin, fatigue, sleep, mood, allergy, period, urinary, general

    var id: Self { self }

    /// What Add symptom offers: Period & pelvic only while Women-friendly is on,
    /// Urinary & prostate only while Men-friendly is on.
    @MainActor static var choices: [SymptomCategory] {
        let person = UserProfile.current
        return allCases.filter { category in
            switch category {
            case .period: person.womensHealthEnabled
            case .urinary: person.mensHealthEnabled
            default: true
            }
        }
    }

    var title: String {
        switch self {
        case .cold: "Cold & flu"
        case .head: "Headache"
        case .ent: "Ear, nose & throat"
        case .eyes: "Eyes"
        case .chest: "Heart & chest"
        case .stomach: "Stomach"
        case .ortho: "Muscles & joints"
        case .skin: "Skin"
        case .fatigue: "Energy"
        case .sleep: "Sleep"
        case .mood: "Mood & stress"
        case .allergy: "Allergy"
        case .period: "Period & pelvic"
        case .urinary: "Urinary & prostate"
        case .general: "General"
        }
    }

    var symbol: String {
        switch self {
        case .cold: "thermometer.medium"
        case .head: "brain.head.profile"
        case .ent: "ear.fill"
        case .eyes: "eye.fill"
        case .chest: "heart.fill"
        case .stomach: "fork.knife"
        case .ortho: "figure.walk"
        case .skin: "hand.raised.fill"
        case .fatigue: "battery.25percent"
        case .sleep: "moon.zzz.fill"
        case .mood: "cloud.sun.fill"
        case .allergy: "leaf.fill"
        case .period: "drop.fill"
        case .urinary: "toilet.fill"
        case .general: "stethoscope"
        }
    }

    var color: Color {
        switch self {
        case .cold, .chest: Theme.Metric.red
        case .head, .mood: Theme.Metric.purple
        case .ent: Theme.Card.labs
        case .eyes, .sleep: Theme.Metric.blue
        case .stomach, .fatigue: Theme.Metric.orange
        case .ortho, .skin: Theme.Card.medicines
        case .allergy: Theme.Card.symptoms
        case .period: CyclePhase.menstrual.color
        case .urinary: MenStyle.accent
        case .general: Theme.subtle
        }
    }
}

/// Typefaces for the writing on a note. The user picks one per note, so these sit
/// outside the app's UI type scale (see DESIGN.md › Notes).
enum NoteFont: String, CaseIterable, Identifiable {
    case handwritten, marker, chalk, typewriter, serif, classic

    var id: Self { self }

    var title: String {
        switch self {
        case .handwritten: "Handwritten"
        case .marker: "Marker"
        case .chalk: "Chalk"
        case .typewriter: "Typewriter"
        case .serif: "Serif"
        case .classic: "Classic"
        }
    }

    func font(size: CGFloat) -> Font {
        switch self {
        case .handwritten: .custom("Noteworthy-Light", fixedSize: size)
        case .marker: .custom("MarkerFelt-Thin", fixedSize: size)
        case .chalk: .custom("ChalkboardSE-Regular", fixedSize: size)
        case .typewriter: .custom("AmericanTypewriter", fixedSize: size)
        case .serif: .system(size: size, design: .serif)
        case .classic: Typography.drawn(size) // the app's own face, SF Compact
        }
    }
}

/// One of the sticky-note artworks (`Note01`–`Note12`) and where writing goes on it.
/// All geometry is in the SVG's own units; `textCenter`/`textSize` describe the
/// writable box (clear of tape, holes and headers), tilted by `angle` degrees.
struct NoteStyle: Identifiable {
    let id: Int
    let name: String
    let paper: UInt32
    let viewBox: CGSize
    let textCenter: CGPoint
    let textSize: CGSize
    let angle: Double
    let paperSide: CGFloat

    var asset: String { String(format: "Note%02d", id) }
    var paperColor: Color { Color(hex: paper) }

    /// Writing size for a note drawn at `scale` × its SVG size.
    func fontSize(scale: CGFloat) -> CGFloat { paperSide * scale * 0.058 }

    static func style(id: Int) -> NoteStyle { all.first { $0.id == id } ?? all[1] }

    static let all: [NoteStyle] = [
        NoteStyle(id: 1, name: "Marigold", paper: 0xFCC956, viewBox: CGSize(width: 354, height: 326), textCenter: CGPoint(x: 172.9, y: 191.1), textSize: CGSize(width: 240.2, height: 205.0), angle: 1.4, paperSide: 292.9),
        NoteStyle(id: 2, name: "Blush", paper: 0xF7A7A6, viewBox: CGSize(width: 330, height: 332), textCenter: CGPoint(x: 180.7, y: 175.2), textSize: CGSize(width: 210.9, height: 222.6), angle: -6.4, paperSide: 292.9),
        NoteStyle(id: 3, name: "Sky grid", paper: 0xA0EBF1, viewBox: CGSize(width: 316, height: 330), textCenter: CGPoint(x: 155.4, y: 179.0), textSize: CGSize(width: 240.2, height: 225.5), angle: 3.8, paperSide: 292.9),
        NoteStyle(id: 4, name: "Mint lines", paper: 0xC9E7DF, viewBox: CGSize(width: 314, height: 340), textCenter: CGPoint(x: 161.9, y: 190.0), textSize: CGSize(width: 222.6, height: 187.5), angle: -3.6, paperSide: 292.9),
        NoteStyle(id: 5, name: "Sea glass", paper: 0xC9E7DF, viewBox: CGSize(width: 359, height: 324), textCenter: CGPoint(x: 193.3, y: 153.1), textSize: CGSize(width: 232.2, height: 192.5), angle: -7.0, paperSide: 283.2),
        NoteStyle(id: 6, name: "Peach", paper: 0xFBD2B4, viewBox: CGSize(width: 309, height: 328), textCenter: CGPoint(x: 152.3, y: 170.5), textSize: CGSize(width: 237.2, height: 199.2), angle: 2.4, paperSide: 292.9),
        NoteStyle(id: 7, name: "Legal pad", paper: 0xFFD17B, viewBox: CGSize(width: 320, height: 346), textCenter: CGPoint(x: 170.3, y: 197.0), textSize: CGSize(width: 222.6, height: 216.7), angle: -4.5, paperSide: 292.9),
        NoteStyle(id: 8, name: "Binder", paper: 0xDBECC2, viewBox: CGSize(width: 311, height: 311), textCenter: CGPoint(x: 168.7, y: 154.8), textSize: CGSize(width: 213.8, height: 243.1), angle: 2.5, paperSide: 292.9),
        NoteStyle(id: 9, name: "Coral dots", paper: 0xF48A94, viewBox: CGSize(width: 361, height: 325), textCenter: CGPoint(x: 186.6, y: 160.9), textSize: CGSize(width: 240.2, height: 210.9), angle: 5.2, paperSide: 292.9),
        NoteStyle(id: 10, name: "Slate", paper: 0xB2BDC3, viewBox: CGSize(width: 315, height: 315), textCenter: CGPoint(x: 151.9, y: 171.1), textSize: CGSize(width: 247.6, height: 220.4), angle: 0.6, paperSide: 302.0),
        NoteStyle(id: 11, name: "Spiral", paper: 0x7EC6DC, viewBox: CGSize(width: 328, height: 340), textCenter: CGPoint(x: 165.7, y: 205.3), textSize: CGSize(width: 240.2, height: 193.3), angle: 3.5, paperSide: 292.9),
        NoteStyle(id: 12, name: "Graph paper", paper: 0xFEF4E8, viewBox: CGSize(width: 351, height: 339), textCenter: CGPoint(x: 189.3, y: 183.8), textSize: CGSize(width: 228.5, height: 219.7), angle: -4.2, paperSide: 292.9),
    ]
}

/// Dates as the notes show them: "1st Oct, 12:30 PM", "10th Oct 2026", "12:30 PM".
enum NoteDates {
    static func short(_ date: Date) -> String {
        "\(ordinalDay(date)) \(date.formatted(.dateTime.month(.abbreviated))), \(time(date))"
    }

    static func day(_ date: Date) -> String {
        "\(ordinalDay(date)) \(date.formatted(.dateTime.month(.abbreviated))) \(date.formatted(.dateTime.year()))"
    }

    static func time(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute())
    }

    private static func ordinalDay(_ date: Date) -> String {
        let day = Day.calendar.component(.day, from: date)
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        return formatter.string(from: day as NSNumber) ?? "\(day)"
    }
}
