import SwiftUI
import Testing

@testable import BarlunariPresentation

/// 予定や文字を置く面の色。パネルの背景に `Theme.Fill.card` を重ねた色である。
@MainActor
enum Surface {
    static func cards(isDark: Bool, contrast: ColorSchemeContrast = .standard) -> [Contrast.RGB] {
        let backgrounds = isDark ? CalendarPaletteTests.darkBackgrounds : CalendarPaletteTests.lightBackgrounds
        return backgrounds.map { over(Theme.Fill.card, on: Contrast.rgb($0), isDark: isDark, contrast: contrast) }
    }

    /// `color` を `background` に重ねた色。外観ごとの値を持たないシステムの色は、環境で解決する。
    static func over(
        _ color: ThemeColor, on background: Contrast.RGB, isDark: Bool, contrast: ColorSchemeContrast = .standard
    ) -> Contrast.RGB {
        let (rgb, alpha) = components(of: color, isDark: isDark, contrast: contrast)
        return Contrast.blend(rgb, over: background, opacity: alpha)
    }

    static func components(of color: ThemeColor, isDark: Bool, contrast: ColorSchemeContrast) -> (Contrast.RGB, Double) {
        if let value = color.value(isDark ? .dark : .light, contrast) {
            return ((value.red * 255, value.green * 255, value.blue * 255), value.alpha)
        }
        var environment = EnvironmentValues()
        environment.colorScheme = isDark ? .dark : .light
        return components(of: color.resolve(in: environment))
    }

    static func components(of color: Color.Resolved) -> (Contrast.RGB, Double) {
        ((Double(color.red) * 255, Double(color.green) * 255, Double(color.blue) * 255), Double(color.opacity))
    }
}

/// 外観ごとの色の選び分けと、面の上の文字の読みやすさ。
@MainActor
@Suite struct ThemeColorTests {
    private static let gray = ThemeColor(light: (0, 0.1), dark: (1, 0.2), highLight: (0, 0.3), highDark: (1, 0.4))
    private static let hex = ThemeColor(light: 0x112233, dark: 0x445566, highLight: 0x778899, highDark: 0xAABBCC)

    private static func environment(_ colorScheme: ColorScheme) -> EnvironmentValues {
        var environment = EnvironmentValues()
        environment.colorScheme = colorScheme
        return environment
    }

    @Test(arguments: [
        (ColorScheme.light, ColorSchemeContrast.standard, 0.0, 0.1),
        (.dark, .standard, 1.0, 0.2),
        (.light, .increased, 0.0, 0.3),
        (.dark, .increased, 1.0, 0.4),
    ])
    func 白黒の値は外観とコントラストで選ぶ(colorScheme: ColorScheme, contrast: ColorSchemeContrast, white: Double, alpha: Double) {
        #expect(Self.gray.value(colorScheme, contrast) == ThemeColor.Value(red: white, green: white, blue: white, alpha: alpha))
    }

    @Test(arguments: [
        (ColorScheme.light, ColorSchemeContrast.standard, 0x11, 0x22, 0x33),
        (.dark, .standard, 0x44, 0x55, 0x66),
        (.light, .increased, 0x77, 0x88, 0x99),
        (.dark, .increased, 0xAA, 0xBB, 0xCC),
    ])
    func 十六進の値は外観とコントラストで選ぶ(
        colorScheme: ColorScheme, contrast: ColorSchemeContrast, red: Int, green: Int, blue: Int
    ) {
        let expected = ThemeColor.Value(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, alpha: 1)
        #expect(Self.hex.value(colorScheme, contrast) == expected)
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func 描くときは環境の外観の値になり_不透明度は掛け合わせる(colorScheme: ColorScheme) throws {
        let value = try #require(Self.gray.value(colorScheme, .standard))
        let resolved = Self.gray.resolve(in: Self.environment(colorScheme))
        #expect(abs(Double(resolved.red) - value.red) < 0.001)
        #expect(abs(Double(resolved.opacity) - value.alpha) < 0.001)
        let faded = Self.gray.opacity(0.5).opacity(0.5)
        #expect(abs(Double(faded.resolve(in: Self.environment(colorScheme)).opacity) - value.alpha * 0.25) < 0.001)
        #expect(abs(try #require(faded.value(colorScheme, .standard)).alpha - value.alpha * 0.25) < 0.001)
    }

    @Test func システムの色は外観ごとの色を解決する() {
        let color = ThemeColor(light: .white, dark: .black)
        #expect(color.value(.light, .standard) == nil)
        #expect(color.resolve(in: Self.environment(.light)).red > 0.99)
        #expect(color.resolve(in: Self.environment(.dark)).red < 0.01)
    }

    // MARK: 面の上の文字のコントラスト比

    private static let inks: [(String, ThemeColor)] = [
        ("primary", Theme.Ink.primary), ("secondary", Theme.Ink.secondary),
        ("sunday", Theme.Ink.sunday), ("saturday", Theme.Ink.saturday),
    ]

    /// 外観ごとの値を持たない `primary` は、コントラストを上げた状態の値を環境で作れないので、通常の状態だけを確かめる。
    @Test(arguments: [false, true])
    func 面の上の文字は四・五対一以上(isDark: Bool) {
        for surface in Surface.cards(isDark: isDark) {
            for (name, ink) in Self.inks {
                let ratio = Contrast.ratio(Surface.over(ink, on: surface, isDark: isDark), surface)
                #expect(ratio >= 4.5, "\(name) \(isDark ? "dark" : "light") \(ratio)")
            }
        }
    }

    @Test(arguments: [false, true])
    func コントラストを上げた面の上の文字は四・五対一以上(isDark: Bool) {
        for surface in Surface.cards(isDark: isDark, contrast: .increased) {
            for (name, ink) in Self.inks where name != "primary" {
                let ratio = Contrast.ratio(Surface.over(ink, on: surface, isDark: isDark, contrast: .increased), surface)
                #expect(ratio >= 4.5, "\(name) \(isDark ? "dark" : "light") \(ratio)")
            }
        }
    }

    /// 見出し、曜日の行、フッターの文字は、面に載せずにパネルの背景に直接描く。
    @Test(arguments: [false, true])
    func 背景に直接描く補助の文字は四・五対一以上(isDark: Bool) {
        let backgrounds = isDark ? CalendarPaletteTests.darkBackgrounds : CalendarPaletteTests.lightBackgrounds
        for background in backgrounds.map(Contrast.rgb) {
            for contrast in [ColorSchemeContrast.standard, .increased] {
                let ratio = Contrast.ratio(
                    Surface.over(Theme.Ink.secondary, on: background, isDark: isDark, contrast: contrast), background
                )
                #expect(ratio >= 4.5, "\(isDark ? "dark" : "light") \(contrast) \(ratio)")
            }
        }
    }

    /// 利用者のアクセント色の設定に左右されないよう、既定の青に同じ混ぜ方をした色で確かめる。
    /// `Theme.Ink.accent` がその混ぜ方であることは、アクセント色に対して確かめる。
    @Test(arguments: [false, true])
    func 既定の青のアクセント色の文字は面の上で四・五対一以上(isDark: Bool) {
        let environment = Self.environment(isDark ? .dark : .light)
        func ink(_ base: Color) -> Color {
            isDark ? base.mix(with: .white, by: 0.35) : base.mix(with: .black, by: 0.25)
        }
        #expect(Theme.Ink.accent.resolve(in: environment) == ink(.accentColor).resolve(in: environment))

        // macOS の既定の青（`systemBlue`）の、ライトとダークの sRGB の値。
        let blue = isDark ? Color(hex: 0x0A84FF) : Color(hex: 0x007AFF)
        let (rgb, alpha) = Surface.components(of: ink(blue).resolve(in: environment))
        for surface in Surface.cards(isDark: isDark) {
            let ratio = Contrast.ratio(Contrast.blend(rgb, over: surface, opacity: alpha), surface)
            #expect(ratio >= 4.5, "accent \(isDark ? "dark" : "light") \(ratio)")
        }
    }
}
