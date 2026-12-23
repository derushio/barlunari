import AppKit
import BarlunariApplication
import SwiftUI

/// メニューバーのパネルに置く中身。表示モードに従い、月表示かコンパクト表示を出す。
public struct CalendarPopoverView: View {
    public static let width: CGFloat = 320
    /// 予定一覧の面の高さ。詳細、表示するカレンダーの一覧、案内も同じ高さの面に出し、開閉でパネルの大きさを変えない。
    static let agendaHeight: CGFloat = 312

    private let viewModel: CalendarPopoverViewModel
    private let openSettings: @MainActor () -> Void
    private let quit: @MainActor () -> Void
    /// 月表示の大きさを決める、パネルを出すディスプレイの領域。パネルを開くたびに、出す前に更新される。
    private let screenArea: PopoverScreenArea

    /// - Parameters:
    ///   - openSettings: 設定を開く。App 側で設定のウインドウにつなぐ。
    ///   - quit: アプリを終了する。App 側で `NSApp.terminate` につなぐ。
    ///   - screenArea: 月表示の大きさを決める領域。`MenuBarController` がパネルを開くたびに更新する。
    @MainActor public init(
        viewModel: CalendarPopoverViewModel,
        openSettings: @escaping @MainActor () -> Void,
        quit: @escaping @MainActor () -> Void,
        screenArea: PopoverScreenArea
    ) {
        self.viewModel = viewModel
        self.openSettings = openSettings
        self.quit = quit
        self.screenArea = screenArea
    }

    /// 月表示の大きさを決める領域を固定する。スナップショットと操作ツールが、実行する機械の画面に依らない大きさで出すために使う。
    @MainActor public init(
        viewModel: CalendarPopoverViewModel,
        openSettings: @escaping @MainActor () -> Void,
        quit: @escaping @MainActor () -> Void,
        visibleFrame: CGRect
    ) {
        self.init(
            viewModel: viewModel, openSettings: openSettings, quit: quit,
            screenArea: PopoverScreenArea(visibleFrame: visibleFrame)
        )
    }

    /// ルートの body が読む ViewModel のプロパティは `changeRevision` だけにする。表示モード、表示月、読み込みの状態、詳細、最終更新の時刻は、
    /// それぞれを読む子の View（`PopoverModeContent`、見出し、`PopoverContent`、フッター）が自分で読む。これらが変わるたびに、ポップオーバー全体の
    /// body が評価し直されて、スクロール中のフレームが間に合わなくなるのを避けるため。ディスプレイの領域も `PopoverModeContent` が読む。
    public var body: some View {
        PopoverModeContent(viewModel: viewModel, openSettings: openSettings, quit: quit, screenArea: screenArea)
            .background(PopoverWindowObserver(viewModel: viewModel))
            .onChange(of: viewModel.changeRevision) { viewModel.reloadIfChangedElsewhere() }
    }
}

/// 表示モードに従い、月表示かコンパクト表示を出す。読む値は `displayMode` と、月表示のときの `screenArea.visibleFrame`。
private struct PopoverModeContent: View {
    let viewModel: CalendarPopoverViewModel
    let openSettings: @MainActor () -> Void
    let quit: @MainActor () -> Void
    let screenArea: PopoverScreenArea

    var body: some View {
        switch viewModel.displayMode {
        case .month:
            MonthCalendarView(viewModel: viewModel, openSettings: openSettings, quit: quit, visibleFrame: screenArea.visibleFrame)
        case .compact:
            CompactPopoverView(viewModel: viewModel, openSettings: openSettings, quit: quit)
        }
    }
}

/// コンパクト表示。月のマス目と、予定一覧の面。背景の上に面を 1 つだけ置き、予定一覧を主役にする。
private struct CompactPopoverView: View {
    let viewModel: CalendarPopoverViewModel
    let openSettings: @MainActor () -> Void
    let quit: @MainActor () -> Void

    var body: some View {
        VStack(spacing: Theme.Space.s) {
            PopoverHeader(viewModel: viewModel)
            MonthGridView(viewModel: viewModel)
                .padding(.bottom, Theme.Space.xxs)
            PopoverContent(viewModel: viewModel)
                .frame(height: CalendarPopoverView.agendaHeight)
                .card()
            PopoverFooter(viewModel: viewModel, openSettings: openSettings, quit: quit)
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m)
        .frame(width: CalendarPopoverView.width)
    }
}

/// 月の見出しと、見出しのボタン。コンパクト表示と月表示で共通である。読む値は `monthTitle`。
struct PopoverHeader: View {
    let viewModel: CalendarPopoverViewModel

    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            Text(viewModel.monthTitle).font(Theme.Text.title).monospacedDigit().fixedSize()
                .padding(.leading, Theme.Space.s)
            Spacer(minLength: 0)
            CalendarFilterButton(viewModel: viewModel)
            DisplayModePicker(viewModel: viewModel)
            HStack(spacing: 0) {
                Button { viewModel.showPreviousMonth() } label: { Image(systemName: "chevron.left") }
                    .help("前の月")
                    .accessibilityLabel("前の月")
                Button { viewModel.showToday() } label: { Text("今日").font(Theme.Text.control).fixedSize() }
                Button { viewModel.showNextMonth() } label: { Image(systemName: "chevron.right") }
                    .help("次の月")
                    .accessibilityLabel("次の月")
            }
            .buttonStyle(ToolbarButtonStyle())
        }
    }
}

/// 表示モードの切り替え。⌘1 で月表示、⌘2 でコンパクト表示に切り替える。読む値は `displayMode`。
///
/// 選んでいる側は、面の有無とアイコンの色で示す。ウインドウの状態で色が変わらず、見出しのほかのボタンと高さがそろうよう、
/// 標準のセグメンテッドコントロールは使わない。
struct DisplayModePicker: View {
    let viewModel: CalendarPopoverViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            segment(.month, systemImage: "calendar", title: "月表示", help: "月表示 (⌘1)", key: "1")
            segment(.compact, systemImage: "list.bullet", title: "コンパクト表示", help: "コンパクト表示 (⌘2)", key: "2")
        }
        .padding(Theme.Space.xxs)
        .background(Theme.Fill.control, in: RoundedRectangle(cornerRadius: Theme.Radius.control + Theme.Space.xxs, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("表示モード")
    }

    private func segment(_ mode: CalendarDisplayMode, systemImage: String, title: String, help: String, key: KeyEquivalent) -> some View {
        let isSelected = viewModel.displayMode == mode
        return Button { viewModel.setDisplayMode(mode) } label: {
            Image(systemName: systemImage)
                .font(Theme.Icon.row)
                .foregroundStyle(isSelected ? Theme.Ink.primary : Theme.Ink.secondary)
                .frame(width: Theme.Size.control, height: Theme.Size.control - 2 * Theme.Space.xxs)
        }
        .buttonStyle(SegmentButtonStyle(isSelected: isSelected))
        .keyboardShortcut(key, modifiers: .command)
        .help(help)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// 切り替えの 1 区画。選んでいる区画に面を付ける。
private struct SegmentButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(ControlSurface(rest: isSelected ? Theme.Fill.thumb : Theme.Fill.clear, isPressed: configuration.isPressed))
            .shadow(color: .black.opacity(isSelected ? 0.12 : 0), radius: 1, y: 0.5)
    }
}

/// 予定一覧と詳細、または案内とエラーの表示。読む値は `phase` と `isRequestingAccess`。
private struct PopoverContent: View {
    let viewModel: CalendarPopoverViewModel

    var body: some View {
        switch viewModel.phase {
        case .guide(let guide):
            standalone(guide.message) {
                Button(guide.buttonTitle) { Task { await viewModel.perform(guide) } }
                    .buttonStyle(ActionButtonStyle(isProminent: true, height: Theme.Size.action))
                    .disabled(viewModel.isRequestingAccess)
            }
        case .failed(let text):
            standalone(text) {
                Button("再試行") { viewModel.reload() }.buttonStyle(ActionButtonStyle(height: Theme.Size.action))
            }
        case .idle, .loading, .loaded:
            // 予定一覧の View の位置を保つため、案内とエラー以外は、表示するカレンダーの一覧も `AgendaOrDetail` の中で入れ替える。
            AgendaOrDetail(viewModel: viewModel)
        }
    }

    /// 案内とエラーの表示。表示するカレンダーの一覧を開いている間は、代わりに一覧を出す（一覧の中で状況を伝える）。
    @ViewBuilder
    private func standalone<Actions: View>(_ text: String, @ViewBuilder actions: () -> Actions) -> some View {
        if viewModel.isCalendarFilterOpen {
            CalendarFilterView(viewModel: viewModel).padding(Theme.Space.l)
        } else {
            StatusMessage(text: text, actions: actions).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// 予定一覧と、詳細か表示するカレンダーの一覧を切り替える。読む値は `eventDetail`、`isCalendarFilterOpen`、`isAwaitingFirstLoad`。
/// 詳細は右から入り、戻るときは右へ出る。視差効果を減らす設定では、移動せずにフェードにする。
///
/// 予定一覧の `ScrollView` は詳細を出している間も階層に残す。階層から外すと、戻ったときに作り直されて
/// スクロール位置が先頭に戻るため。詳細は一覧と同じ位置に重ね、一覧は見えなくして操作とアクセシビリティから外す。
/// 一覧が透明で下に透けないので、詳細に背景は敷かない。
///
/// 詳細を開閉しても、スクロール位置を 1pt も動かさないための規則が 2 つある。
/// - 一覧の View に、詳細の開閉で変わる引数、環境の値、`scrollDisabled` を渡さない。変わると `LazyVStack` が、持っている日ごとのセクションをすべて測り直す
///   （今日の付近でも約 3,600 日分で、デバッグビルドで 0.4 秒かかる）。一覧の操作を止めるのは `allowsHitTesting(false)` だけで行う
/// - 一覧の不透明度の変更に、詳細の出入りのアニメーションを付けない。付けると、アニメーションの間、一覧の高さの見積もりが揺れて、
///   戻ったときのスクロール位置が 1〜2pt ずれる。詳細の出入りの移動は詳細の View だけに付く
private struct AgendaOrDetail: View {
    let viewModel: CalendarPopoverViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let detail = viewModel.eventDetail
        let isFilterOpen = viewModel.isCalendarFilterOpen
        let isCovered = detail != nil || isFilterOpen
        ZStack(alignment: .top) {
            agenda
                .opacity(isCovered ? 0 : 1)
                .allowsHitTesting(!isCovered)
                .accessibilityHidden(isCovered)
                .transaction(value: isCovered) { $0.animation = nil }
            if let detail {
                // 次の予定と進行中は時刻で変わるので、1 分ごとに読み直す。
                TimelineView(.everyMinute) { _ in
                    EventDetailView(detail: viewModel.eventDetail ?? detail, onBack: viewModel.closeDetail, actions: .init(viewModel))
                }
                .transition(Theme.Motion.disclosureTransition(reduceMotion: reduceMotion))
            } else if isFilterOpen {
                CalendarFilterView(viewModel: viewModel)
                    .padding(Theme.Space.l)
                    .transition(Theme.Motion.disclosureTransition(reduceMotion: reduceMotion))
            }
        }
        .clipped()
        .animation(Theme.Motion.disclosure(reduceMotion: reduceMotion), value: isCovered)
        // リンクと「参加」ボタンは ViewModel 経由で URLOpener から開く。
        .environment(\.openURL, OpenURLAction { url in
            viewModel.open(url)
            return .handled
        })
    }

    @ViewBuilder
    private var agenda: some View {
        if viewModel.isAwaitingFirstLoad {
            LoadingIndicator().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            AgendaScrollView(viewModel: viewModel)
        }
    }
}

/// 最終更新の時刻と、再読み込み、設定、終了のボタン。読み込み中は、再読み込みのアイコンの代わりに進行中の表示を出す。
/// 読む値は `lastUpdatedText` と `isLoading`。
struct PopoverFooter: View {
    let viewModel: CalendarPopoverViewModel
    let openSettings: @MainActor () -> Void
    let quit: @MainActor () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.xxs) {
            Text(viewModel.lastUpdatedText ?? " ")
                .font(Theme.Text.meta)
                .monospacedDigit()
                .foregroundStyle(Theme.Ink.secondary)
                .padding(.leading, Theme.Space.s)
            Spacer(minLength: 0)
            Button { viewModel.refresh() } label: {
                Image(systemName: "arrow.clockwise")
                    .opacity(viewModel.isLoading ? 0 : 1)
                    .overlay { if viewModel.isLoading { LoadingIndicator() } }
            }
                .help("再読み込み")
                .accessibilityLabel("再読み込み")
            Button { openSettings() } label: { Image(systemName: "gearshape") }
                .help("設定")
                .accessibilityLabel("設定")
            // 取り消せない終了を、ほかのボタンの押し間違いで押さないよう離す。
            Button { quit() } label: { Text("終了").font(Theme.Text.control) }
                .padding(.leading, Theme.Space.l)
        }
        .buttonStyle(ToolbarButtonStyle())
    }
}
