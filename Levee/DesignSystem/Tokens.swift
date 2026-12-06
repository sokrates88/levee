import SwiftUI

/// Design tokens.
///
/// The values are read off the seven Levity screenshots (paper-warm light
/// theme, one amber accent, blue reserved for links). They are starting
/// points for on-device calibration — see the design spec for the caveat.
enum LeveeColor {
    // Light
    static let paper = Color(hex: 0xF7F3EC)
    static let field = Color(hex: 0xEFE9DF)
    static let pressed = Color(hex: 0xE9E2D6)
    static let ink = Color(hex: 0x1C1B19)
    static let inkSecondary = Color(hex: 0x6E6A62)
    static let inkTertiary = Color(hex: 0x9A948A)
    static let hairline = Color(hex: 0xE2DCD2)

    // Accent & links
    static let accent = Color(hex: 0xE9A63A)
    static let accentText = Color(hex: 0xC0741D)
    static let accentSoft = Color(hex: 0xE9A63A).opacity(0.14)
    static let link = Color(hex: 0x2F6BE0)

    // Dark
    static let darkPaper = Color(hex: 0x17161A)
    static let darkField = Color(hex: 0x26252A)
    static let darkControl = Color(hex: 0x2C2B31)
    static let darkInk = Color(hex: 0xEDEAE3)
    static let darkInkSecondary = Color(hex: 0xA8A49B)
    static let darkInkTertiary = Color(hex: 0x7A766E)
    static let darkHairline = Color(hex: 0x33323A)
    static let darkAccent = Color(hex: 0xF0B24B)
    static let darkLink = Color(hex: 0x7FA6F5)
}

/// Semantic colours that follow the system appearance.
struct LeveePalette {
    let background: Color
    let field: Color
    let text: Color
    let secondaryText: Color
    let tertiaryText: Color
    let hairline: Color
    let accent: Color
    let accentText: Color
    let link: Color

    static func current(_ scheme: ColorScheme) -> LeveePalette {
        scheme == .dark
            ? LeveePalette(background: LeveeColor.darkPaper,
                           field: LeveeColor.darkField,
                           text: LeveeColor.darkInk,
                           secondaryText: LeveeColor.darkInkSecondary,
                           tertiaryText: LeveeColor.darkInkTertiary,
                           hairline: LeveeColor.darkHairline,
                           accent: LeveeColor.darkAccent,
                           accentText: LeveeColor.darkAccent,
                           link: LeveeColor.darkLink)
            : LeveePalette(background: LeveeColor.paper,
                           field: LeveeColor.field,
                           text: LeveeColor.ink,
                           secondaryText: LeveeColor.inkSecondary,
                           tertiaryText: LeveeColor.inkTertiary,
                           hairline: LeveeColor.hairline,
                           accent: LeveeColor.accent,
                           accentText: LeveeColor.accentText,
                           link: LeveeColor.link)
    }
}

/// Type scale (SF Pro, generous line height — the "paper" feel comes from
/// 16 pt body at 1.65 line height, not from the typeface).
enum LeveeFont {
    static func documentTitle() -> Font { .system(size: 28, weight: .bold) }
    static func sectionHeading() -> Font { .system(size: 20, weight: .semibold) }
    static func body() -> Font { .system(size: 16, weight: .regular) }
    static func listTitle() -> Font { .system(size: 16, weight: .semibold) }
    static func snippet() -> Font { .system(size: 12, weight: .regular) }
    static func meta() -> Font { .system(size: 10.5, weight: .regular) }
    static func sectionLabel() -> Font { .system(size: 11, weight: .semibold) }
    static func headerTitle() -> Font { .system(size: 13.5, weight: .semibold) }
    static func code() -> Font { .system(size: 12.5, design: .monospaced) }
}

enum LeveeMetrics {
    static let screenMargin: CGFloat = 22
    static let headerHeight: CGFloat = 52
    static let circleButton: CGFloat = 32
    static let rowHeight: CGFloat = 44
    static let cornerField: CGFloat = 10
    static let cornerButton: CGFloat = 12
    static let fabSize: CGFloat = 56
    static let bodyLineHeight: CGFloat = 1.65
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}
