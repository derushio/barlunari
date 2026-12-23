import BarlunariDomain
import Synchronization
import SwiftUI

/// 月表示の日の欄。日の見出しと、選択日の 1 日のスケジュールの面。2 列のときは、予定の詳細と表示するカレンダーの一覧も、面の中でスケジュールと入れ替えて出す。
/// 読む値は、2 列のときの `eventDetail` と `isCalendarFilterOpen` だけ（3 列では何も読まない）。
///
/// 3 列（`showsDetail == false`）では、詳細と一覧は詳細の列（`MonthDetailColumn`）に出すので、日の欄は常にスケジュールだけを出す。
/// 2 列では、詳細と一覧を出している間もスケジュールを階層に残し、見えなくして操作とアクセシビリティから外す。
/// 詳細から戻ったときに、利用者が動かした時間軸のスクロール位置を保つため。
/// リンクと「参加」ボタンは、コンパクト表示と同じく ViewModel 経由で開く。
struct MonthDayPane: View {
    let viewModel: CalendarPopoverViewModel
    /// 詳細と一覧を、この欄でスケジュールと入れ替えて出すか。2 列のとき true。
    let showsDetail: Bool
    /// 面の高さ。
    let cardHeight: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: MonthPopoverSizing.sectionSpacing) {
            DayPaneHeader(viewModel: viewModel)
                .frame(height: MonthPopoverSizing.headerHeight)
            ZStack(alignment: .top) {
                if showsDetail {
                    coveredContent
                } else {
                    DayScheduleView(viewModel: viewModel)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: cardHeight, alignment: .top)
            .card()
        }
        .openingURLsThrough(viewModel)
    }

    @ViewBuilder
    private var coveredContent: some View {
        let detail = viewModel.eventDetail
        let isFilterOpen = viewModel.isCalendarFilterOpen
        let isCovered = detail != nil || isFilterOpen
        ZStack(alignment: .top) {
            DayScheduleView(viewModel: viewModel)
                .opacity(isCovered ? 0 : 1)
                .allowsHitTesting(!isCovered)
                .accessibilityHidden(isCovered)
            if let detail {
                // 次の予定と進行中は時刻で変わるので、1 分ごとに読み直す。
                TimelineView(.everyMinute) { _ in
                    EventDetailView(
                        detail: viewModel.eventDetail ?? detail, onBack: viewModel.closeDetail, actions: .init(viewModel),
                        backTitle: "スケジュール", backAccessibilityLabel: "スケジュールに戻る"
                    )
                }
                .transition(Theme.Motion.disclosureTransition(reduceMotion: reduceMotion))
            } else if isFilterOpen {
                CalendarFilterView(viewModel: viewModel)
                    .padding(Theme.Space.l)
                    .transition(Theme.Motion.disclosureTransition(reduceMotion: reduceMotion))
            }
        }
        .animation(Theme.Motion.disclosure(reduceMotion: reduceMotion), value: isCovered)
    }
}

/// 日の欄の見出し。読む値は `selectedDayHeader`。
private struct DayPaneHeader: View {
    let viewModel: CalendarPopoverViewModel

    var body: some View {
        let header = viewModel.selectedDayHeader
        HStack(spacing: Theme.Space.s) {
            Text(header.title).font(Theme.Text.title)
            if let label = header.relativeLabel {
                Text(label).font(Theme.Text.heading).foregroundStyle(Theme.Ink.accent)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, Theme.Space.s)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// 月表示の予定の詳細の列（3 列のとき）。予定の詳細、表示するカレンダーの一覧、予定を選んでいないときの空の状態のうち 1 つを出す。
/// 読む値は `eventDetail` と `isCalendarFilterOpen`。
///
/// 列は常に置く。日の欄のスケジュールは、詳細や一覧を出している間も動かさない。
/// 詳細は閉じるボタンと Esc で閉じて、空の状態に戻る。
struct MonthDetailColumn: View {
    let viewModel: CalendarPopoverViewModel

    var body: some View {
        let detail = viewModel.eventDetail
        let isFilterOpen = viewModel.isCalendarFilterOpen
        ZStack(alignment: .top) {
            if let detail {
                TimelineView(.everyMinute) { _ in
                    EventDetailView(
                        detail: viewModel.eventDetail ?? detail, onBack: viewModel.closeDetail, actions: .init(viewModel),
                        backTitle: "", backAccessibilityLabel: "詳細を閉じる", showsCloseButton: true, inset: Theme.Space.xl
                    )
                }
                .transition(.opacity)
            } else if isFilterOpen {
                CalendarFilterView(viewModel: viewModel)
                    .padding(Theme.Space.xl)
                    .transition(.opacity)
            } else {
                VStack(spacing: Theme.Space.m) {
                    Image(systemName: "calendar").font(Theme.Icon.empty).accessibilityHidden(true)
                    Text("予定が選択されていません").font(Theme.Text.body)
                }
                .foregroundStyle(Theme.Ink.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // 広い列の中で内容が端から端まで動かないよう、視差効果の設定によらずフェードにする。
        .animation(Theme.Motion.fade, value: detail != nil || isFilterOpen)
        .openingURLsThrough(viewModel)
    }
}

extension View {
    /// リンクと「参加」ボタンを、ViewModel 経由で開く。
    fileprivate func openingURLsThrough(_ viewModel: CalendarPopoverViewModel) -> some View {
        environment(\.openURL, OpenURLAction { url in
            viewModel.open(url)
            return .handled
        })
    }
}

/// 時間軸の寸法。
enum DayTimelineMetrics {
    /// 1 時間あたりの高さ。
    static let hourHeight: CGFloat = 48
    /// 時刻の目盛りの幅。
    static let labelWidth: CGFloat = 36
    /// 目盛りとブロックの間隔。
    static let labelGap: CGFloat = 6
    /// 時間軸の上下の余白。0:00 の目盛りが切れないようにする。
    static let verticalInset: CGFloat = Theme.Space.l
    /// ブロックの間隔。
    static let blockGap: CGFloat = 1
    /// ブロックを置く領域の幅。
    static let eventAreaWidth: CGFloat = MonthPopoverSizing.dayPaneWidth - 2 * paneInset - labelWidth - labelGap
    /// 面の左右の余白。
    static let paneInset: CGFloat = Theme.Space.l
    /// 1 分あたりの高さ。
    static var pointsPerMinute: CGFloat { hourHeight / 60 }
    /// 時間軸全体の高さ。
    static var totalHeight: CGFloat { hourHeight * 24 }
    /// スクロール位置を揃える単位の数（30 分ごと）。
    static var slotCount: Int { 24 * 60 / DayScheduleScroll.slotMinutes }
    static var slotHeight: CGFloat { CGFloat(DayScheduleScroll.slotMinutes) * pointsPerMinute }
    /// スクロール位置を合わせた罫線と、時間軸の枠の上端との間隔。上の余白と同じにし、0:00 と同じ見え方にする。
    static var topClearance: CGFloat { verticalInset }
    /// 余白を含む、スクロールする内容の高さ。
    static var contentHeight: CGFloat { totalHeight + verticalInset * 2 }

    /// `minute` を一番上にするときに使う、30 分ごとの位置の番号。
    ///
    /// 目標の位置まで内容が足りず、スクロールが末尾で止まると、一番上が罫線からずれて目盛りの文字が切れる。
    /// そうならないよう、末尾で止まらずに届く 30 分ごとの位置のうち、目標以下で一番遅いものにする。
    static func reachableSlot(for minute: Int, viewportHeight: CGFloat) -> Int {
        let target = max(0, minute) / DayScheduleScroll.slotMinutes
        let reachable = Int(((contentHeight - viewportHeight) / slotHeight).rounded(.down))
        return max(0, min(target, reachable, slotCount - 1))
    }
}

/// 日の欄のスケジュール。1 分ごとに作り直し、現在時刻の線と過去の予定の薄めを更新する。
struct DayScheduleView: View {
    let viewModel: CalendarPopoverViewModel

    var body: some View {
        TimelineView(.everyMinute) { context in
            DayScheduleContent(viewModel: viewModel, tick: context.date)
        }
    }
}

/// スクロールの位置を決め直す契機。選択日が変わったとき、選択日の予定を読み込み終えたとき、時間軸の枠の高さが変わったとき。
private struct DayScrollKey: Equatable {
    let day: CalendarDay
    let isLoaded: Bool
    let viewportHeight: CGFloat
}

private struct DayScheduleContent: View {
    let viewModel: CalendarPopoverViewModel
    /// 1 分ごとに変わる値。変わると、この View の body が評価し直される。
    let tick: Date
    /// 時間軸の枠の高さ。終日の予定の有無とパネルの高さで変わる。
    @State private var viewportHeight: CGFloat = 0
    @State private var scrollPosition = ScrollPosition(edge: .top)

    var body: some View {
        let schedule = viewModel.selectedDaySchedule
        let selectedID = viewModel.detailEventID
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if schedule.isUnavailable {
                message("予定を表示できません")
            } else if !schedule.isLoaded {
                message("読み込み中…")
            } else {
                if !schedule.allDay.isEmpty { allDaySection(schedule.allDay, selectedID: selectedID) }
                if schedule.isEmpty {
                    Text("予定はありません").font(Theme.Text.body).foregroundStyle(Theme.Ink.secondary)
                }
                timeline(schedule, selectedID: selectedID)
            }
        }
        .padding(.top, schedule.isEmpty || !schedule.allDay.isEmpty ? Theme.Space.l : 0)
        .padding(.horizontal, DayTimelineMetrics.paneInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(Theme.Text.body)
            .foregroundStyle(Theme.Ink.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 終日の予定

    private func allDaySection(_ items: [DayScheduleItem], selectedID: CalendarEvent.Identity?) -> some View {
        ScrollView {
            VStack(spacing: AllDayItemRow.spacing) {
                ForEach(items) { item in
                    AllDayItemRow(item: item, isSelected: item.id == selectedID) { viewModel.showDetail(of: item.id) }
                }
            }
        }
        .scrollIndicators(items.count > AllDayItemRow.visibleLimit ? .automatic : .never)
        .frame(height: CGFloat(min(items.count, AllDayItemRow.visibleLimit)) * (AllDayItemRow.height + AllDayItemRow.spacing) - AllDayItemRow.spacing)
    }

    // MARK: 時間軸

    /// 時間軸。罫線、目盛り、予定のブロック、現在時刻の線を `DayTimelineCanvas` の 1 つの `Canvas` で描く。
    /// 日の欄の View の数が多いと、隣のマス目をスクロールしている間の 1 フレームの処理が増えるため。
    private func timeline(_ schedule: DayScheduleState, selectedID: CalendarEvent.Identity?) -> some View {
        let key = DayScrollKey(day: schedule.day, isLoaded: schedule.isLoaded, viewportHeight: viewportHeight.rounded())
        return ScrollView {
            DayTimelineCanvas(blocks: schedule.blocks, currentMinute: schedule.currentMinute, selectedID: selectedID) { id in
                viewModel.showDetail(of: id)
            }
        }
        .scrollIndicators(.never)
        .scrollPosition($scrollPosition)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
        .task(id: key) {
            guard viewportHeight > 0 else { return }
            let slot = DayTimelineMetrics.reachableSlot(for: schedule.scrollMinute, viewportHeight: viewportHeight)
            // 罫線が枠の上端から上の余白（`topClearance`）だけ下に来る位置。目盛りの文字は罫線の上下にまたがるので、切れない。
            scrollPosition.scrollTo(y: CGFloat(slot) * DayTimelineMetrics.slotHeight)
        }
    }
}

/// 終日の予定 1 件の行。薄い背景、枠線、左端の線を、外観に合わせたパレットの色で描く。
private struct AllDayItemRow: View {
    static let height: CGFloat = 24
    static let spacing: CGFloat = Theme.Space.xxs
    /// スクロールせずに出す件数。
    static let visibleLimit = 4

    let item: DayScheduleItem
    let isSelected: Bool
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let roles = item.color.paletteRoles(colorScheme)
        let isDeclined = item.attendance == .declined
        let isQuiet = item.isPast || isDeclined
        let isEmphasized = item.emphasis != .none
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
        let fill = ThemeColor(isSelected || isEmphasized ? roles.selectedTintColor : roles.tintColor).opacity(isQuiet ? CalendarPalette.pastTintOpacity : 1)
        Button(action: action) {
            HStack(spacing: Theme.Space.s) {
                Text(item.title).font(isQuiet ? Theme.Text.body : isEmphasized ? Theme.Text.controlStrong : Theme.Text.control).lineLimit(1)
                    .foregroundStyle(isQuiet ? Theme.Ink.secondary : Theme.Ink.primary)
                    .strikethrough(isDeclined)
                Spacer(minLength: 0)
                if let label = item.attendance.label {
                    Text(label).font(Theme.Text.metaStrong).foregroundStyle(Theme.Ink.secondary)
                }
                if let symbol = item.countdownMark.symbolName {
                    Image(systemName: symbol).font(Theme.Icon.row).symbolRenderingMode(.multicolor)
                }
            }
            .padding(.leading, Theme.Space.l)
            .padding(.trailing, Theme.Space.m)
            .frame(height: Self.height)
            .overlay(alignment: .leading) {
                RoundedRectangle(cornerRadius: Theme.Radius.bar).fill(roles.accentColor)
                    .opacity(isQuiet ? CalendarPalette.pastOpacity : 1)
                    .frame(width: Theme.Line.bar).padding(.vertical, Theme.Space.xs).padding(.leading, Theme.Space.xs)
            }
            .overlay {
                if isSelected {
                    shape.strokeBorder(roles.accentColor, lineWidth: Theme.Line.emphasis)
                } else if item.attendance != .none {
                    shape.strokeBorder(
                        roles.accentColor.opacity(isDeclined ? CalendarPalette.declinedBorderOpacity : 1),
                        style: StrokeStyle(lineWidth: Theme.Line.hairline, dash: Theme.Line.dash)
                    )
                }
            }
        }
        .buttonStyle(RowButtonStyle(fill: fill))
        .accessibilityLabel(item.accessibilityLabel)
        .accessibilityHint("予定の詳細を開きます")
    }
}

/// 時間軸のブロックのクリックと、ホバーと押下の面。カーソルの動きで `DayTimelineCanvas` を描き直さないよう、状態を持つ View を分ける。
/// ボタンと同じく、押したブロックの上で離したときだけ選ぶ。
private struct DayTimelineInteraction: View {
    /// ブロックの枠。0:00 の罫線を原点とする。
    let frames: [CGRect]
    /// 選んだブロックの番号を渡す。
    let onSelect: (Int) -> Void

    @State private var hovered: Int?
    /// 押しているブロック。カーソルがブロックの外に出ている間は `nil`。
    @GestureState private var pressed: Int?
    @Environment(\.showsHoverState) private var showsHoverState

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(frames.indices.filter { showsHoverState || $0 == hovered || $0 == pressed }, id: \.self) { index in
                RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous)
                    .fill(index == pressed ? Theme.Fill.pressed : Theme.Fill.hover)
                    .frame(width: frames[index].width, height: frames[index].height)
                    .offset(x: frames[index].minX, y: frames[index].minY + DayTimelineMetrics.verticalInset)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            let index: Int? = switch phase {
            case .active(let location): block(at: location)
            case .ended: nil
            }
            if hovered != index { hovered = index }
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($pressed) { value, pressed, _ in pressed = clickedBlock(value) }
                .onEnded { value in
                    if let index = clickedBlock(value) { onSelect(index) }
                }
        )
        .animation(Theme.Motion.hover, value: [hovered, pressed])
        .accessibilityHidden(true)
    }

    /// 押し始めた位置と今の位置が同じブロックの上なら、その番号。
    private func clickedBlock(_ value: DragGesture.Value) -> Int? {
        let index = block(at: value.startLocation)
        return index == block(at: value.location) ? index : nil
    }

    /// `location` のブロックの番号。後に描いたブロックが上に見えるので、後ろから探す。
    private func block(at location: CGPoint) -> Int? {
        frames.lastIndex { $0.offsetBy(dx: 0, dy: DayTimelineMetrics.verticalInset).contains(location) }
    }
}

/// 時間軸の中身。上下の余白を含む高さの 1 つの `Canvas` で描き、クリックは `DayTimelineInteraction` の 1 つのジェスチャーで受ける。
///
/// 予定ごとに View を作らない。VoiceOver かスイッチコントロールが動いているときだけ、ブロックの位置に透明なボタンの要素を置く。
private struct DayTimelineCanvas: View {
    let blocks: [DayScheduleBlock]
    let currentMinute: Int?
    /// 詳細を出している予定。そのブロックを強調する。
    let selectedID: CalendarEvent.Identity?
    let onSelect: (CalendarEvent.Identity) -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    @Environment(\.accessibilitySwitchControlEnabled) private var isSwitchControlEnabled

    var body: some View {
        let blocks = blocks
        let currentMinute = currentMinute
        let selectedID = selectedID
        Canvas { context, _ in
            context.translateBy(x: 0, y: DayTimelineMetrics.verticalInset)
            Self.drawHourGrid(in: &context)
            for block in blocks { Self.draw(block, isSelected: block.id == selectedID, in: &context) }
            if let currentMinute { Self.drawNowLine(minute: currentMinute, in: &context) }
        }
        .frame(height: DayTimelineMetrics.contentHeight)
        .overlay {
            DayTimelineInteraction(frames: blocks.map { Self.frame(of: $0) }) { onSelect(blocks[$0].id) }
        }
        .overlay(alignment: .topLeading) {
            if isVoiceOverEnabled || isSwitchControlEnabled { accessibilityElements }
        }
    }

    private var accessibilityElements: some View {
        ZStack(alignment: .topLeading) {
            ForEach(blocks) { block in
                let frame = Self.frame(of: block)
                Color.clear
                    .frame(width: frame.width, height: frame.height)
                    .contentShape(Rectangle())
                    .offset(x: frame.minX, y: frame.minY + DayTimelineMetrics.verticalInset)
                    .accessibilityElement()
                    .accessibilityLabel(block.item.accessibilityLabel)
                    .accessibilityHint("予定の詳細を開きます")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { onSelect(block.id) }
            }
        }
    }

    /// ブロックの枠。0:00 の罫線を原点とする。
    static func frame(of block: DayScheduleBlock) -> CGRect {
        let columnWidth = DayTimelineMetrics.eventAreaWidth / CGFloat(block.columnCount)
        return CGRect(
            x: DayTimelineMetrics.labelWidth + DayTimelineMetrics.labelGap + CGFloat(block.column) * columnWidth,
            y: CGFloat(block.startMinute) * DayTimelineMetrics.pointsPerMinute + DayTimelineMetrics.blockGap / 2,
            width: columnWidth - DayTimelineMetrics.blockGap,
            height: CGFloat(block.endMinute - block.startMinute) * DayTimelineMetrics.pointsPerMinute - DayTimelineMetrics.blockGap
        )
    }

    private static func drawHourGrid(in context: inout GraphicsContext) {
        let lineX = DayTimelineMetrics.labelWidth + DayTimelineMetrics.labelGap
        let lineWidth = DayTimelineMetrics.eventAreaWidth
        for hour in 0..<24 {
            let y = CGFloat(hour) * DayTimelineMetrics.hourHeight
            context.fill(Path(CGRect(x: lineX, y: y, width: lineWidth, height: 1)), with: .style(Theme.Fill.grid))
            let label = context.resolve(Text(verbatim: "\(hour):00").font(Theme.Text.micro.monospacedDigit()).foregroundStyle(Theme.Ink.secondary))
            context.draw(label, at: CGPoint(x: DayTimelineMetrics.labelWidth, y: y), anchor: .trailing)
        }
    }

    /// ブロック 1 つ。次の予定と進行中の予定は背景を濃くし、選択中（`isSelected`）なら枠線も付ける。
    /// タイトルと時刻の並べ方は、ブロックの幅と高さを測って `DayBlockTextPlan` が決める。字の途中では切らない。
    /// 残り時間の記号があれば右端に置き、文字はその手前で切り詰める。
    private static func draw(_ block: DayScheduleBlock, isSelected: Bool, in context: inout GraphicsContext) {
        let frame = frame(of: block)
        let roles = block.item.color.paletteRoles(context.environment.colorScheme)
        let shape = Path(roundedRect: frame, cornerRadius: Theme.Radius.control, style: .continuous)
        let attendance = block.item.attendance
        let isDeclined = attendance == .declined
        // 終わった予定と辞退した予定は同じ薄さにし、辞退は取り消し線と破線の枠で区別する。
        let isQuiet = block.item.isPast || isDeclined
        context.drawLayer { layer in
            layer.clip(to: shape)
            layer.drawLayer { background in
                if isQuiet { background.opacity = CalendarPalette.pastTintOpacity }
                let isStrong = isSelected || block.item.emphasis != .none
                background.fill(shape, with: .color(isStrong ? roles.selectedTintColor : roles.tintColor))
            }
            layer.drawLayer { edge in
                if isQuiet { edge.opacity = CalendarPalette.pastOpacity }
                edge.fill(
                    Path(CGRect(x: frame.minX, y: frame.minY, width: Theme.Line.bar, height: frame.height)), with: .color(roles.accentColor)
                )
            }
            // 詳細を出している予定は、予定の色の枠線で強調する。ブロックの形で切るので、線の幅の半分だけ内側に描く。
            if isSelected {
                let inset = Theme.Line.emphasis / 2
                layer.stroke(
                    Path(roundedRect: frame.insetBy(dx: inset, dy: inset), cornerRadius: Theme.Radius.control - inset, style: .continuous),
                    with: .color(roles.accentColor), lineWidth: Theme.Line.emphasis
                )
            }
            // 未回答の予定は予定の色の破線、辞退した予定は同じ破線を薄くして囲む。選択中の実線の枠を優先する。
            if attendance != .none, !isSelected {
                layer.stroke(
                    Path(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), cornerRadius: Theme.Radius.control - 0.5, style: .continuous),
                    with: .color(roles.accentColor.opacity(isDeclined ? CalendarPalette.declinedBorderOpacity : 1)),
                    style: StrokeStyle(lineWidth: Theme.Line.hairline, dash: Theme.Line.dash)
                )
            }
            let markSymbol = block.item.countdownMark.symbolName
            let markReserve: CGFloat = markSymbol == nil ? 0 : markSize + 3
            let textRect = CGRect(
                x: frame.minX + Theme.Space.m + 1, y: frame.minY + (frame.height >= stackedInsetHeight ? 3 : 1),
                width: max(0, frame.width - 14 - markReserve), height: max(0, frame.height - (frame.height >= stackedInsetHeight ? 4 : 2))
            )
            let plan = textPlan(for: block.item, size: textRect.size, in: layer)
            let titleColor = isQuiet ? Theme.Ink.secondary : Theme.Ink.primary
            func resolved(_ text: String, _ role: DayBlockTextPlan.Role) -> GraphicsContext.ResolvedText {
                layer.resolve(Text(verbatim: text).font(font(of: role)).foregroundStyle(role == .time ? Theme.Ink.secondary : titleColor)
                    .strikethrough(isDeclined && role != .time))
            }
            var markY = frame.midY
            switch plan.mode {
            case .stacked:
                let title = resolved(plan.title, .stackedTitle)
                let titleHeight = title.measure(in: CGSize(width: textRect.width, height: .greatestFiniteMagnitude)).height
                layer.draw(title, in: CGRect(origin: textRect.origin, size: CGSize(width: textRect.width, height: titleHeight)))
                if let time = plan.time {
                    layer.draw(resolved(time, .time), at: CGPoint(x: textRect.minX, y: textRect.minY + titleHeight), anchor: .topLeading)
                }
                markY = textRect.minY + layer.resolve(Text(verbatim: "あ").font(font(of: .stackedTitle))).measure(in: textRect.size).height / 2
            case .singleLine:
                let title = resolved(plan.title, .lineTitle)
                layer.draw(title, at: CGPoint(x: textRect.minX, y: frame.midY), anchor: .leading)
                if let time = plan.time {
                    let titleWidth = title.measure(in: CGSize(width: DayBlockTextPlan.unlimited, height: 100)).width
                    layer.draw(
                        resolved(time, .time), at: CGPoint(x: textRect.minX + titleWidth + DayBlockTextPlan.lineGap, y: frame.midY),
                        anchor: .leading
                    )
                }
            case .minimal:
                layer.draw(resolved(plan.title, .tinyTitle(fontSize: plan.fontSize)), at: CGPoint(x: textRect.minX, y: frame.midY), anchor: .leading)
            }
            drawMark(markSymbol, rightEdge: frame.maxX - 5, midY: markY, maxSize: textRect.height, in: &layer)
        }
    }

    /// 残り時間の記号の 1 辺の大きさ。
    private static let markSize: CGFloat = 15
    /// 文字の上に余白を足すブロックの高さ。これより低いブロックは、文字を置く高さを優先する。
    private static let stackedInsetHeight: CGFloat = DayBlockTextPlan.stackedMinimumHeight + 4

    /// 残り時間の記号を、`rightEdge` に右端を合わせて描く。`symbol` が `nil` なら何も描かない。
    private static func drawMark(_ symbol: String?, rightEdge: CGFloat, midY: CGFloat, maxSize: CGFloat, in context: inout GraphicsContext) {
        guard let symbol, maxSize >= 6 else { return }
        let size = min(markSize, maxSize)
        // 多色で描き、時計は文字の色、右下の印は「外した」を赤、「含めた」を青の塗りにする。形と色の両方で見分けられる。
        let image = context.resolve(Image(systemName: symbol).symbolRenderingMode(.multicolor))
        let scale = min(size / max(image.size.width, 1), size / max(image.size.height, 1))
        let fitted = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        context.draw(image, in: CGRect(x: rightEdge - fitted.width, y: midY - fitted.height / 2, width: fitted.width, height: fitted.height))
    }

    nonisolated private static func font(of role: DayBlockTextPlan.Role) -> Font {
        switch role {
        case .stackedTitle: Theme.Text.control
        case .time: Theme.Text.micro.monospacedDigit()
        case .lineTitle: Theme.Text.meta.weight(.medium)
        case .tinyTitle(let size): .system(size: size, weight: .medium)
        }
    }

    private struct PlanKey: Hashable {
        let title: String
        let timeText: String
        let label: String?
        /// 幅と高さを 0.5pt 単位に丸めた値。
        let width: Int
        let height: Int
    }

    /// 計画の記憶。文字の測定は重いので、同じタイトル、時刻、大きさのブロックは測り直さない。上限を超えたら捨てる。
    private static let planCache = Mutex<[PlanKey: DayBlockTextPlan]>([:])
    private static let planCacheLimit = 2_000

    private static func textPlan(for item: DayScheduleItem, size: CGSize, in context: GraphicsContext) -> DayBlockTextPlan {
        let key = PlanKey(
            title: item.title, timeText: item.timeText, label: item.attendance.label,
            width: Int((size.width * 2).rounded(.down)), height: Int((size.height * 2).rounded(.down))
        )
        if let plan = planCache.withLock({ $0[key] }) { return plan }
        let plan = DayBlockTextPlan.make(
            title: item.title, timeText: item.timeText, label: item.attendance.label, width: size.width, height: size.height
        ) { text, role, width in
            context.resolve(Text(verbatim: text).font(font(of: role))).measure(in: CGSize(width: width, height: .greatestFiniteMagnitude))
        }
        planCache.withLock { cache in
            if cache.count >= planCacheLimit { cache.removeAll() }
            cache[key] = plan
        }
        return plan
    }

    private static func drawNowLine(minute: Int, in context: inout GraphicsContext) {
        let y = CGFloat(minute) * DayTimelineMetrics.pointsPerMinute
        // 点は目盛りの文字の右に置き、同じ高さの時刻の文字に重ねない。
        let lineX = DayTimelineMetrics.labelWidth + DayTimelineMetrics.labelGap
        let dot: CGFloat = 7
        context.fill(
            Path(CGRect(x: lineX, y: y - 0.75, width: DayTimelineMetrics.eventAreaWidth, height: 1.5)), with: .style(Theme.Fill.now)
        )
        context.fill(Path(ellipseIn: CGRect(x: lineX - dot / 2 + 1, y: y - dot / 2, width: dot, height: dot)), with: .style(Theme.Fill.now))
    }
}
