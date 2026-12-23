import BarlunariDomain
import Foundation
import Synchronization

/// パレットの系統。割り当てで、彩度の低い色を灰色の系統へ寄せるために使う。
public enum PaletteFamily: Sendable, Equatable {
    /// 色相で区別する有彩色。
    case chromatic
    /// 彩度の低い灰色の系統。
    case neutral
    /// 茶色、砂色のような、彩度が低く色相のある系統。
    case earth
}

/// 外観ごとの、役割別の色。値は `0xRRGGBB` の sRGB である。
public struct PaletteRoles: Sendable, Equatable {
    /// 薄い背景。日の欄のブロック、予定一覧の次の予定、月表示の未回答と終わった予定の帯の背景で、標準の文字色が 4.5:1 以上で読める。
    public let tint: UInt32
    /// `tint` より濃い背景。月表示のこれからの帯と、日の欄の次の予定・進行中の予定・詳細を開いている予定に使う。
    public let selectedTint: UInt32
    /// 点と線。点、左端の線、枠線、一覧の線に使う。その外観のウインドウの背景に対して 3:1 以上である。
    public let accent: UInt32

    init(tint: UInt32, selectedTint: UInt32, accent: UInt32) {
        self.tint = tint
        self.selectedTint = selectedTint
        self.accent = accent
    }
}

/// パレットの色 1 つ。名前、系統、割り当ての基準になる色、ライトとダークの役割別の色を持つ。
public struct PaletteColor: Sendable, Equatable {
    public let name: String
    public let family: PaletteFamily
    /// 割り当てで、カレンダーの色との近さを測る基準の色。
    public let reference: UInt32
    public let light: PaletteRoles
    public let dark: PaletteRoles

    public func roles(isDark: Bool) -> PaletteRoles { isDark ? dark : light }
}

/// カレンダーの色を、見やすく作ったパレットの色に割り当てる。
///
/// 値は OKLCH で作り、sRGB に収まる最大の彩度に切り詰めて、16 進の固定値にした。
/// 色相ごとに、ライトは点と線をウインドウの背景に 3:1 以上になる明度に置く。ダークは点を明るく置き、隣り合う色相は明度を交互にずらして区別しやすくした。
public enum CalendarPalette {
    /// 過去の予定の点と線を描くときの不透明度。点と線がこの値でもウインドウの背景に対して 3:1 以上を保つ。
    public static let pastOpacity: Double = 0.85
    /// 辞退した予定の破線の枠を描くときの不透明度。
    public static let declinedBorderOpacity: Double = 0.7
    /// 終わった予定と辞退した予定の、薄い背景を描くときの不透明度。
    public static let pastTintOpacity: Double = 0.5

    /// パレットの全色。有彩色、灰色の系統、茶色などの順に並ぶ。
    public static let all: [PaletteColor] = [
        PaletteColor(
            name: "Ruby", family: .chromatic, reference: 0xD46784,
            light: PaletteRoles(tint: 0xFFE8EC, selectedTint: 0xFFD0D9, accent: 0xCE4972),
            dark: PaletteRoles(tint: 0x42232A, selectedTint: 0x62313D, accent: 0xE25C83)
        ),
        PaletteColor(
            name: "Crimson", family: .chromatic, reference: 0xD66775,
            light: PaletteRoles(tint: 0xFFE8E9, selectedTint: 0xFFD1D3, accent: 0xBE3851),
            dark: PaletteRoles(tint: 0x432326, selectedTint: 0x633137, accent: 0xF66C7F)
        ),
        PaletteColor(
            name: "Coral", family: .chromatic, reference: 0xD76868,
            light: PaletteRoles(tint: 0xFFE8E7, selectedTint: 0xFFD1CF, accent: 0xD14A4F),
            dark: PaletteRoles(tint: 0x432423, selectedTint: 0x633231, accent: 0xE55D60)
        ),
        PaletteColor(
            name: "Tomato", family: .chromatic, reference: 0xD76A58,
            light: PaletteRoles(tint: 0xFFE9E4, selectedTint: 0xFFD2C9, accent: 0xBF3D2A),
            dark: PaletteRoles(tint: 0x43241F, selectedTint: 0x63322A, accent: 0xF7705A)
        ),
        PaletteColor(
            name: "Vermilion", family: .chromatic, reference: 0xD56E47,
            light: PaletteRoles(tint: 0xFFE9E1, selectedTint: 0xFFD3C3, accent: 0xCD5119),
            dark: PaletteRoles(tint: 0x42251A, selectedTint: 0x623423, accent: 0xE26431)
        ),
        PaletteColor(
            name: "Orange", family: .chromatic, reference: 0xD07431,
            light: PaletteRoles(tint: 0xFFEADD, selectedTint: 0xFFD4BA, accent: 0xA75200),
            dark: PaletteRoles(tint: 0x412716, selectedTint: 0x60361A, accent: 0xED7A19)
        ),
        PaletteColor(
            name: "Tangerine", family: .chromatic, reference: 0xC87B13,
            light: PaletteRoles(tint: 0xFFEBD7, selectedTint: 0xFCD6B2, accent: 0xAB6700),
            dark: PaletteRoles(tint: 0x3E2912, selectedTint: 0x5C3A12, accent: 0xC57700)
        ),
        PaletteColor(
            name: "Amber", family: .chromatic, reference: 0xBA8400,
            light: PaletteRoles(tint: 0xFDECD1, selectedTint: 0xF5DAAF, accent: 0x896100),
            dark: PaletteRoles(tint: 0x3A2B0F, selectedTint: 0x563D0B, accent: 0xC78E00)
        ),
        PaletteColor(
            name: "Yellow", family: .chromatic, reference: 0xAA8D00,
            light: PaletteRoles(tint: 0xF7EFD1, selectedTint: 0xECDEAE, accent: 0x8C7300),
            dark: PaletteRoles(tint: 0x362D0E, selectedTint: 0x4F410A, accent: 0xA38700)
        ),
        PaletteColor(
            name: "Citron", family: .chromatic, reference: 0x9B9300,
            light: PaletteRoles(tint: 0xF1F1D2, selectedTint: 0xE3E1B0, accent: 0x6F6900),
            dark: PaletteRoles(tint: 0x312F10, selectedTint: 0x48440E, accent: 0xA39B00)
        ),
        PaletteColor(
            name: "Lime", family: .chromatic, reference: 0x859B26,
            light: PaletteRoles(tint: 0xEBF3D5, selectedTint: 0xD8E5B6, accent: 0x6A7E00),
            dark: PaletteRoles(tint: 0x2B3114, selectedTint: 0x3E4817, accent: 0x7C9300)
        ),
        PaletteColor(
            name: "Chartreuse", family: .chromatic, reference: 0x6CA140,
            light: PaletteRoles(tint: 0xE4F5DA, selectedTint: 0xCEE8BD, accent: 0x417400),
            dark: PaletteRoles(tint: 0x243319, selectedTint: 0x334A20, accent: 0x69A929)
        ),
        PaletteColor(
            name: "Green", family: .chromatic, reference: 0x4EA558,
            light: PaletteRoles(tint: 0xDEF6DF, selectedTint: 0xC4EAC5, accent: 0x028C2C),
            dark: PaletteRoles(tint: 0x1D341F, selectedTint: 0x274C2A, accent: 0x279E3E)
        ),
        PaletteColor(
            name: "Grass", family: .chromatic, reference: 0x2CA86C,
            light: PaletteRoles(tint: 0xDAF7E4, selectedTint: 0xBCEBCD, accent: 0x007948),
            dark: PaletteRoles(tint: 0x173524, selectedTint: 0x1B4E33, accent: 0x00AF6B)
        ),
        PaletteColor(
            name: "Emerald", family: .chromatic, reference: 0x00A87E,
            light: PaletteRoles(tint: 0xD6F8E9, selectedTint: 0xB6ECD5, accent: 0x008865),
            dark: PaletteRoles(tint: 0x113529, selectedTint: 0x0D4E3A, accent: 0x009D75)
        ),
        PaletteColor(
            name: "Jade", family: .chromatic, reference: 0x00A78E,
            light: PaletteRoles(tint: 0xD3F8EE, selectedTint: 0xB1EDDD, accent: 0x007764),
            dark: PaletteRoles(tint: 0x0C362D, selectedTint: 0x004E42, accent: 0x00AD93)
        ),
        PaletteColor(
            name: "Mint", family: .chromatic, reference: 0x00A59B,
            light: PaletteRoles(tint: 0xD2F8F3, selectedTint: 0xAEECE5, accent: 0x00867D),
            dark: PaletteRoles(tint: 0x073532, selectedTint: 0x004E48, accent: 0x009B91)
        ),
        PaletteColor(
            name: "Teal", family: .chromatic, reference: 0x00A3A6,
            light: PaletteRoles(tint: 0xD1F7F8, selectedTint: 0xACECED, accent: 0x007577),
            dark: PaletteRoles(tint: 0x053536, selectedTint: 0x004D4E, accent: 0x00AAAD)
        ),
        PaletteColor(
            name: "Cyan", family: .chromatic, reference: 0x00A2B3,
            light: PaletteRoles(tint: 0xD1F7FD, selectedTint: 0xACEBF4, accent: 0x008493),
            dark: PaletteRoles(tint: 0x06343A, selectedTint: 0x004C54, accent: 0x0098A8)
        ),
        PaletteColor(
            name: "Sky", family: .chromatic, reference: 0x009FC2,
            light: PaletteRoles(tint: 0xD6F4FF, selectedTint: 0xAFE9FC, accent: 0x00738D),
            dark: PaletteRoles(tint: 0x0A333F, selectedTint: 0x004A5C, accent: 0x00A6CB)
        ),
        PaletteColor(
            name: "Azure", family: .chromatic, reference: 0x009BD6,
            light: PaletteRoles(tint: 0xDDF2FF, selectedTint: 0xBAE5FF, accent: 0x0080B2),
            dark: PaletteRoles(tint: 0x123142, selectedTint: 0x104863, accent: 0x0093CC)
        ),
        PaletteColor(
            name: "Blue", family: .chromatic, reference: 0x3D94E0,
            light: PaletteRoles(tint: 0xE2F0FF, selectedTint: 0xC4E2FF, accent: 0x006EB6),
            dark: PaletteRoles(tint: 0x193045, selectedTint: 0x204567, accent: 0x269EFB)
        ),
        PaletteColor(
            name: "Cobalt", family: .chromatic, reference: 0x5D8EE4,
            light: PaletteRoles(tint: 0xE6EFFF, selectedTint: 0xCCDFFF, accent: 0x3A73DB),
            dark: PaletteRoles(tint: 0x202E46, selectedTint: 0x2C4269, accent: 0x4C87F0)
        ),
        PaletteColor(
            name: "Indigo", family: .chromatic, reference: 0x7487E4,
            light: PaletteRoles(tint: 0xE9EEFF, selectedTint: 0xD3DDFF, accent: 0x4D5DCB),
            dark: PaletteRoles(tint: 0x262C46, selectedTint: 0x363F69, accent: 0x7B91FF)
        ),
        PaletteColor(
            name: "Iris", family: .chromatic, reference: 0x8781E0,
            light: PaletteRoles(tint: 0xECEDFF, selectedTint: 0xDADAFF, accent: 0x7366D9),
            dark: PaletteRoles(tint: 0x2B2A45, selectedTint: 0x3F3C67, accent: 0x857AEF)
        ),
        PaletteColor(
            name: "Violet", family: .chromatic, reference: 0x997BD9,
            light: PaletteRoles(tint: 0xF0EBFF, selectedTint: 0xE1D7FF, accent: 0x7950C1),
            dark: PaletteRoles(tint: 0x302843, selectedTint: 0x473A64, accent: 0xAA83F9)
        ),
        PaletteColor(
            name: "Purple", family: .chromatic, reference: 0xA875CF,
            light: PaletteRoles(tint: 0xF5E9FF, selectedTint: 0xEAD3FF, accent: 0x9A5AC8),
            dark: PaletteRoles(tint: 0x352740, selectedTint: 0x4E375F, accent: 0xAD6DDC)
        ),
        PaletteColor(
            name: "Orchid", family: .chromatic, reference: 0xB570C3,
            light: PaletteRoles(tint: 0xFBE6FF, selectedTint: 0xF2D1F8, accent: 0x9945A9),
            dark: PaletteRoles(tint: 0x39263C, selectedTint: 0x54355A, accent: 0xCE77DE)
        ),
        PaletteColor(
            name: "Plum", family: .chromatic, reference: 0xC16CB3,
            light: PaletteRoles(tint: 0xFFE6FA, selectedTint: 0xF9CFF0, accent: 0xB750A9),
            dark: PaletteRoles(tint: 0x3C2438, selectedTint: 0x593353, accent: 0xCB63BC)
        ),
        PaletteColor(
            name: "Magenta", family: .chromatic, reference: 0xCA69A3,
            light: PaletteRoles(tint: 0xFFE7F3, selectedTint: 0xFECEE8, accent: 0xB03C86),
            dark: PaletteRoles(tint: 0x3F2433, selectedTint: 0x5D324B, accent: 0xE76FB8)
        ),
        PaletteColor(
            name: "Pink", family: .chromatic, reference: 0xD06792,
            light: PaletteRoles(tint: 0xFFE7EF, selectedTint: 0xFFCFDF, accent: 0xC94A82),
            dark: PaletteRoles(tint: 0x41232F, selectedTint: 0x603144, accent: 0xDE5D94)
        ),
        PaletteColor(
            name: "Graphite", family: .neutral, reference: 0x545559,
            light: PaletteRoles(tint: 0xECEEF3, selectedTint: 0xDBDEE5, accent: 0x6E7585),
            dark: PaletteRoles(tint: 0x2C2E32, selectedTint: 0x3F4248, accent: 0x818999)
        ),
        PaletteColor(
            name: "Slate", family: .neutral, reference: 0x536676,
            light: PaletteRoles(tint: 0xE1F1FF, selectedTint: 0xC4E2FC, accent: 0x4B6A84),
            dark: PaletteRoles(tint: 0x1E303F, selectedTint: 0x28455D, accent: 0x7C9CB8)
        ),
        PaletteColor(
            name: "Stone", family: .neutral, reference: 0x6D685F,
            light: PaletteRoles(tint: 0xF3EEE3, selectedTint: 0xE5DDCD, accent: 0x7E735D),
            dark: PaletteRoles(tint: 0x322D24, selectedTint: 0x494132, accent: 0x938871)
        ),
        PaletteColor(
            name: "Mauve", family: .neutral, reference: 0x736371,
            light: PaletteRoles(tint: 0xFBE8F8, selectedTint: 0xF1D3ED, accent: 0x795E76),
            dark: PaletteRoles(tint: 0x382736, selectedTint: 0x533850, accent: 0xAC8FA9)
        ),
        PaletteColor(
            name: "Sage", family: .neutral, reference: 0x637867,
            light: PaletteRoles(tint: 0xE1F5E4, selectedTint: 0xC8E8CE, accent: 0x5C7D62),
            dark: PaletteRoles(tint: 0x203324, selectedTint: 0x2C4B33, accent: 0x6F9175)
        ),
        PaletteColor(
            name: "Sand", family: .earth, reference: 0xCDBC9A,
            light: PaletteRoles(tint: 0xF8EDD8, selectedTint: 0xEDDCBB, accent: 0x796435),
            dark: PaletteRoles(tint: 0x362C18, selectedTint: 0x50401E, accent: 0xAC9566)
        ),
        PaletteColor(
            name: "Taupe", family: .neutral, reference: 0x846B62,
            light: PaletteRoles(tint: 0xFFE9E2, selectedTint: 0xFBD4C7, accent: 0x946C5E),
            dark: PaletteRoles(tint: 0x3E2820, selectedTint: 0x5B382C, accent: 0xA88071)
        ),
        PaletteColor(
            name: "Brown", family: .earth, reference: 0x744B27,
            light: PaletteRoles(tint: 0xFEEADB, selectedTint: 0xF7D7BF, accent: 0x905B2A),
            dark: PaletteRoles(tint: 0x3B2A1B, selectedTint: 0x583B24, accent: 0xC58C5C)
        ),
        PaletteColor(
            name: "Bronze", family: .earth, reference: 0x8D6850,
            light: PaletteRoles(tint: 0xFFEADC, selectedTint: 0xF8D6C0, accent: 0x9C6A48),
            dark: PaletteRoles(tint: 0x3C291C, selectedTint: 0x593A26, accent: 0xB17E5B)
        ),
    ]

    /// `color` に最も近いパレットの色。同じ色への問い合わせは記憶した結果を返すので、描画のたびに呼んでよい。
    public static func color(for color: CalendarColor) -> PaletteColor {
        if let index = assignments.withLock({ $0[color] }) { return all[index] }
        let index = nearestIndex(to: color)
        assignments.withLock { $0[color] = index }
        return all[index]
    }

    /// 色のないカレンダーに使う、灰色の系統の Graphite。
    static let fallback: PaletteColor = all.first { $0.name == "Graphite" } ?? all[0]

    private static let assignments = Mutex<[CalendarColor: Int]>([:])

    // MARK: 割り当て

    /// 灰色の系統へ割り当てる彩度の上限（OKLab の a, b の距離）。これ未満は、色相に関わらず灰色の系統にする。
    static let neutralChromaLimit = 0.04
    /// 明度の差の重み。色相を保ったまま、暗い紺や薄い水色を同じ系統に寄せるため、a, b の差より小さくする。
    static let lightnessWeight = 0.25
    /// 灰色の系統の中で選ぶときの明度の差の重み。灰色の系統は明度の差が大きいので、色みの近さを優先する。
    static let neutralLightnessWeight = 0.05

    static func nearestIndex(to color: CalendarColor) -> Int {
        let target = OKLab(hex: UInt32(color.red) << 16 | UInt32(color.green) << 8 | UInt32(color.blue))
        let isNeutral = target.chroma < neutralChromaLimit
        var best = (index: 0, distance: Double.infinity)
        for (index, candidate) in all.enumerated() where (candidate.family == .neutral) == isNeutral {
            let distance = target.distance(to: references[index], lightnessWeight: isNeutral ? neutralLightnessWeight : lightnessWeight)
            if distance < best.distance { best = (index, distance) }
        }
        return best.index
    }

    private static let references: [OKLab] = all.map { OKLab(hex: $0.reference) }

    struct OKLab: Sendable {
        let lightness: Double
        let a: Double
        let b: Double

        var chroma: Double { (a * a + b * b).squareRoot() }

        init(hex: UInt32) {
            func linear(_ value: UInt32) -> Double {
                let c = Double(value) / 255
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            let r = linear(hex >> 16 & 0xFF), g = linear(hex >> 8 & 0xFF), bl = linear(hex & 0xFF)
            let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bl)
            let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bl)
            let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bl)
            lightness = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
            a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
            b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        }

        func distance(to other: OKLab, lightnessWeight: Double) -> Double {
            let dl = (lightness - other.lightness) * lightnessWeight
            let da = a - other.a
            let db = b - other.b
            return (dl * dl + da * da + db * db).squareRoot()
        }
    }
}
