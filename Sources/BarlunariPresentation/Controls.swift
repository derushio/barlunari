import SwiftUI

// ポップオーバーと詳細で使う、共通の部品。ホバー、押下、無効の見た目と、フォーカスの枠の形は `ControlSurface` が 1 か所で決める。

extension EnvironmentValues {
    /// 共通の部品を、ホバー中の見た目で描くか。画面に出さないウインドウにはホバーのイベントが届かないので、スナップショットが使う。
    @Entry package var showsHoverState = false
}

/// 押せる部品の面。通常、ホバー、押下、無効の見た目を決める。フォーカスの枠はシステムが描き、ここでは面と同じ角丸の形を渡す。
struct ControlSurface: ViewModifier {
    /// 通常の面。
    var rest: ThemeColor = Theme.Fill.clear
    var cornerRadius: CGFloat = Theme.Radius.control
    /// 「コントラストを上げる」がオンのときに、面の縁に線を引くか。
    var hasContrastBorder = true
    let isPressed: Bool

    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.showsHoverState) private var showsHoverState

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let isHovered = isEnabled && (isHovering || showsHoverState)
        content
            .background {
                // 見えない面は作らない。予定の一覧は、スクロールの 1 フレームで何行も作る。
                if rest != Theme.Fill.clear {
                    shape.fill(rest).strokeBorder(Theme.Fill.controlBorder, lineWidth: hasContrastBorder ? Theme.Line.hairline : 0)
                }
                if isPressed || isHovered {
                    shape.fill(isPressed ? Theme.Fill.pressed : Theme.Fill.hover)
                }
            }
            .opacity(isEnabled ? 1 : Theme.Fill.disabledOpacity)
            .contentShape([.interaction, .focusEffect], shape)
            .onHover { isHovering = $0 }
            .animation(Theme.Motion.hover, value: [isHovered, isPressed])
    }
}

/// 見出しとフッターのボタン。通常は面を持たず、ホバーで面が出る。`isActive` は、押した先が開いている間の見た目。
struct ToolbarButtonStyle: ButtonStyle {
    var isActive = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Icon.control)
            .foregroundStyle(isActive ? Theme.Ink.accent : Theme.Ink.secondary)
            .padding(.horizontal, Theme.Space.s)
            .frame(minWidth: Theme.Size.control, minHeight: Theme.Size.control)
            .modifier(ControlSurface(rest: isActive ? Theme.Fill.selection : Theme.Fill.clear, isPressed: configuration.isPressed))
    }
}

/// 操作のボタン。`isProminent` は、その画面でいちばん使う操作（会議への参加、アクセスの許可）だけに付ける。
struct ActionButtonStyle: ButtonStyle {
    var isProminent = false
    var height: CGFloat = Theme.Size.rowAction
    /// 幅いっぱいに広げるか。
    var fillsWidth = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Text.control)
            .foregroundStyle(isProminent ? Theme.Ink.onAccent : Theme.Ink.primary)
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.button)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: height)
            .modifier(ControlSurface(rest: isProminent ? Theme.Fill.accent : Theme.Fill.control, isPressed: configuration.isPressed))
    }
}

/// 終わった予定の行に付ける、面を持たない操作のボタン。
struct QuietActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Text.control)
            .foregroundStyle(Theme.Ink.secondary)
            .padding(.horizontal, Theme.Space.button)
            .frame(minHeight: Theme.Size.rowAction)
            .modifier(ControlSurface(isPressed: configuration.isPressed))
    }
}

/// 予定の行。中身の文字は、押しても薄くしない。
///
/// 行の色の面は `fill` で渡す。ラベルの側で塗ると、ホバーと押下の面を隠す。
struct RowButtonStyle: ButtonStyle {
    var fill: ThemeColor = Theme.Fill.clear

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(ControlSurface(rest: fill, hasContrastBorder: false, isPressed: configuration.isPressed))
    }
}

/// 詳細と一覧を閉じるボタン。
struct CloseButton: View {
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { Image(systemName: "xmark") }
            .buttonStyle(ToolbarButtonStyle())
            .help("閉じる")
            .accessibilityLabel(accessibilityLabel)
    }
}

/// 読み込み中の小さい表示。見出しの高さを変えない。
struct LoadingIndicator: View {
    var body: some View {
        ProgressView().controlSize(.small).scaleEffect(0.75).frame(width: 16, height: 16)
    }
}

/// 案内とエラーの表示。文と操作を中央に並べる。
struct StatusMessage<Actions: View>: View {
    let text: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: Theme.Space.l) {
            Text(text)
                .font(Theme.Text.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
            actions
        }
        .padding(Theme.Space.xl)
    }
}
