import SwiftUI

/// 画面全体で使う、文字、余白、角丸、線、色、動きの値。View はここの値だけを使い、数値や色をその場で決めない。
///
/// 強さは 3 段階にする。次の予定と進行中の予定がいちばん強く（面と太字）、これからの予定が標準、終わった予定・辞退した予定・補助の情報が弱い。
/// 色は `ThemeColor` で、ライトとダークと「コントラストを上げる」に従う。
enum Theme {
    // MARK: 文字

    /// 文字の大きさと太さ。10pt より小さくしない。1 行の高さに満たない時間軸のブロックだけは、`DayBlockTextPlan` が高さに合わせて小さくする。
    enum Text {
        /// 月の見出し、予定の詳細のタイトル。
        static let title = Font.system(size: 15, weight: .semibold)
        /// 日の見出し、一覧の見出し。
        static let heading = Font.system(size: 13, weight: .semibold)
        /// 予定のタイトル。
        static let event = Font.system(size: 13, weight: .medium)
        /// 次の予定と進行中の予定のタイトル。
        static let eventStrong = Font.system(size: 13, weight: .semibold)
        /// 終わった予定と辞退した予定のタイトル。
        static let eventQuiet = Font.system(size: 13)
        /// 本文、詳細の行。
        static let body = Font.system(size: 12)
        /// ボタンの文字。
        static let control = Font.system(size: 12, weight: .medium)
        /// 選んでいるボタンと、先に目に入れるボタンの文字。
        static let controlStrong = Font.system(size: 12, weight: .semibold)
        /// カレンダーの一覧のチェックボックスの文字。`NSButton` に渡す、`body` と同じ大きさの値。
        static func checkbox(isBold: Bool) -> NSFont { .systemFont(ofSize: 12, weight: isBold ? .semibold : .regular) }
        /// 時刻、場所、状態の語、最終更新。
        static let meta = Font.system(size: 11)
        static let metaStrong = Font.system(size: 11, weight: .semibold)
        /// 曜日、時刻の目盛り、月のマス目の時刻。
        static let micro = Font.system(size: 10)
        /// マス目の日の数字。
        static let dayNumber = Font.system(size: 12)
        static let dayNumberStrong = Font.system(size: 12, weight: .semibold)
    }

    // MARK: 余白

    enum Space {
        /// 予定の行の、タイトルと時刻の間。
        static let xxxs: CGFloat = 1
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let s: CGFloat = 6
        static let m: CGFloat = 8
        /// 操作のボタンの、文字の左右。
        static let button: CGFloat = 10
        static let l: CGFloat = 12
        static let xl: CGFloat = 16
        static let xxl: CGFloat = 24
    }

    // MARK: 角丸

    /// 角丸の半径。外側の角丸より、内側の角丸を小さくする。
    enum Radius {
        static let panel: CGFloat = 20
        static let card: CGFloat = 10
        /// 行、ボタン、予定のブロック。
        static let control: CGFloat = 6
        /// 月のマス目の帯、小さい印。
        static let chip: CGFloat = 4
        /// カレンダーの色の線。
        static let bar: CGFloat = 1.5
    }

    // MARK: 線と印

    enum Line {
        static let hairline: CGFloat = 1
        /// 選択の枠。
        static let emphasis: CGFloat = 2
        /// カレンダーの色を示す、左端の線の幅。
        static let bar: CGFloat = 3
        /// 未回答と辞退の予定を囲む破線の、線と間隔の長さ。
        static let dash: [CGFloat] = [3, 2]
    }

    enum Size {
        /// 見出しとフッターのボタンの高さと、アイコンだけのボタンの幅。
        static let control: CGFloat = 26
        /// 行の中の操作ボタンの高さ。
        static let rowAction: CGFloat = 24
        /// 詳細と案内の主な操作のボタンの高さ。
        static let action: CGFloat = 30
        /// 詳細の行のアイコンの列の幅。
        static let iconColumn: CGFloat = 16
        /// カレンダーの色の丸。
        static let swatch: CGFloat = 10
        /// マス目に重ねる案内とエラーの幅。
        static let statusWidth: CGFloat = 380
    }

    /// アイコンの大きさ。
    enum Icon {
        static let control = Font.system(size: 13, weight: .medium)
        static let row = Font.system(size: 12)
        static let empty = Font.system(size: 28, weight: .light)
    }

    // MARK: 色

    enum Ink {
        static let primary = ThemeColor(.primary)
        /// 補助の情報と、終わった予定の文字。面と背景のどちらに対しても 4.5:1 以上である。
        static let secondary = ThemeColor(light: (0, 0.60), dark: (1, 0.62), highLight: (0, 0.82), highDark: (1, 0.88))
        /// 日曜の数字。標準の赤より落ち着いた色にして、今日と選択日より目立たせない。
        static let sunday = ThemeColor(light: 0xB5372E, dark: 0xFF9B92, highLight: 0x8E1F18, highDark: 0xFFC2BC)
        static let saturday = ThemeColor(light: 0x2A62AE, dark: 0x8DBBFF, highLight: 0x17427E, highDark: 0xBBD7FF)
        static let error = sunday
        /// 「今日」や開いているボタンの、アクセント色の文字とアイコン。小さい文字でも読めるよう、アクセント色を背景から離した明るさにする。
        static let accent = ThemeColor(light: Color.accentColor.mix(with: .black, by: 0.25), dark: Color.accentColor.mix(with: .white, by: 0.35))
        /// 参加者の出欠と、エラーのアイコンの色。
        static let accepted = ThemeColor(.green)
        static let warning = ThemeColor(.orange)
        static let declined = ThemeColor(.red)
        /// 塗りつぶしたアクセント色の上の文字。
        static let onAccent = ThemeColor(Color(nsColor: .alternateSelectedControlTextColor))
        /// 表示月の外の日の数字の不透明度。
        static let outsideMonthOpacity: Double = 0.4
    }

    enum Fill {
        static let clear = ThemeColor(.clear)
        /// 予定一覧、マス目、日の欄、詳細を載せる面。
        static let card = ThemeColor(light: (1, 0.72), dark: (1, 0.06), highLight: (1, 1), highDark: (0, 0.45))
        /// マス目に重ねる案内とエラーの、下が透けない面。
        static let opaque = ThemeColor(Color(nsColor: .windowBackgroundColor))
        /// 面の縁の線。
        static let cardBorder = ThemeColor(light: (0, 0.07), dark: (1, 0.08), highLight: (0, 0.55), highDark: (1, 0.60))
        /// 表示月の外のマスに重ねる覆い。
        static let veil = ThemeColor(light: (0.91, 0.62), dark: (0.17, 0.66), highLight: (0.88, 0.50), highDark: (0.22, 0.60))
        /// マス目と時間軸の罫線。
        static let grid = ThemeColor(light: (0, 0.08), dark: (1, 0.09), highLight: (0, 0.40), highDark: (1, 0.45))
        /// 操作のボタン、切り替えの溝、出欠のボタンの面。
        static let control = ThemeColor(light: (0, 0.06), dark: (1, 0.10), highLight: (0, 0.10), highDark: (1, 0.18))
        static let hover = ThemeColor(light: (0, 0.06), dark: (1, 0.08), highLight: (0, 0.14), highDark: (1, 0.20))
        static let pressed = ThemeColor(light: (0, 0.12), dark: (1, 0.15), highLight: (0, 0.24), highDark: (1, 0.32))
        /// 切り替えの、選んでいる側の面。
        static let thumb = ThemeColor(light: (1, 1), dark: (1, 0.22), highLight: (1, 1), highDark: (1, 0.40))
        /// 「コントラストを上げる」がオンのときだけ見える、部品の縁の線。
        static let controlBorder = ThemeColor(light: (0, 0), dark: (1, 0), highLight: (0, 0.55), highDark: (1, 0.60))
        static let accent = ThemeColor(.accentColor)
        /// 選択日と、開いているボタンの面。
        static let selection = accent.opacity(0.16)
        /// 現在時刻の線。
        static let now = ThemeColor(Color(nsColor: .systemRed))
        /// 無効の部品の不透明度。
        static let disabledOpacity: Double = 0.45
    }

    // MARK: 影

    /// 影の色とぼかし。値は不透明度で決め、ライトとダークで同じにする。
    struct Shadow {
        let opacity: Double
        let radius: CGFloat
        let y: CGFloat

        /// マス目に重ねる案内とエラー。
        static let floating = Shadow(opacity: 0.18, radius: 16, y: 6)
        /// 切り替えの、選んでいる側の面。
        static let thumb = Shadow(opacity: 0.12, radius: 1, y: 0.5)
        static let none = Shadow(opacity: 0, radius: 0, y: 0)
    }

    // MARK: 動き

    enum Motion {
        /// ホバーと押下の面の変化。
        static let hover = Animation.easeOut(duration: 0.12)
        /// 詳細と一覧の開閉。
        static func disclosure(reduceMotion: Bool) -> Animation {
            reduceMotion ? fade : .snappy(duration: 0.25)
        }
        /// 位置を動かさない、不透明度だけの切り替え。
        static let fade = Animation.easeInOut(duration: 0.15)
        /// 詳細と一覧の出入り。視差効果を減らす設定では、移動せずにフェードにする。
        static func disclosureTransition(reduceMotion: Bool) -> AnyTransition {
            reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity)
        }
        /// マス目の、月の移動のスクロール。
        static let gridScroll = Animation.snappy(duration: 0.3)
    }
}

extension View {
    /// 影を付ける。
    func shadow(_ shadow: Theme.Shadow) -> some View {
        self.shadow(color: .black.opacity(shadow.opacity), radius: shadow.radius, y: shadow.y)
    }

    /// 面に載せる。角丸の面、縁の線を付け、はみ出した内容を角丸で切る。
    func card() -> some View {
        background(Theme.Fill.card)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .strokeBorder(Theme.Fill.cardBorder, lineWidth: Theme.Line.hairline)
                    .allowsHitTesting(false)
            }
    }
}

/// 外観ごとの値を持つ色。描くときの環境の、ライトとダーク、「コントラストを上げる」から値を選ぶ。
///
/// 動的な `NSColor` は、SwiftUI の環境のコントラストを受け取らないので使わない。`Canvas` と `ImageRenderer` でも、`View` と同じ値になる。
struct ThemeColor: ShapeStyle, Hashable {
    /// システムの色から決める色か、外観ごとの sRGB の値。
    private enum Source: Hashable {
        case color(light: Color, dark: Color)
        case adaptive(light: Value, dark: Value, highLight: Value, highDark: Value)
    }

    struct Value: Hashable {
        let red, green, blue, alpha: Double
    }

    private let source: Source
    private var opacityFactor = 1.0

    init(_ color: Color) {
        source = .color(light: color, dark: color)
    }

    init(light: Color, dark: Color) {
        source = .color(light: light, dark: dark)
    }

    /// 白黒の明るさと不透明度の組で決める。
    init(
        light: (white: Double, alpha: Double), dark: (white: Double, alpha: Double),
        highLight: (white: Double, alpha: Double), highDark: (white: Double, alpha: Double)
    ) {
        func value(_ gray: (white: Double, alpha: Double)) -> Value {
            Value(red: gray.white, green: gray.white, blue: gray.white, alpha: gray.alpha)
        }
        source = .adaptive(light: value(light), dark: value(dark), highLight: value(highLight), highDark: value(highDark))
    }

    /// `0xRRGGBB` の sRGB で決める。
    init(light: UInt32, dark: UInt32, highLight: UInt32, highDark: UInt32) {
        func value(_ hex: UInt32) -> Value {
            Value(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, alpha: 1)
        }
        source = .adaptive(light: value(light), dark: value(dark), highLight: value(highLight), highDark: value(highDark))
    }

    func opacity(_ factor: Double) -> ThemeColor {
        var copy = self
        copy.opacityFactor *= factor
        return copy
    }

    /// `colorScheme` と `contrast` で使う、`opacity(_:)` を掛けた値。システムの色で決めた色は `nil`。
    func value(_ colorScheme: ColorScheme, _ contrast: ColorSchemeContrast) -> Value? {
        guard case .adaptive(let light, let dark, let highLight, let highDark) = source else { return nil }
        let value = switch (colorScheme == .dark, contrast == .increased) {
        case (false, false): light
        case (true, false): dark
        case (false, true): highLight
        case (true, true): highDark
        }
        return Value(red: value.red, green: value.green, blue: value.blue, alpha: value.alpha * opacityFactor)
    }

    func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        if let value = value(environment.colorScheme, environment.colorSchemeContrast) {
            return Color(.sRGB, red: value.red, green: value.green, blue: value.blue, opacity: value.alpha).resolve(in: environment)
        }
        guard case .color(let light, let dark) = source else { return Color.clear.resolve(in: environment) }
        var resolved = (environment.colorScheme == .dark ? dark : light).resolve(in: environment)
        resolved.opacity *= Float(opacityFactor)
        return resolved
    }
}
