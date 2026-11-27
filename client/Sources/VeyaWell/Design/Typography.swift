import CoreText
import SwiftUI
import UIKit

/// App-wide type scale. Every screen uses these nine roles; see DESIGN.md.
/// Don't set `.font(.system(size:))` directly in views.
enum Typography {
    /// Wordmark and screen titles. SF Compact Light 40.
    static var title: Font { sfCompact(size: 40, weight: lightWeight) ?? .system(size: 40, weight: .light) }
    /// Headlines. SF Pro Semibold 36.
    static var heading: Font { .system(size: 36, weight: .semibold) }
    /// Supporting copy under a heading. SF Pro Semibold 15.
    static var subtext: Font { .system(size: 15, weight: .semibold) }
    /// Button labels. SF Pro Semibold 19.
    static var button: Font { .system(size: 19, weight: .semibold) }
    /// Titles on cards and tiles. SF Pro Semibold 24.
    static var cardTitle: Font { .system(size: 24, weight: .semibold) }
    /// Hero numbers, like total sleep on Overview. SF Pro Semibold 88.
    static var display: Font { .system(size: 88, weight: .semibold) }
    /// Small labels: chart titles and axes, stat labels, tab-bar labels. SF Pro Medium 12.
    static var caption: Font { .system(size: 12, weight: .medium) }
    /// Numbers that are the point of a card: streaks, scores, times. SF Pro Rounded
    /// Bold 56 with tabular digits, so counting up doesn't jitter. (2.0)
    /// Other steps of the role: 72 hero, 52, 48 and 40 headline, 28 and 22 inside
    /// tiles. Use only these sizes.
    static func numeral(_ size: CGFloat = 56) -> Font {
        .system(size: size, weight: .bold, design: .rounded).monospacedDigit()
    }
    /// Small all-caps label above a heading or section: "MONDAY · 16 NOV".
    /// SF Pro Semibold 11; pair with `.eyebrowStyle()` for the caps and tracking. (2.0)
    static var eyebrow: Font { .system(size: 11, weight: .semibold) }
    /// Handwriting, only for Construct's script-over lockup (the hand written across a heavy word). The
    /// system's Savoye LET (a fine pen script, the nearest to the design's Hurricane), else Snell
    /// Roundhand Bold. Sizes are the lockup's own (it's drawn large and scaled down).
    static func script(_ size: CGFloat) -> Font {
        for name in ["SavoyeLetPlain", "SnellRoundhand-Bold"] {
            if let font = UIFont(name: name, size: size) { return Font(font) }
        }
        return .system(size: size, weight: .regular, design: .serif).italic()
    }

    // MARK: - SF Compact

    /// `wght` value of SF Compact's "Light" named instance.
    private static let lightWeight = 350.524

    /// iOS ships SF Compact as a variable font but has no public API for it, and
    /// looking it up by name (".SFCompact-Light") silently returns Times. Load the
    /// system copy directly and set the weight axis. Returns nil if it's missing.
    private static func sfCompact(size: CGFloat, weight: Double) -> Font? {
        let url = URL(fileURLWithPath: "/System/Library/Fonts/Core/SFCompact.ttf") as CFURL
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url) as? [CTFontDescriptor],
              let base = descriptors.first
        else { return nil }

        let wghtAxis = NSNumber(value: 0x7767_6874 as UInt32) // 'wght'
        let attributes = [
            kCTFontVariationAttribute as String: [wghtAxis: NSNumber(value: weight)],
        ] as CFDictionary
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(base, attributes)
        let font = CTFontCreateWithFontDescriptor(descriptor, size, nil)

        guard (CTFontCopyFamilyName(font) as String).contains("Compact") else { return nil }
        return Font(font)
    }
}

extension View {
    /// Caps and +0.08em tracking for `Typography.eyebrow` labels.
    func eyebrowStyle() -> some View {
        self.textCase(.uppercase).tracking(0.9)
    }
}
