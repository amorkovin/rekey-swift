import AppKit
import SwiftUI

/// Design tokens from spec 03 §1 (colors light/dark, typography, radii, spacing). Shared by all windows.
///
/// Colors adapt to the effective appearance through a dynamic `NSColor`, so they work both in SwiftUI
/// and in AppKit (`NSColor(Tokens.Palette.bg)`). Values are the Electron `ui.css` ones.
enum Tokens {
    // MARK: Colors (spec 03 §1.1)

    enum Palette {
        static let bg = dynamic(light: 0xF2F2F4, dark: 0x1F1F21)
        static let bgOnboarding = dynamic(light: 0xF7F7F9, dark: 0x232325)
        static let toolbar = dynamic(light: 0xEBEBED, dark: 0x2A2A2C)
        static let surface = dynamic(light: 0xFFFFFF, dark: 0x2C2C2E)
        static let surface2 = dynamic(light: 0xFAFAFA, dark: 0x262628)
        static let border = dynamic(light: (0x000000, 0.10), dark: (0xFFFFFF, 0.10))
        static let borderStrong = dynamic(light: (0x000000, 0.15), dark: (0xFFFFFF, 0.16))
        static let separator = dynamic(light: (0x000000, 0.07), dark: (0xFFFFFF, 0.07))
        static let text = dynamic(light: 0x1D1D1F, dark: 0xF5F5F7)
        static let text2 = dynamic(light: 0x3A3A3C, dark: 0xD1D1D6)
        static let text3 = dynamic(light: 0x636366, dark: 0xA1A1A6)
        static let iconMuted = dynamic(light: 0xAEAEB2, dark: 0x6E6E73)
        static let hover = dynamic(light: (0x000000, 0.04), dark: (0xFFFFFF, 0.06))
        static let pressed = dynamic(light: (0x000000, 0.07), dark: (0xFFFFFF, 0.10))
        static let segmentBg = dynamic(light: (0x000000, 0.06), dark: (0xFFFFFF, 0.08))
        static let accent = dynamic(light: 0x007AFF, dark: 0x0A84FF)
        static let accentStrong = dynamic(light: 0x0A6CFF, dark: 0x0A84FF)
        static let accentText = dynamic(light: 0xDCE9FF, dark: 0xDCE9FF)
        static let link = dynamic(light: 0x0066CC, dark: 0x4DA3FF)
        static let linkHover = dynamic(light: 0x004C99, dark: 0x7DBBFF)
        static let codeBg = dynamic(light: (0x007AFF, 0.10), dark: (0x0A84FF, 0.18))
        static let codeText = dynamic(light: 0x0058B8, dark: 0x7DBBFF)
        static let resultBg = dynamic(light: 0xE9F1FE, dark: 0x1C2A40)
        static let resultBorder = dynamic(light: (0x0A6CFF, 0.22), dark: (0x0A84FF, 0.35))
        static let resultSep = dynamic(light: (0x0A6CFF, 0.14), dark: (0x0A84FF, 0.22))
        static let resultAction = dynamic(light: 0x0058B8, dark: 0x7DBBFF)
        static let ok = dynamic(light: 0x1E7B34, dark: 0x32D74B)
        static let warn = dynamic(light: 0xB25000, dark: 0xFF9F0A)
        static let danger = dynamic(light: 0xC4291C, dark: 0xFF6961)
        static let switchOff = dynamic(light: 0xC7C7CC, dark: 0x48484A)
        static let kbdBg = dynamic(light: 0xFFFFFF, dark: 0x3A3A3C)
        static let kbdBorder = dynamic(light: (0x000000, 0.14), dark: (0xFFFFFF, 0.14))
        static let selection = dynamic(light: 0xB3D7FF, dark: 0x2E5A8C)
    }

    /// Indicator pill colors: fixed, the pill is always dark.
    enum Indicator {
        static let background = Color(.sRGB, red: 28 / 255, green: 28 / 255, blue: 30 / 255, opacity: 0.92)
        static let text = Color.white
        static let hint = fixed(0xC7C7CC)
        static let buttonFill = Color.white.opacity(0.16)
        static let buttonFillHover = Color.white.opacity(0.26)
        static let success = fixed(0x4CD964)
        static let warning = fixed(0xFF9F0A)
        static let emptyIcon = fixed(0xC7C7CC)
        static let shadow = Color.black.opacity(0.30)
    }

    // MARK: Typography (spec 03 §1.2)

    enum Fonts {
        static let base = Font.system(size: 13)
        static let small = Font.system(size: 11)
        static let sectionLabel = Font.system(size: 11, weight: .semibold)
        static let titlebar = Font.system(size: 13, weight: .semibold)
        static let pane = Font.system(size: 15)
        static let button = Font.system(size: 13)
        static let indicatorLabel = Font.system(size: 13, weight: .semibold)
        static let indicatorHint = Font.system(size: 12)
        static let indicatorButton = Font.system(size: 12, weight: .medium)
        static let code = Font.system(size: 11, design: .monospaced)
    }

    // MARK: Radii, sizes, spacing (spec 03 §1.3)

    enum Radius {
        static let box: CGFloat = 8
        static let field: CGFloat = 5
        static let button: CGFloat = 6
        static let buttonLarge: CGFloat = 7
        static let pane: CGFloat = 10
        static let dialog: CGFloat = 12
        static let indicatorPill: CGFloat = 17
    }

    enum Size {
        static let buttonHeight: CGFloat = 24
        static let buttonLargeHeight: CGFloat = 30
        static let fieldHeight: CGFloat = 24
        static let iconButton: CGFloat = 28
        static let titlebarHeight: CGFloat = 38
        static let indicatorHeight: CGFloat = 34
        static let indicatorButtonHeight: CGFloat = 24
        static let indicatorIcon: CGFloat = 16
    }

    enum Spacing {
        static let windowTop: CGFloat = 14
        static let windowSide: CGFloat = 16
        static let windowBottom: CGFloat = 16
        static let windowGap: CGFloat = 12
        static let indicatorGap: CGFloat = 10
    }

    // MARK: Helpers

    private static func rgb(_ value: UInt32, alpha: Double = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: alpha
        )
    }

    private static func fixed(_ value: UInt32) -> Color {
        Color(nsColor: rgb(value))
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        dynamic(light: (light, 1), dark: (dark, 1))
    }

    private static func dynamic(light: (UInt32, Double), dark: (UInt32, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let pick = isDark ? dark : light
            return rgb(pick.0, alpha: pick.1)
        })
    }
}
