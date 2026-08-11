import SwiftUI
import UIKit

/// App-wide visual tokens. Every color is backed by a dynamic UIColor so views do not
/// branch on the current appearance themselves.
enum DesignTokens {
    static let bg = adaptive(
        dark: uiColor(red: 10, green: 11, blue: 13),
        light: uiColor(red: 251, green: 250, blue: 248)
    )
    static let panel = adaptive(
        dark: uiColor(red: 19, green: 21, blue: 24),
        light: uiColor(red: 255, green: 255, blue: 255)
    )
    static let raised = adaptive(
        dark: uiColor(red: 28, green: 31, blue: 36),
        light: uiColor(red: 239, green: 238, blue: 234)
    )
    static let line = adaptive(
        dark: uiColor(red: 255, green: 255, blue: 255, alpha: 0.07),
        light: uiColor(red: 0, green: 0, blue: 0, alpha: 0.09)
    )
    static let line2 = adaptive(
        dark: uiColor(red: 255, green: 255, blue: 255, alpha: 0.14),
        light: uiColor(red: 0, green: 0, blue: 0, alpha: 0.18)
    )
    static let fg = adaptive(
        dark: uiColor(red: 237, green: 239, blue: 242),
        light: uiColor(red: 22, green: 24, blue: 28)
    )
    static let fg2 = adaptive(
        dark: uiColor(red: 165, green: 172, blue: 181),
        light: uiColor(red: 95, green: 101, blue: 108)
    )
    static let fg3 = adaptive(
        dark: uiColor(red: 122, green: 130, blue: 139),
        light: uiColor(red: 110, green: 116, blue: 124)
    )
    static let acc = adaptive(
        dark: uiColor(red: 76, green: 155, blue: 245),
        light: uiColor(red: 31, green: 111, blue: 224)
    )
    static let accInk = adaptive(
        dark: uiColor(red: 6, green: 18, blue: 31),
        light: uiColor(red: 255, green: 255, blue: 255)
    )
    static let accSoft = adaptive(
        dark: uiColor(red: 76, green: 155, blue: 245, alpha: 0.14),
        light: uiColor(red: 31, green: 111, blue: 224, alpha: 0.10)
    )
    static let amber = adaptive(
        dark: uiColor(red: 232, green: 179, blue: 65),
        light: uiColor(red: 185, green: 130, blue: 42)
    )
    static let flat = adaptive(
        dark: uiColor(red: 138, green: 144, blue: 153),
        light: uiColor(red: 138, green: 144, blue: 153)
    )

    // Direction bases stay private. Views must use UpDownColor so the user's
    // red-up/green-down convention remains the single routing point.
    private static let redDirectionBase = adaptive(
        dark: uiColor(red: 255, green: 77, blue: 69),
        light: uiColor(red: 222, green: 52, blue: 43)
    )
    private static let greenDirectionBase = adaptive(
        dark: uiColor(red: 22, green: 184, blue: 114),
        light: uiColor(red: 14, green: 154, blue: 92)
    )

    static func gainLossColor(for role: GainLossColorRole) -> Color {
        switch role {
        case .red: return redDirectionBase
        case .green: return greenDirectionBase
        case .neutral: return flat
        }
    }

    private static func adaptive(dark: UIColor, light: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    private static func uiColor(
        red: CGFloat,
        green: CGFloat,
        blue: CGFloat,
        alpha: CGFloat = 1
    ) -> UIColor {
        UIColor(
            red: red / 255,
            green: green / 255,
            blue: blue / 255,
            alpha: alpha
        )
    }
}

/// Font entry points for the app's sans-serif text and aligned monospaced numbers.
enum DesignTypography {
    static func text(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .default).weight(weight)
    }

    static func text(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func number(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .monospaced).weight(weight)
    }

    static func number(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}
