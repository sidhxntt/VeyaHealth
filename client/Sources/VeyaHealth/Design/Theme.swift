import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// Colour tokens. See DESIGN.md › Colour.
enum Theme {
    static let ink = Color(hex: 0x111216)
    static let subtle = Color(hex: 0x6B7280)
    /// Light screen background, where the sky gradients fade to.
    static let background = Color(hex: 0xF5F3F3)
    /// Translucent white for chips and unselected controls. It sits on a sky or a
    /// glass card, so it is see-through rather than grey (Veya Health 2.0).
    static let surface = Color.white.opacity(0.72)
    /// Opaque grey, for empty tracks and unfilled dots on white or glass.
    static let solid = Color(hex: 0xE7E5E5)
    /// "Done" green: logged, taken, up on last time.
    static let good = Color(hex: 0x2F9E4F)
    /// Writing on sticky notes and the note cards.
    static let noteInk = Color(hex: 0x2B2B2B)

    /// Home card fills.
    enum Card {
        static let metrics = Color(hex: 0x367BC6)
        static let labs = Color(hex: 0xEF8AB8)
        static let symptoms = Color(hex: 0x95B261)
        static let prescriptions = Color(hex: 0xF1A25F)
        /// My Health hero card.
        static let myHealth = Color(hex: 0xA792EF)
        /// Medicines Reminder Logging tile.
        static let medicines = Color(hex: 0xC18D61)
    }

    /// Overall Health Profile insight cards: one gradient per card, deep (top-left)
    /// to light (bottom-right), dark enough at the deep end for white text.
    enum Profile {
        static let insightGradients: [[Color]] = [
            [Color(hex: 0xB45E22), Color(hex: 0xDFA25E)], // copper
            [Color(hex: 0x2E63A8), Color(hex: 0x6FA8E0)], // blue
            [Color(hex: 0x5E8A3A), Color(hex: 0xA3C477)], // green
            [Color(hex: 0x6D55C9), Color(hex: 0xB3A2F2)], // purple
            [Color(hex: 0xB8457A), Color(hex: 0xEC9BC0)], // rose
        ]
    }

    /// Depth-card tints: each card colour with the lighter shade its gradient
    /// starts from. See DESIGN.md › Surfaces.
    enum Depth {
        static let metrics = DepthTint(base: Card.metrics, light: Color(hex: 0x6FA8E0))
        static let labs = DepthTint(base: Card.labs, light: Color(hex: 0xF6B6D3))
        static let symptoms = DepthTint(base: Card.symptoms, light: Color(hex: 0xB9CF8C))
        static let prescriptions = DepthTint(base: Card.prescriptions, light: Color(hex: 0xF7C08D))
        static let myHealth = DepthTint(base: Card.myHealth, light: Color(hex: 0xC4B6F6))
        static let medicines = DepthTint(base: Card.medicines, light: Color(hex: 0xD6AE8A))
        /// Mind tile on My Health: Mind's teal.
        static let mind = DepthTint(base: MindStyle.accent, light: Color(hex: 0x7CC6B9))
        static let form = DepthTint(base: Goal.form, light: Color(hex: 0xEF8A61))
        /// Goal and medicine cards, in the same order as `Goal.palette`.
        static let palette: [DepthTint] = [prescriptions, metrics, symptoms, myHealth, labs, medicines]
    }

    /// Personal Goals and Checks.
    enum Goal {
        /// The custom goal form card.
        static let form = Color(hex: 0xE16941)
        /// Goal cards, in order: orange, blue, green, purple, pink, brown.
        static let palette: [Color] = [
            Card.prescriptions, Card.metrics, Card.symptoms, Card.myHealth, Card.labs, Card.medicines,
        ]
    }

    /// The fanned cards behind the newest prescription or lab report.
    enum Document {
        static let pink = Color(hex: 0xD2408F)
        static let blue = Color(hex: 0x3F5FD8)
    }

    /// Daily Metrics charts, rings and bars.
    enum Metric {
        static let blue = Color(hex: 0x4AA8F0)
        static let orange = Color(hex: 0xEE7B4F)
        static let purple = Color(hex: 0x8F7CEC)
        static let yellow = Color(hex: 0xF5C451)
        static let red = Color(hex: 0xEC5B5B)
        static let green = Color(hex: 0x7ED87E)
        /// Sleep efficiency gauge.
        static let sleep = Color(hex: 0x8DBA5E)
        /// "Up on yesterday" arrow.
        static let up = Color(hex: 0x6CCB7A)
        /// Unfilled bar and ring tracks.
        static let track = Color(hex: 0xC9C7C7)
        /// Highlight behind the selected day.
        static let selection = Color(hex: 0xA9A7A7)
    }
}

/// A depth card's colour and the lighter shade at the top of its gradient.
struct DepthTint {
    let base: Color
    let light: Color
}

/// The light behind each screen: a soft gradient in the feature's colour that
/// fades into `Theme.background` two-thirds of the way down. See DESIGN.md › Sky.
enum Sky {
    /// Home: evening peach to rose.
    case dusk
    case metrics, symptoms, labs, prescriptions, myHealth, goals, workouts, medicines, challenges
    /// Care+: pale pool water, for the talk box in the paper pool's blue.
    case pool

    /// Top and second gradient stops.
    var colors: (top: Color, second: Color) {
        switch self {
        case .dusk: (top: Color(hex: 0xF6D6C1), second: Color(hex: 0xF2DCE6))
        case .metrics: (top: Color(hex: 0xCFDDF4), second: Color(hex: 0xE3E4F2))
        case .symptoms, .workouts: (top: Color(hex: 0xDDE9C9), second: Color(hex: 0xECEFE0))
        case .labs: (top: Color(hex: 0xF7D3E3), second: Color(hex: 0xF3E3EC))
        case .prescriptions, .goals: (top: Color(hex: 0xF8DCC4), second: Color(hex: 0xF4E6DA))
        case .myHealth: (top: Color(hex: 0xE2DBFA), second: Color(hex: 0xECE6F6))
        case .medicines: (top: Color(hex: 0xEBDCCB), second: Color(hex: 0xF1E7DD))
        case .challenges: (top: Color(hex: 0xF2D3BC), second: Color(hex: 0xF3E2D6))
        case .pool: (top: Color(hex: 0xCBEBF1), second: Color(hex: 0xE2F1F3))
        }
    }

    /// Eyebrow labels on this sky: a deep shade of the same hue.
    var eyebrow: Color {
        switch self {
        case .dusk, .challenges: Color(hex: 0x9A5B34)
        case .metrics: Color(hex: 0x4D5E86)
        case .symptoms, .workouts: Color(hex: 0x5A7337)
        case .labs: Color(hex: 0xA3436F)
        case .prescriptions, .goals: Color(hex: 0xA0592A)
        case .myHealth: Color(hex: 0x5E4BB0)
        case .medicines: Color(hex: 0x7E5634)
        case .pool: Color(hex: 0x0E6A79)
        }
    }

    /// The glow in the top-right corner: warm on Home, white elsewhere.
    var glow: Color {
        self == .dusk ? Color(hex: 0xFFD6AA, opacity: 0.9) : .white.opacity(0.75)
    }
}

extension Theme {
    /// The health score's colour, the same everywhere it's drawn (the Health
    /// Profile medallion, the avatar rings): green from 70 (Good and Excellent),
    /// orange 50–69 (Fair), red under 50 (Needs attention).
    static func scoreColor(_ score: Int) -> Color {
        switch score {
        case 70...: good
        case 50..<70: Metric.orange
        default: Metric.red
        }
    }
}
