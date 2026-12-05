import CoreText
import SwiftUI
import UIKit

/// App-wide type scale. Every piece of text in the app is SF Compact, in one of these roles (4 Dec: the intro's
/// style, app-wide): big words light and airy, small words a touch heavier, numbers in tabular figures.
/// See DESIGN.md › Typography. Don't set `.font(.system(size:))`, `.fontWeight` or `.bold()` on text in views:
/// a role's weight is part of the role.
enum Typography {
    /// Screen titles. SF Compact Light 40.
    static var title: Font { compactTitle }
    /// The wordmark, "Veya Health": the title's size in SF Compact Bold 40.
    static var wordmark: Font { compactWordmark }
    /// Headlines. SF Compact Light 36.
    static var heading: Font { compactHeading }
    /// Supporting copy and body text. SF Compact Medium 15.
    static var subtext: Font { compactSubtext }
    /// Button labels. SF Compact Semibold 19.
    static var button: Font { compactButton }
    /// Titles on cards and tiles. SF Compact Regular 24.
    static var cardTitle: Font { compactCardTitle }
    /// Hero numbers, like total sleep on Overview. SF Compact Light 88.
    static var display: Font { compactDisplay }
    /// Small labels: chart titles and axes, stat labels, tab-bar labels, bands ("High"). SF Compact Medium 12.
    static var caption: Font { compactCaption }
    /// Small all-caps label above a heading or section: "MONDAY · 16 NOV".
    /// SF Compact Semibold 11; pair with `.eyebrowStyle()` for the caps and tracking.
    static var eyebrow: Font { compactEyebrow }
    /// Numbers that are the point of a card: streaks, scores, times. SF Compact with tabular figures, so counting
    /// up doesn't jitter: Light from 40 up, Regular below. Steps: 72 hero, 56, 52, 48 and 40 headline, 30, 28, 24
    /// and 22 inside tiles. Use only these sizes.
    static func numeral(_ size: CGFloat = 56) -> Font {
        Cache.shared.font(size: size, weight: size >= 40 ? Weight.light.value : Weight.regular.value, tabular: true)
    }

    /// The weights SF Compact is used at.
    enum Weight: Sendable {
        case light, regular, medium, semibold, bold
        /// The `wght` axis value (Light is the font's own named instance).
        var value: Double {
            switch self {
            case .light: 350.524
            case .regular: 400
            case .medium: 510
            case .semibold: 590
            case .bold: 700
            }
        }
    }

    /// Only for artwork drawn at its own fixed size and exported, not for screens: the Health Card, the doctor's
    /// PDF and the memoji's initial. Still SF Compact (tabular figures), at the artwork's own size and weight.
    static func drawn(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        Cache.shared.font(size: size, weight: weight.value, tabular: true)
    }

    /// Handwriting, only for Construct's script-over lockup (the hand written across a heavy word). The
    /// system's Savoye LET, else Snell Roundhand Bold. Not used on screen right now.
    static func script(_ size: CGFloat) -> Font {
        for name in ["SavoyeLetPlain", "SnellRoundhand-Bold"] {
            if let font = UIFont(name: name, size: size) { return Font(font) }
        }
        return .system(size: size, weight: .regular, design: .serif).italic()
    }

    // MARK: - SF Compact

    // Loaded once: the system file is read and its weight axis set only the first time.
    private static let compactTitle = Cache.shared.font(size: 40, weight: Weight.light.value)
    private static let compactWordmark = Cache.shared.font(size: 40, weight: Weight.bold.value)
    private static let compactHeading = Cache.shared.font(size: 36, weight: Weight.light.value)
    private static let compactSubtext = Cache.shared.font(size: 15, weight: Weight.medium.value)
    private static let compactButton = Cache.shared.font(size: 19, weight: Weight.semibold.value)
    private static let compactCardTitle = Cache.shared.font(size: 24, weight: Weight.regular.value)
    private static let compactDisplay = Cache.shared.font(size: 88, weight: Weight.light.value, tabular: true)
    private static let compactCaption = Cache.shared.font(size: 12, weight: Weight.medium.value)
    private static let compactEyebrow = Cache.shared.font(size: 11, weight: Weight.semibold.value)

    /// SF Compact at a size and weight, made once and kept.
    private final class Cache: @unchecked Sendable {
        static let shared = Cache()
        private let lock = NSLock()
        private var fonts: [String: Font] = [:]
        private let base: CTFontDescriptor? = {
            let url = URL(fileURLWithPath: "/System/Library/Fonts/Core/SFCompact.ttf") as CFURL
            return (CTFontManagerCreateFontDescriptorsFromURL(url) as? [CTFontDescriptor])?.first
        }()

        func font(size: CGFloat, weight: Double, tabular: Bool = false) -> Font {
            let key = "\(size)-\(weight)-\(tabular)"
            lock.lock()
            defer { lock.unlock() }
            if let font = fonts[key] { return font }
            let font = Self.make(base: base, size: size, weight: weight, tabular: tabular)
            fonts[key] = font
            return font
        }

        /// iOS ships SF Compact as a variable font but has no public API for it, and looking it up by name
        /// (".SFCompact-Light") silently returns Times. Load the system copy directly and set the weight axis
        /// (and tabular figures for numbers). If it's ever missing: SF Pro at the same size and weight.
        private static func make(base: CTFontDescriptor?, size: CGFloat, weight: Double, tabular: Bool) -> Font {
            if let base {
                let wghtAxis = NSNumber(value: 0x7767_6874 as UInt32) // 'wght'
                var attributes: [String: Any] = [kCTFontVariationAttribute as String: [wghtAxis: NSNumber(value: weight)]]
                if tabular {
                    let feature: [String: Any] = [
                        kCTFontFeatureTypeIdentifierKey as String: kNumberSpacingType,
                        kCTFontFeatureSelectorIdentifierKey as String: kMonospacedNumbersSelector,
                    ]
                    attributes[kCTFontFeatureSettingsAttribute as String] = [feature]
                }
                let descriptor = CTFontDescriptorCreateCopyWithAttributes(base, attributes as CFDictionary)
                let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)
                if (CTFontCopyFamilyName(font) as String).contains("Compact") { return Font(font) }
            }
            let fallback: Font.Weight = switch weight {
            case ..<380: .light
            case ..<450: .regular
            case ..<550: .medium
            case ..<650: .semibold
            default: .bold
            }
            let system = Font.system(size: size, weight: fallback)
            return tabular ? system.monospacedDigit() : system
        }
    }
}

extension View {
    /// Caps and +0.08em tracking for `Typography.eyebrow` labels.
    func eyebrowStyle() -> some View {
        self.textCase(.uppercase).tracking(0.9)
    }
}
