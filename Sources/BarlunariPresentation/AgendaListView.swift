import BarlunariDomain
import SwiftUI

/// 連続した日の予定一覧。日ごとの見出しを付ける。
///
/// 日は、一覧の最初の日から数えた番号（`0..<dayCount`）で表す。番号が日ごとのセクションの ID で、プログラムからのスクロールに使う。
/// セクションの View `AgendaSectionView` が、自分の日の表示内容だけを ViewModel から読む。全日分の表示内容は作らない。
/// 各セクションの上端は、スクロールに依存しない内容の座標空間 `coordinateSpaceName` で測り、いま作られているセクションの分をまとめて `onSectionTopsChange` に渡す。
/// 渡す上端は、直前のセクションとの間の余白を含める。上端が余白にかかったとき、見出しが見えている次の日を一番上の日にするため。
/// セクションは `LazyVStack` が必要になったときに作るので、渡す上端は作られているセクションだけである。作られなくなったセクションの古い上端は残らない。
struct AgendaListView: View {
    /// 内容の座標空間の名前。原点は一覧の左上で、スクロールしても動かない。
    nonisolated static let coordinateSpaceName = "agendaContent"
    /// 日ごとのセクションの間の余白。
    nonisolated static let sectionSpacing: CGFloat = Theme.Space.xxs

    let viewModel: CalendarPopoverViewModel
    let dayCount: Int
    /// 測ったセクションの上端を渡す先。引数を参照にして、親の body が再評価されても、この View の body を再評価させない。
    let geometry: AgendaScrollGeometry

    var body: some View {
        // 表示に近いセクションだけを作る。全日分を作ると、スクロールのたびのレイアウトと測定が日数に比例して増える。
        // 作る前のセクションの高さは推定なので、番号を指定したスクロールは `AgendaScrollView` が位置を測って合わせ直す。
        LazyVStack(alignment: .leading, spacing: Self.sectionSpacing) {
            ForEach(0..<dayCount, id: \.self) { index in
                AgendaSectionView(viewModel: viewModel, index: index)
            }
        }
        .coordinateSpace(.named(Self.coordinateSpaceName))
        .onPreferenceChange(AgendaSectionTopsKey.self) { geometry.replace($0) }
        .scrollTargetLayout()
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Space.xs)
    }
}

/// 1 日分のセクション。自分の日の表示内容だけを ViewModel から読む。
private struct AgendaSectionView: View {
    let viewModel: CalendarPopoverViewModel
    let index: Int

    var body: some View {
        if let section = viewModel.agendaSection(at: index) {
            Group {
                if section.changesWithTime {
                    // 次の予定、進行中、終わった予定は時刻で変わるので、今日と明日だけ 1 分ごとに読み直す。
                    TimelineView(.everyMinute) { _ in
                        AgendaSectionContent(viewModel: viewModel, section: viewModel.agendaSection(at: index) ?? section)
                    }
                } else {
                    AgendaSectionContent(viewModel: viewModel, section: section)
                }
            }
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: AgendaSectionTopsKey.self,
                        value: [index: proxy.frame(in: .named(AgendaListView.coordinateSpaceName)).minY - AgendaListView.sectionSpacing]
                    )
                }
            }
        }
    }
}

/// 日の見出しと、予定の行。
private struct AgendaSectionContent: View {
    let viewModel: CalendarPopoverViewModel
    let section: AgendaSectionState

    var body: some View {
        // 予定のある日の行を 1 フレームでまとめて作ると、スクロールの 1 フレームの CPU 時間が上限を超えるので、見える行から作る。
        // 空の日は、見える分から作る仕組みの費用のほうが大きいので、まとめて作る。
        if !section.rows.isEmpty {
            LazyVStack(alignment: .leading, spacing: Theme.Space.xxs) { content }
        } else {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var content: some View {
        header
        if !section.isLoaded {
            note("読み込み中…")
        } else if section.rows.isEmpty {
            note("予定はありません")
        } else {
            ForEach(section.rows) { row in
                AgendaRowView(
                    state: row,
                    onOpenMeeting: { viewModel.openMeeting(of: row) },
                    onShowDetail: { viewModel.showDetail(of: row) }
                )
            }
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Space.s) {
            Text(section.title).font(Theme.Text.metaStrong)
                .foregroundStyle(section.relativeLabel == nil ? Theme.Ink.secondary : Theme.Ink.primary)
            if let label = section.relativeLabel {
                Text(label).font(Theme.Text.metaStrong).foregroundStyle(Theme.Ink.accent)
            }
        }
        .padding(.horizontal, AgendaRowView.horizontalInset)
        // 見出しが面の一番上に来たときに、面の縁に付かないようにする。
        .padding(.top, Theme.Space.m)
        .padding(.bottom, Theme.Space.xxs)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(Theme.Text.body).foregroundStyle(Theme.Ink.secondary)
            .padding(.horizontal, AgendaRowView.horizontalInset)
            .padding(.bottom, Theme.Space.xs)
    }
}

/// 予定の行。タイトルを先に、時刻と状態と場所を 2 行目に出す。
///
/// 次の予定と進行中の予定だけが、カレンダーの色の面と太字と、アクセント色の「参加」を持つ。終わった予定と辞退した予定は、文字を弱くする。
struct AgendaRowView: View {
    /// 行の内側の左右の余白。見出しも同じ幅だけ内側に入れて、左端をそろえる。
    static let horizontalInset: CGFloat = Theme.Space.m
    /// 「参加」のために、行の右側に空けておく幅。
    private static let joinReserve: CGFloat = 60

    let state: AgendaRowState
    let onOpenMeeting: () -> Void
    let onShowDetail: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let roles = state.color.paletteRoles(colorScheme)
        let isQuiet = state.isPast || state.attendance == .declined
        let isEmphasized = state.emphasis != .none
        let verticalInset = isEmphasized ? Theme.Space.m : Theme.Space.xs
        Button(action: onShowDetail) {
            HStack(spacing: Theme.Space.m) {
                RoundedRectangle(cornerRadius: Theme.Radius.bar)
                    .fill(roles.accentColor)
                    .opacity(isQuiet ? CalendarPalette.pastOpacity : 1)
                    .frame(width: Theme.Line.bar)
                VStack(alignment: .leading, spacing: 1) {
                    Text(state.title)
                        .font(isQuiet ? Theme.Text.eventQuiet : isEmphasized ? Theme.Text.eventStrong : Theme.Text.event)
                        .foregroundStyle(isQuiet ? Theme.Ink.secondary : Theme.Ink.primary)
                        .strikethrough(state.attendance == .declined)
                        .lineLimit(2)
                    metaLine
                        .font(Theme.Text.meta)
                        .foregroundStyle(Theme.Ink.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(EdgeInsets(
                top: verticalInset, leading: Self.horizontalInset, bottom: verticalInset,
                trailing: Self.horizontalInset + (state.hasMeetingURL ? Self.joinReserve : 0)
            ))
            .overlay {
                if state.attendance == .needsResponse {
                    RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                        .strokeBorder(roles.accentColor, style: StrokeStyle(lineWidth: Theme.Line.hairline, dash: Theme.Line.dash))
                }
            }
        }
        .buttonStyle(RowButtonStyle(fill: isEmphasized ? ThemeColor(roles.tintColor) : Theme.Fill.clear))
        .pointerStyle(.link)
        .accessibilityLabel(state.accessibilityLabel)
        .accessibilityHint("予定の詳細を開きます")
        .overlay(alignment: .trailing) {
            if state.hasMeetingURL { joinButton(isQuiet: isQuiet, isEmphasized: isEmphasized).padding(.trailing, Self.horizontalInset) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// 時刻、状態の語、残り時間の印、場所。1 つの `Text` にまとめ、一覧のスクロールで作る View を増やさない。
    private var metaLine: Text {
        var line = Text(state.timeText).monospacedDigit()
        if let label = state.emphasis.label ?? state.attendance.label {
            let status = Text(label).font(Theme.Text.metaStrong)
                .foregroundStyle(state.emphasis == .none ? Theme.Ink.secondary : Theme.Ink.primary)
            line = Text("\(line)  \(status)")
        }
        if let symbol = state.countdownMark.symbolName {
            let mark = Text(Image(systemName: symbol).symbolRenderingMode(.multicolor)).font(Theme.Icon.row)
            line = Text("\(line)  \(mark)")
        }
        if let location = state.location {
            line = Text("\(line)  \(location)")
        }
        return line
    }

    @ViewBuilder
    private func joinButton(isQuiet: Bool, isEmphasized: Bool) -> some View {
        if isQuiet {
            Button("参加", action: onOpenMeeting).buttonStyle(QuietActionButtonStyle())
        } else {
            Button("参加", action: onOpenMeeting).buttonStyle(ActionButtonStyle(isProminent: isEmphasized))
        }
    }
}

/// いま作られているセクションの上端。日の番号をキーに持つ。
private struct AgendaSectionTopsKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]

    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue()) { _, new in new }
    }
}
