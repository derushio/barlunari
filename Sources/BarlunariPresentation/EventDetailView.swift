import SwiftUI
import BarlunariDomain

/// 詳細の出欠の回答欄から呼ぶ操作。View に ViewModel を持たせず、押されたときの処理だけを渡す。
struct EventDetailActions {
    var respond: (AttendanceResponse) -> Void = { _ in }
    var openInCalendar: () -> Void = {}
    var setIncludedInCountdown: (Bool) -> Void = { _ in }

    @MainActor
    init(_ viewModel: CalendarPopoverViewModel) {
        respond = { response in Task { await viewModel.respond(response) } }
        setIncludedInCountdown = { included in Task { await viewModel.setIncludedInCountdown(included) } }
        openInCalendar = { Task { await viewModel.openDetailInCalendarApp() } }
    }

    init() {}
}

/// 予定の詳細。予定一覧か日の欄と入れ替えて出すか、月表示の詳細の列に出す。内容が領域より長ければスクロールする。
///
/// 上から、タイトルと日時、会議への参加と出欠の回答、場所などの情報、参加者、メモ、残り時間の設定の順に並べる。
/// 次の予定と進行中の予定は「参加」を先に、ほかの予定は出欠を先に出す。順序は出欠に左右されないので、回答しても押したボタンは動かない。
/// アクセント色で塗るのは、次の予定と進行中の予定の「参加」だけにする。未回答の予定では塗らず、出欠のボタンの文字をアクセント色にして先に目に入れる。
/// リンクと「参加」ボタンは環境の `openURL` で開く。`CalendarPopoverView` が `openURL` を ViewModel に向ける。
struct EventDetailView: View {
    let detail: EventDetailState
    let onBack: () -> Void
    var actions = EventDetailActions()
    /// 戻るボタンの文。コンパクト表示は予定一覧へ、月表示は元の画面へ戻る。
    var backTitle = "予定一覧"
    var backAccessibilityLabel = "予定一覧に戻る"
    /// 戻るボタンの代わりに、右上に閉じるボタン（xmark）を出す。月表示の詳細の列で使い、`backAccessibilityLabel` がボタンのラベルになる。
    var showsCloseButton = false
    /// 面の縁と内容の間の余白。
    var inset: CGFloat = Theme.Space.l

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !showsCloseButton {
                Button(action: onBack) {
                    HStack(spacing: Theme.Space.xs) {
                        Image(systemName: "chevron.left")
                        Text(backTitle).font(Theme.Text.control)
                    }
                }
                .buttonStyle(ToolbarButtonStyle())
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(backAccessibilityLabel)
                // ボタンの内側の余白の分だけ左へ出し、文字の左端を内容とそろえる。
                .padding(.leading, inset - Theme.Space.s)
                .padding(.vertical, Theme.Space.s)
            }
            // スクロールバーが内容に重ならず、内容が面の下端まで見えるよう、余白はスクロールする内容の側に付ける。
            ScrollView {
                content.padding([.horizontal, .bottom], inset).padding(.top, showsCloseButton ? inset : Theme.Space.xxs)
            }
        }
        .overlay(alignment: .topTrailing) {
            if showsCloseButton {
                CloseButton(accessibilityLabel: backAccessibilityLabel, action: onBack)
                    .keyboardShortcut(.cancelAction)
                    .padding([.top, .trailing], inset - Theme.Space.xs)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onExitCommand(perform: onBack)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            heading
            if detail.emphasis != .none { joinButton }
            if let rsvp = detail.rsvp { rsvpSection(rsvp) }
            if detail.emphasis == .none { joinButton }
            if hasInformation { information }
            if !detail.participants.isEmpty { participants }
            if let notes = detail.notes {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    sectionTitle("メモ")
                    Text(notes)
                        .font(Theme.Text.body)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Rectangle().fill(Theme.Fill.grid).frame(height: Theme.Line.hairline)
            countdownSection
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var joinButton: some View {
        if let meetingURL = detail.meetingURL {
            let isProminent = detail.emphasis != .none && detail.rsvp?.current != .needsAction
            Button { openURL(meetingURL) } label: {
                Label("参加", systemImage: "video.fill")
            }
            .buttonStyle(ActionButtonStyle(isProminent: isProminent, height: Theme.Size.action, fillsWidth: true))
        }
    }

    /// タイトルと日時。閉じるボタンがあるときは、その分だけ右を空ける。
    private var heading: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            RoundedRectangle(cornerRadius: Theme.Radius.bar)
                .fill(detail.color.paletteRoles(colorScheme).accentColor)
                .frame(width: Theme.Line.bar)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(detail.title)
                    .font(Theme.Text.title)
                    .strikethrough(detail.isDeclined)
                Text(detail.dateText)
                    .font(Theme.Text.body)
                    .monospacedDigit()
                    .foregroundStyle(Theme.Ink.secondary)
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.trailing, showsCloseButton ? Theme.Size.control : 0)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var hasInformation: Bool {
        detail.location != nil || detail.calendarText != nil || detail.detailURL != nil || (detail.rsvp == nil && detail.attendanceText != nil)
    }

    private var information: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if let location = detail.location {
                infoRow("mappin.and.ellipse") { Text(location).textSelection(.enabled) }
            }
            if let calendarText = detail.calendarText {
                infoRow("calendar") { Text(calendarText).textSelection(.enabled) }
            }
            if detail.rsvp == nil, let attendanceText = detail.attendanceText {
                infoRow("person.crop.circle.badge.checkmark") { Text("出欠: \(attendanceText)") }
            }
            if let detailURL = detail.detailURL {
                infoRow("link") {
                    Link(destination: detailURL) {
                        Text(detailURL.absoluteString)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                }
            }
        }
    }

    /// メニューバーの残り時間に含めるかのチェックボックス。選択の結果がチェックの状態だけで分からない予定では、理由を下に出す。
    /// 終日の予定は常に含めないので、チェックボックスを出さずに理由だけを出す。
    private var countdownSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            if detail.canBeCountdownTarget {
                Toggle(isOn: Binding(get: { detail.includedInCountdown }, set: { actions.setIncludedInCountdown($0) })) {
                    Text("メニューバーの残り時間に含める").font(Theme.Text.body)
                }
                .toggleStyle(.checkbox)
                if detail.isDeclined { countdownNote("辞退した予定は残り時間に含めません") }
                if detail.isCalendarExcludedFromCountdown {
                    // チェックがオンの予定は、カレンダーの設定よりタイトルごとの選択が優先されて数えている。
                    countdownNote(
                        detail.includedInCountdown
                            ? "このカレンダーは含めない設定ですが、このタイトルは含めます"
                            : "このカレンダーは残り時間に含めない設定です"
                    )
                }
            } else {
                countdownNote("終日の予定は残り時間に含めません")
            }
        }
    }

    private func countdownNote(_ text: String) -> some View {
        Text(text)
            .font(Theme.Text.meta)
            .foregroundStyle(Theme.Ink.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 出欠の回答欄。現在の出欠のボタンは、塗りの記号、枠、太い文字で区別し、色が見えなくても分かるようにする。
    private func rsvpSection(_ rsvp: EventRSVPState) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: Theme.Space.s) {
                sectionTitle(rsvp.current == .needsAction ? "出欠（未回答）" : "出欠")
                if rsvp.isResponding { LoadingIndicator().frame(height: 0) }
            }
            HStack(spacing: Theme.Space.s) {
                ForEach(AttendanceResponse.allCases, id: \.self) { response in
                    rsvpButton(response, isSelected: rsvp.current == response.attendance, awaitsResponse: rsvp.current == .needsAction)
                }
            }
            .disabled(rsvp.isResponding)
            if let message = rsvp.errorMessage {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.Ink.warning)
                        .accessibilityHidden(true)
                    Text(message).fixedSize(horizontal: false, vertical: true)
                }
                .font(Theme.Text.meta)
                Button(action: actions.openInCalendar) {
                    Label("カレンダーで開く", systemImage: "calendar")
                }
                .buttonStyle(ActionButtonStyle())
            }
        }
    }

    private func rsvpButton(_ response: AttendanceResponse, isSelected: Bool, awaitsResponse: Bool) -> some View {
        Button { actions.respond(response) } label: {
            HStack(spacing: Theme.Space.xs) {
                Image(systemName: response.symbol(isSelected: isSelected))
                    .foregroundStyle(isSelected || awaitsResponse ? Theme.Ink.accent : Theme.Ink.secondary)
                Text(response.title)
                    .foregroundStyle(awaitsResponse ? Theme.Ink.accent : Theme.Ink.primary)
            }
        }
        .buttonStyle(RSVPButtonStyle(isSelected: isSelected, isStrong: isSelected || awaitsResponse))
        .accessibilityLabel(response.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var participants: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            sectionTitle("参加者 \(detail.participants.count)人")
            ForEach(detail.participants) { participant in
                ParticipantRowView(state: participant)
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text).font(Theme.Text.metaStrong).foregroundStyle(Theme.Ink.secondary)
    }

    private func infoRow<Content: View>(_ systemImage: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: systemImage)
                .foregroundStyle(Theme.Ink.secondary)
                .frame(width: Theme.Size.iconColumn)
                .accessibilityHidden(true)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(Theme.Text.body)
    }
}

struct ParticipantRowView: View {
    let state: ParticipantRowState

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
            Image(systemName: symbol)
                .font(Theme.Icon.row)
                .foregroundStyle(symbolColor)
                .frame(width: Theme.Size.iconColumn)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Theme.Space.xs) {
                    Text(state.displayName).font(Theme.Text.body).lineLimit(1).truncationMode(.middle)
                    if state.isOrganizer { badge("主催者") }
                    if state.isCurrentUser { badge("自分") }
                }
                if let emailAddress = state.emailAddress {
                    Text(emailAddress).font(Theme.Text.micro).foregroundStyle(Theme.Ink.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: Theme.Space.xs)
            if let text = state.attendanceText {
                Text(text).font(Theme.Text.meta).foregroundStyle(Theme.Ink.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.accessibilityLabel)
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(Theme.Text.micro)
            .foregroundStyle(Theme.Ink.secondary)
            .padding(.horizontal, Theme.Space.xs)
            .background(Theme.Fill.control, in: RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
            .fixedSize()
    }

    private var symbol: String {
        switch state.attendance {
        case .accepted: "checkmark.circle.fill"
        case .tentative: "questionmark.circle.fill"
        case .declined: "xmark.circle.fill"
        case .needsAction: "circle.dashed"
        case .notApplicable: "person.circle"
        }
    }

    private var symbolColor: ThemeColor {
        switch state.attendance {
        case .accepted: Theme.Ink.accepted
        case .tentative: Theme.Ink.warning
        case .declined: Theme.Ink.declined
        case .needsAction, .notApplicable: Theme.Ink.secondary
        }
    }
}

/// 出欠の回答ボタン。選んでいるボタンは、アクセント色の薄い面と枠、太い文字で区別する。塗りつぶしは「参加」だけに使う。
private struct RSVPButtonStyle: ButtonStyle {
    let isSelected: Bool
    /// 太い文字にするか。
    let isStrong: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(isStrong ? Theme.Text.controlStrong : Theme.Text.control)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.control)
            .modifier(ControlSurface(rest: isSelected ? Theme.Fill.selection : Theme.Fill.control, isPressed: configuration.isPressed))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: Theme.Line.hairline)
                }
            }
    }
}
