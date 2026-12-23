import AppKit
import BarlunariApplication
import BarlunariDomain
import BarlunariPresentation
import BarlunariPreviewSupport
import SwiftUI

// ポップオーバーを、アプリと同じ MenuBarPanel（同じ NSHostingView の設定、同じフレームの決め方）に載せ、合成した NSEvent を sendEvent で直接渡す。
// パネルは alphaValue = 0、デスクトップより背面のレベル、ignoresMouseEvents = true で orderBack する。
// システムのイベントキューには流さないので、利用者のカーソルとフォーカスを奪わない。
// ウィンドウの key 化、アプリの前面化、CGEvent の post は、この型でも呼ばない。

enum DriverError: Error, CustomStringConvertible {
    case message(String)
    var description: String {
        switch self {
        case .message(let text): text
        }
    }
}

@MainActor
final class Harness {
    let viewModel: CalendarPopoverViewModel
    /// 開いたシステム設定の画面を記録する。結果の 1 行に出す。
    private let settingsOpener = FakeSystemSettingsOpener()
    /// サーバーにだけある予定を持つ予定リポジトリ。同期を求められたときに、ローカルに取り込む。
    private let eventRepository: SyncableEventRepository
    private let sourceRefresher: FakeCalendarSourceRefresher
    /// 出欠の回答を受け取るフェイク。成功した回答は予定のリポジトリに反映し、実機の保存後と同じ変更通知を送る。
    private let responder: FakeEventResponder
    private let calendarAppOpener = FakeCalendarAppOpener()
    private let urlOpener = FakeURLOpener()
    private var isRSVPFailing = false
    /// パネル下部の「設定」と「終了」が押された回数。押し間違えたボタンを状態の行から判別するために数える。
    private let footerActions = FooterActionLog()
    /// スリープからの復帰の通知を流す、注入したワークスペースの通知センター。
    private let workspaceNotificationCenter = NotificationCenter()
    private var panel: MenuBarPanel
    /// 設定画面の ViewModel。ポップオーバーと同じ `DataChangeNotifier` を共有し、設定の変更がポップオーバーの再読み込みにつながる。
    private let settingsViewModel: SettingsViewModel
    private let showDeclinedEventsStore: InMemoryShowDeclinedEventsStore
    private let firstWeekdayStore: InMemoryFirstWeekdayStore
    /// ポップオーバーとメニューバーの残り時間が参照する、進められる時刻の提供元。
    private let clock = AdvancingDateProvider()
    /// メニューバーの項目の残り時間。ポップオーバーと同じ `DataChangeNotifier` と除外の保存先を共有する。表示は結果の 1 行に出す。
    private let countdownViewModel: MenuBarCountdownViewModel
    /// 残り時間のタイトルごとの設定と、以前の形式の選択の保存先。状態の行に、保存されている値を出す。
    private let countdownTitleSettings: InMemoryCountdownTitleSettingsRepository
    private let legacyStore: InMemoryLegacyCountdownEventChoicesStore
    /// `refreshStoreSummary()` が読んだ保存先の値。保存先は actor なので、状態の行は同期で読めるこの値を使う。
    private var storeSummary = "残り時間に含めないタイトル=0件[] 以前の形式=0件"
    /// `settings open` で作る、設定画面のオフスクリーンのウインドウ。開いている間だけ持つ。
    private var settingsWindow: NSWindow?
    private var settingsTabs: SettingsTabViewController?
    /// click、hover、scroll、key、screenshot の対象のウインドウ。設定を開いている間は設定画面、そうでなければポップオーバー。
    private var targetWindow: NSWindow { settingsWindow ?? panel }
    private var hosting: NSView { targetWindow.contentView ?? NSView() }
    /// 月表示の大きさを決める可視領域。実行する機械の画面に依らず、目標の大きさ 1862x1100（3 列）で出す。
    static let visibleFrame = CGRect(x: 0, y: 0, width: 2056, height: 1215)
    /// 直近の Esc で行った動作。
    private(set) var lastEscape: PopoverEscapeAction?

    /// パネルを置く基準。実際の主ディスプレイの中央のメニューバーの下に置く。画面外に置くと、NSScrollView のスクロールが動かない。
    /// 主ディスプレイが月表示の大きさより小さいと、パネルは主ディスプレイの可視領域に収まる大きさに縮む。
    static func anchor() -> PopoverAnchor {
        let screen = NSScreen.main
        let frame = screen?.frame ?? CGRect(x: 0, y: 0, width: 1512, height: 982)
        let display = DisplayGeometry(frame: frame, visibleFrame: screen?.visibleFrame ?? visibleFrame)
        let click = CGPoint(x: frame.midX, y: frame.maxY - 5)
        let plan = PopoverPlacement.plan(
            click: click, displays: [display], buttonFrame: nil, menuBarThickness: NSStatusBar.system.thickness
        )
        return plan?.anchor ?? PopoverAnchor(clickX: frame.midX, menuBarBottom: frame.maxY - 24, visibleFrame: display.visibleFrame)
    }
    private var eventNumber = 0

    /// 起動時に使う予定とカレンダーのデータ。
    enum DataSet {
        /// `SampleData.monthViewEvents`
        case standard
        /// `SampleData.denseMonthViewEvents`。予定の多い月で性能を測る。
        case dense
        /// `ColorfulSampleData`。明るい色、暗い色、低彩度の色を含む多数のカレンダーで、色の見やすさを確かめる。
        case colorful
        /// `SampleData.titleRuleEvents`。同じタイトルの予定、タイトルの一部が同じ予定、末尾に空白のあるタイトルの予定を含む。
        case titles
    }

    static func events(for dataSet: DataSet) -> [CalendarEvent] {
        switch dataSet {
        case .standard: SampleData.monthViewEvents
        case .dense: SampleData.denseMonthViewEvents
        case .colorful: ColorfulSampleData.events
        case .titles: SampleData.titleRuleEvents
        }
    }

    /// `--legacy` に渡された予定の ID から、以前の形式の予定ごとの選択を作る。`<予定の ID>` は対象外、`<予定の ID>=on` は対象。
    /// データにない ID は `DriverError`。
    static func legacyChoices(dataSet: DataSet, entries: [String]) throws -> LegacyCountdownEventChoices {
        let events = events(for: dataSet)
        var choices: [CalendarEvent.Identity: Bool] = [:]
        for entry in entries {
            let parts = entry.split(separator: "=", maxSplits: 1).map(String.init)
            let eventID = parts[0]
            guard parts.count == 1 || parts[1] == "on" else {
                throw DriverError.message("--legacy の値は <予定の ID> か <予定の ID>=on である: \(entry)")
            }
            guard let event = events.first(where: { $0.id.eventID.rawValue == eventID }) else {
                throw DriverError.message("--legacy の予定の ID がデータにない: \(eventID)")
            }
            choices[event.id] = parts.count == 2
        }
        return LegacyCountdownEventChoices(choices: choices)
    }

    init(dataSet: DataSet = .standard, legacyChoices: LegacyCountdownEventChoices = LegacyCountdownEventChoices()) async {
        // アプリの AppContainer と同じく、保存した週の開始曜日で暦を置き換える DateProvider で包む。保存先はメモリ。
        let firstWeekdayStore = InMemoryFirstWeekdayStore()
        self.firstWeekdayStore = firstWeekdayStore
        let dateProvider = FirstWeekdayOverridingDateProvider(base: clock, store: firstWeekdayStore)
        let authorizer = FakeCalendarAccessAuthorizer(status: .fullAccess)
        let calendarRepository = InMemoryCalendarRepository(
            accounts: dataSet == .colorful ? ColorfulSampleData.accounts : SampleData.accounts,
            calendars: dataSet == .colorful ? ColorfulSampleData.calendars : SampleData.calendars
        )
        let events = Self.events(for: dataSet)
        let eventRepository = SyncableEventRepository(events: events)
        // 実機では、同期が終わると EventKit が変更通知を送る。サーバーの予定を取り込めたときだけ、同じ通知を送る。
        let sourceRefresher = FakeCalendarSourceRefresher {
            if eventRepository.pullRemote() { NotificationCenter.default.post(name: .calendarStoreDidChange, object: nil) }
        }
        self.eventRepository = eventRepository
        self.sourceRefresher = sourceRefresher
        responder = FakeEventResponder { id, response in
            eventRepository.setAttendance(response, of: id)
            NotificationCenter.default.post(name: .calendarStoreDidChange, object: nil)
        }
        let visibility = InMemoryCalendarVisibilityRepository()
        let countdownTitleSettings = InMemoryCountdownTitleSettingsRepository()
        let legacyStore = InMemoryLegacyCountdownEventChoicesStore(choices: legacyChoices)
        self.countdownTitleSettings = countdownTitleSettings
        self.legacyStore = legacyStore
        let countdownCalendarSettings = InMemoryCountdownCalendarSettingsRepository()
        // アプリの AppContainer と同じ組み立て。読み込みのたびに、以前の形式の選択をタイトルの選択へ移す。
        let migrateEventChoices = MigrateCountdownEventChoicesUseCase(
            authorizer: authorizer, calendarRepository: calendarRepository, eventRepository: eventRepository,
            legacyStore: legacyStore,
            titleSettingsRepository: countdownTitleSettings, calendarSettingsRepository: countdownCalendarSettings
        )
        let displayModeStore = InMemoryDisplayModeStore()
        let showDeclinedEventsStore = InMemoryShowDeclinedEventsStore()
        self.showDeclinedEventsStore = showDeclinedEventsStore
        let changeNotifier = DataChangeNotifier()
        let openSystemSettings = OpenSystemSettingsUseCase(opener: settingsOpener)
        let requestCalendarAccess = RequestCalendarAccessUseCase(authorizer: authorizer)
        let listCalendars = ListCalendarsUseCase(
            authorizer: authorizer, calendarRepository: calendarRepository, visibilityRepository: visibility
        )
        let setCalendarVisibility = SetCalendarVisibilityUseCase(visibilityRepository: visibility)
        let launchAtLogin = FakeLaunchAtLoginService(isEnabled: false)
        viewModel = CalendarPopoverViewModel(
            loadAgenda: LoadAgendaUseCase(
                authorizer: authorizer,
                calendarRepository: calendarRepository,
                eventRepository: eventRepository,
                visibilityRepository: visibility,
                showDeclinedEventsStore: showDeclinedEventsStore,
                dateProvider: dateProvider
            ),
            requestCalendarAccess: requestCalendarAccess,
            openSystemSettings: openSystemSettings,
            refreshCalendarSources: RefreshCalendarSourcesUseCase(refresher: sourceRefresher),
            respondToEvent: RespondToEventUseCase(responder: responder),
            openEventInCalendarApp: OpenEventInCalendarAppUseCase(opener: calendarAppOpener),
            dateProvider: dateProvider,
            urlOpener: urlOpener,
            changeNotifier: changeNotifier,
            loadDisplayMode: LoadDisplayModeUseCase(store: displayModeStore),
            saveDisplayMode: SaveDisplayModeUseCase(store: displayModeStore),
            listCalendars: listCalendars,
            setCalendarVisibility: setCalendarVisibility,
            loadCountdownPolicy: LoadCountdownTargetPolicyUseCase(
                titleSettingsRepository: countdownTitleSettings,
                calendarSettingsRepository: countdownCalendarSettings,
                migrateEventChoices: migrateEventChoices
            ),
            setCountdownTarget: SetCountdownTargetUseCase(
                repository: countdownTitleSettings, calendarSettingsRepository: countdownCalendarSettings
            ),
            workspaceNotificationCenter: workspaceNotificationCenter
        )
        countdownViewModel = MenuBarCountdownViewModel(
            loadUpcomingEvents: LoadUpcomingEventsUseCase(
                authorizer: authorizer,
                calendarRepository: calendarRepository,
                eventRepository: eventRepository,
                visibilityRepository: visibility,
                titleSettingsRepository: countdownTitleSettings,
                calendarSettingsRepository: countdownCalendarSettings,
                migrateEventChoices: migrateEventChoices,
                dateProvider: dateProvider
            ),
            dateProvider: dateProvider,
            changeNotifier: changeNotifier,
            workspaceNotificationCenter: workspaceNotificationCenter
        )
        settingsViewModel = SettingsViewModel(
            getLaunchAtLogin: GetLaunchAtLoginUseCase(service: launchAtLogin),
            setLaunchAtLogin: SetLaunchAtLoginUseCase(service: launchAtLogin),
            loadShowDeclinedEvents: LoadShowDeclinedEventsUseCase(store: showDeclinedEventsStore),
            saveShowDeclinedEvents: SaveShowDeclinedEventsUseCase(store: showDeclinedEventsStore),
            loadFirstWeekday: LoadFirstWeekdayUseCase(store: firstWeekdayStore),
            saveFirstWeekday: SaveFirstWeekdayUseCase(store: firstWeekdayStore),
            listCalendars: listCalendars,
            setCalendarVisibility: setCalendarVisibility,
            loadCountdownCalendarSettings: LoadCountdownCalendarSettingsUseCase(repository: countdownCalendarSettings),
            setCountdownCalendarIncluded: SetCountdownCalendarIncludedUseCase(repository: countdownCalendarSettings),
            loadCountdownTitleSettings: LoadCountdownTitleSettingsUseCase(
                repository: countdownTitleSettings, migrateEventChoices: migrateEventChoices
            ),
            removeCountdownTitleChoice: RemoveCountdownTitleChoiceUseCase(repository: countdownTitleSettings),
            requestCalendarAccess: requestCalendarAccess,
            openSystemSettings: openSystemSettings,
            changeNotifier: changeNotifier
        )
        panel = MenuBarPanel(rootView: Self.panelRoot(viewModel: viewModel, footerActions: footerActions))
        panel.allowsKey = false
        panel.appearance = NSAppearance(named: .aqua)
        panel.place(at: Self.anchor())
        let model = viewModel
        panel.onEscape = { [weak self] in
            // アプリの MenuBarController と同じ処理。パネルを閉じる動作（.closePanel）は、このツールでは開閉しないので記録だけする。
            self?.lastEscape = model.performEscape()
        }

        NSApplication.shared.finishLaunching()
        // 画面外に置くと、NSScrollView がスクロールを反映しない。ディスプレイの範囲内に置きつつ、利用者の目にも
        // 操作にも触れないよう、完全に透明にし、デスクトップより背面に置き、マウスを通す。orderBack は key にもしない。
        panel.alphaValue = 0
        panel.ignoresMouseEvents = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        panel.collectionBehavior = [.stationary, .ignoresCycle, .transient]
        showPanel()
        // アプリは NSApp.run() のイベントを処理するたびに updateWindows を呼ぶので、最初のスクロールより前に、ステータスバーの項目のクリックなどで
        // NSTextInputContext の初期化と WritingToolsUILibrary の読み込みが済んでいる。このツールは run() を回さないので、最初のスクロールの
        // フレームにその処理（約 60M 命令）が載り、アプリより重く測れる。先に済ませる。
        NSApplication.shared.updateWindows()
        viewModel.reload()
        await viewModel.waitForLoad()
        countdownViewModel.start()
        await countdownViewModel.waitForLoad()
        await settle()
    }

    // MARK: 時刻

    /// 現在時刻を `seconds` 秒進める。ポップオーバーとメニューバーの残り時間は同じ時刻の提供元を参照するので、
    /// 進めたあとに、どちらも再計算させる。
    func advanceClock(by seconds: TimeInterval) async {
        clock.advance(by: seconds)
        viewModel.systemCalendarDidChange()
        countdownViewModel.recompute()
        await viewModel.waitForLoad()
        await countdownViewModel.waitForLoad()
    }

    // MARK: 設定

    /// 設定画面を作り、以降の click、hover、scroll、key、screenshot の対象にする。
    /// ポップオーバーと同じく、完全に透明にしてデスクトップより背面に置き、マウスを通す。key にも前面にもしない。
    /// 開くたびに `SettingsView` を作り直すので、設定画面を開き直したときに保存した値を表示することも確かめられる。
    func openSettings() async throws {
        guard settingsWindow == nil else { throw DriverError.message("設定はすでに開いている。閉じるには settings close") }
        let (window, tabs) = SettingsWindowController.makeWindow(viewModel: settingsViewModel)
        window.appearance = panel.appearance
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) - 1)
        window.collectionBehavior = [.stationary, .ignoresCycle, .transient]
        window.setFrameOrigin(panel.frame.origin)
        window.orderBack(nil)
        settingsWindow = window
        settingsTabs = tabs
        await settle()
    }

    /// 設定のタブを選ぶ。名前は `一般`、`カレンダー`、`残り時間`。タブはウインドウのツールバーにあり、内容の座標では押せないため、名前で選ぶ。
    func selectSettingsTab(named name: String) async throws {
        guard let settingsTabs else { throw DriverError.message("設定は開いていない。開くには settings open") }
        guard let tab = SettingsTab.allCases.first(where: { $0.title == name }) else {
            throw DriverError.message("タブがない: \(name)。\(SettingsTab.allCases.map(\.title).joined(separator: "、")) から選ぶ")
        }
        settingsTabs.select(tab)
        await settle()
    }

    /// 設定画面の「週の始まり」を選ぶ。名前は `システム`（システムの設定に従う）か、`月曜日` のような曜日の名前。
    ///
    /// SwiftUI の `Picker`（`.pickerStyle(.menu)`）は、`click` で押すと `NSMenu` のトラッキングが始まって操作ツールが戻らなくなる。
    /// 設定画面のビューの階層にある `NSPopUpButton` は、表示用で、項目も action も target も持たない。項目を選ぶ経路が外から届かないので、
    /// コントロールを通さず、`Picker` の `Binding` の set が呼ぶのと同じ `SettingsViewModel.setFirstWeekday(_:)` を呼ぶ。
    func selectFirstWeekday(named name: String) async throws {
        guard settingsWindow != nil else { throw DriverError.message("設定は開いていない。開くには settings open") }
        if name == "システム" {
            settingsViewModel.setFirstWeekday(nil)
        } else if let weekday = Weekday.allCases.first(where: { $0.displayName == name }) {
            settingsViewModel.setFirstWeekday(weekday)
        } else {
            throw DriverError.message("曜日の名前が不正である: \(name)（システム、日曜日から土曜日）")
        }
        await settle()
    }

    /// 設定画面を閉じ、操作の対象をポップオーバーに戻す。
    func closeSettings() throws {
        guard let window = settingsWindow else { throw DriverError.message("設定は開いていない。開くには settings open") }
        window.orderOut(nil)
        settingsWindow = nil
        settingsTabs = nil
    }

    // MARK: 同期

    /// サーバーにだけある予定を 1 件用意する。選択日の 14 時から 1 時間。次に同期を求められるまで、ローカルには届かない。
    func addRemoteEvent(title: String) {
        eventRepository.stageRemote(SampleData.workEvent(title, on: viewModel.selectedDay, hour: 14))
    }

    /// `.calendarStoreDidChange` を `count` 回続けて送る。
    func postStoreChanges(count: Int) {
        for _ in 0..<count { NotificationCenter.default.post(name: .calendarStoreDidChange, object: nil) }
    }

    /// スリープからの復帰の通知を、注入したワークスペースの通知センターに送る。
    func postWake() {
        workspaceNotificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
    }

    // MARK: 表示

    /// パネルを隠す。アプリの `MenuBarController.close` と同じく `orderOut` を呼ぶ。
    /// パネルの外観を切り替える。ライトとダークで、パレットの色の役割が切り替わることを確かめる。
    func setAppearance(dark: Bool) {
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        panel.appearance = appearance
        NSApplication.shared.appearance = appearance
    }

    func hidePanel() {
        panel.orderOut(nil)
    }

    /// パネルを出し直す。アプリの `MenuBarController.open` は同じインスタンスを `orderFrontRegardless` で出すが、
    /// このツールでは key にも前面にもしないよう、完全に透明な背面のまま `orderBack` で出す。
    func showPanel() {
        panel.orderBack(nil)
    }

    /// パネルを新しいウインドウに作り直して出す。アプリの `MenuBarController` が、今の操作スペースから外れたパネルを作り直すときと
    /// 同じく、同じ ViewModel で新しい `CalendarPopoverView` を組み立てる。外観、置き場所、Esc の処理、透明・背面・マウスを通す設定は、
    /// 古いパネルから引き継ぐ。
    func replacePanel() {
        let old = panel
        let fresh = MenuBarPanel(rootView: Self.panelRoot(viewModel: viewModel, footerActions: footerActions))
        fresh.allowsKey = false
        fresh.appearance = old.appearance
        fresh.onEscape = old.onEscape
        fresh.alphaValue = old.alphaValue
        fresh.ignoresMouseEvents = old.ignoresMouseEvents
        fresh.level = old.level
        fresh.collectionBehavior = old.collectionBehavior
        if let anchor = old.anchor { fresh.place(at: anchor) }
        old.onEscape = nil
        old.orderOut(nil)
        panel = fresh
        reopenPanel()
    }

    private static func panelRoot(viewModel: CalendarPopoverViewModel, footerActions: FooterActionLog) -> some View {
        CalendarPopoverView(viewModel: viewModel, openSettings: { [footerActions] in footerActions.openSettingsCount += 1 }, quit: { [footerActions] in footerActions.quitCount += 1 }, visibleFrame: visibleFrame)
            .background(Color(nsColor: .windowBackgroundColor))
    }

    /// パネルを出し直し、開いたときの処理を行う。アプリでは、パネルが key になったことが `popoverDidAppear()` を呼ぶ。
    /// このツールのパネルは key にならないので、ここで呼ぶ。
    func reopenPanel() {
        showPanel()
        viewModel.popoverDidAppear()
    }

    /// 内容の大きさにパネルを合わせる。アプリでは次のランループに予約されるフレームの書き直しを、操作のたびに今すぐ行う。
    private func fit() {
        hosting.layoutSubtreeIfNeeded()
        // 設定画面のウインドウは大きさが固定なので、フレームの書き直しはポップオーバーのパネルだけに行う。
        if settingsWindow == nil { panel.updateFrame() }
        hosting.layoutSubtreeIfNeeded()
    }

    /// 指定の時間、ランループを回す。操作ツールの処理はメインアクターの 1 つのジョブの中で動くので、ランループを回すだけでは、
    /// アプリのメインアクターの Task（予定の読み込み、`Task.sleep` のあとの処理）が、操作が終わるまで動かない。
    /// 実際のアプリと同じ順に進めるため、短く回しては `Task.yield()` で、待っているメインアクターのジョブに順番を譲る。
    private func pump(_ seconds: TimeInterval) async {
        let deadline = Date(timeIntervalSinceNow: seconds)
        repeat {
            Self.runLoop(until: min(deadline, Date(timeIntervalSinceNow: 0.001)))
            await Task.yield()
        } while Date() < deadline
    }

    private static func runLoop(until date: Date) {
        RunLoop.current.run(until: date)
    }

    private func capture() -> (png: Data, pixelWidth: Int, pixelHeight: Int)? {
        fit()
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return nil }
        return (data, rep.pixelsWide, rep.pixelsHigh)
    }

    /// 表示が落ち着くまで待つ。アニメーションの長さ以上は待ち、連続する 2 回の描画が一致したら落ち着いたとみなす。
    func settle() async {
        await pump(0.35)
        var previous: Data?
        for _ in 0..<30 {
            await Task.yield()
            await pump(0.08)
            guard let current = capture()?.png else { continue }
            if current == previous { return }
            previous = current
        }
    }

    func wait(milliseconds: Int) async {
        await pump(Double(milliseconds) / 1000)
    }

    struct Shot {
        let url: URL
        let pixelWidth: Int
        let pixelHeight: Int
        let pointWidth: Double
        let pointHeight: Double
        var scale: Double { pointWidth > 0 ? Double(pixelWidth) / pointWidth : 0 }
    }

    func screenshot(to url: URL) throws -> Shot {
        guard let image = capture() else { throw DriverError.message("PNG を作れなかった") }
        try image.png.write(to: url)
        return Shot(
            url: url, pixelWidth: image.pixelWidth, pixelHeight: image.pixelHeight,
            pointWidth: hosting.bounds.width, pointHeight: hosting.bounds.height
        )
    }

    /// パネルのフレーム（画面座標、左下原点）と上端。表示モードの切り替えや詳細の開閉で、高さは変わるが上端は動かないことを確かめる。
    var panelSummary: String {
        let frame = panel.frame
        func format(_ value: CGFloat) -> String { String(format: "%.0f", value) }
        return "panel=\(format(frame.minX)),\(format(frame.minY)),\(format(frame.width)),\(format(frame.height)) top=\(format(frame.maxY))"
    }

    /// 出欠の回答を失敗させるかを切り替える。失敗させると、以後の回答が保存の失敗（`saveFailed`）になる。
    func setRSVPFailure(on: Bool) {
        isRSVPFailing = on
        responder.setFailure(on ? EventResponseError.saveFailed : nil)
    }

    /// 開いている詳細の出欠。回答欄があれば `出欠=needsAction(回答欄あり 状態=idle)`、なければ `出欠=承諾(回答欄なし)`、詳細を開いていなければ空。
    private var rsvpSummary: String {
        guard let detail = viewModel.eventDetail else { return "" }
        if let rsvp = detail.rsvp { return " 出欠=\(rsvp.current)(回答欄あり 状態=\(viewModel.rsvpPhase))" }
        return " 出欠=\(detail.attendanceText ?? "なし")(回答欄なし)"
    }

    /// メニューバーの表示。`メニューバー="02:00"(次の予定まで2時間)`。対象の予定がなければ `メニューバー=アイコン`。
    private var menuBarSummary: String {
        guard let text = countdownViewModel.displayText else { return "メニューバー=アイコン" }
        return "メニューバー=\"\(text)\"(\(countdownViewModel.accessibilityLabel ?? "ラベルなし"))"
    }

    /// 開いている詳細の、残り時間の対象のチェックボックス。`残り時間に含める=on|off`。詳細を開いていなければ空。
    private var countdownCheckboxSummary: String {
        guard let detail = viewModel.eventDetail else { return "" }
        guard detail.canBeCountdownTarget else { return " 残り時間に含める=なし(終日)" }
        let state = detail.includedInCountdown ? "on" : "off"
        return " 残り時間に含める=\(state)"
    }

    /// 設定画面の「残り時間」タブで含めないカレンダー。`残り時間に含めないカレンダー=2件[Google/日本の祝日,仕事/仕事]`、なければ `0件[]`。
    /// 設定画面を開いたときに読み込むので、開く前は `0件[]` である。
    private var countdownExcludedCalendarsSummary: String {
        let accountNames = Dictionary(uniqueKeysWithValues: settingsViewModel.accounts.map { ($0.id, $0.name) })
        let names = settingsViewModel.calendars
            .filter { !settingsViewModel.isIncludedInCountdown($0.id) }
            .map { "\(accountNames[$0.calendar.accountID] ?? "?")/\($0.calendar.name)" }
        return "残り時間に含めないカレンダー=\(names.count)件[\(names.joined(separator: ","))]"
    }

    /// 操作の対象のウインドウと、設定の値。`辞退した予定を表示` の `保存` は、トグルで保存した値を呼ばれた順に並べたもの。
    private var settingsSummary: String {
        let saved = showDeclinedEventsStore.savedValues.map { $0 ? "on" : "off" }.joined(separator: ",")
        let shown = settingsViewModel.showDeclinedEvents ? "on" : "off"
        let weekday = settingsViewModel.firstWeekday?.displayName ?? "システム"
        let savedWeekdays = firstWeekdayStore.savedValues.map { $0?.displayName ?? "システム" }.joined(separator: ",")
        let header = viewModel.weekdaySymbols.joined()
        return "操作対象=\(settingsWindow == nil ? "ポップオーバー" : "設定") 辞退した予定を表示=\(shown)(保存=[\(saved)]) 週の始まり=\(weekday)(保存=[\(savedWeekdays)]) 曜日の見出し=\(header) \(countdownExcludedCalendarsSummary)"
    }

    /// 保存先の値を読み、状態の行の `残り時間に含めないタイトル=N件[タイトル,...]` と `以前の形式=N件` を更新する。
    /// 保存されている値を出すので、設定画面を開く前でも正しい。タイトルの末尾の空白が分かるよう、タイトルは「」で囲む。
    func refreshStoreSummary() async {
        let titles = await countdownTitleSettings.load().excludedTitles
        let legacy = await legacyStore.load().choices.count
        storeSummary = "残り時間に含めないタイトル=\(titles.count)件[\(titles.map { "「\($0)」" }.joined(separator: ","))] 以前の形式=\(legacy)件"
    }

    var stateSummary: String {
        let schedule = viewModel.selectedDaySchedule
        let rows = schedule.allDay.count + schedule.blocks.count
        let detail = viewModel.eventDetail.map { "「\($0.title)」" } ?? "なし"
        let escape = lastEscape.map { " 直近のEsc=\($0)" } ?? ""
        let settings = settingsOpener.openedDestinations.isEmpty ? "" : " システム設定=\(settingsOpener.openedDestinations)"
        let hiddenCount = viewModel.calendarFilterSections.flatMap(\.items).filter { !$0.isVisible }.count
        let filter = "\(viewModel.isCalendarFilterOpen ? "開" : "閉")(\(viewModel.calendarFilterPhase) 非表示=\(hiddenCount)件)"
        return "\(settingsSummary) 設定を開いた=\(footerActions.openSettingsCount)回 終了=\(footerActions.quitCount)回 モード=\(viewModel.displayMode.rawValue) カレンダー一覧=\(filter) 選択日=\(viewModel.selectedDay) 表示月=\(viewModel.displayedMonth) 状態=\(viewModel.phase) 詳細=\(detail) 一覧=\(viewModel.agendaDayCount)日 選択日の件数=\(rows)件(終日\(schedule.allDay.count) 時刻付き\(schedule.blocks.count))\(escape)\(settings)\(rsvpSummary)\(countdownCheckboxSummary) \(storeSummary) \(menuBarSummary) 回答=\(responder.responses.count)件 回答失敗=\(isRSVPFailing ? "on" : "off") カレンダーで開いた=\(calendarAppOpener.openedEvents.count)件 開いた URL=\(urlOpener.openedURLs.count)件[\(urlOpener.openedURLs.last?.absoluteString ?? "")] 取得=\(eventRepository.fetchCount)回 同期要求=\(sourceRefresher.refreshCount)回 画像=\(viewModel.monthImageUsage.bytes / 1024 / 1024)MB/\(viewModel.monthImageUsage.weeks)週"
    }

    // MARK: イベントの合成

    private var timestamp: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// View のポイント（左上原点）を、ウィンドウの座標（左下原点）にする。
    private func windowPoint(_ x: Double, _ y: Double) throws -> NSPoint {
        fit()
        let size = hosting.bounds.size
        guard x >= 0, y >= 0, x <= size.width, y <= size.height else {
            throw DriverError.message("座標が範囲外である: (\(x), \(y)) 範囲は \(size.width)x\(size.height)")
        }
        return NSPoint(x: x, y: size.height - y)
    }

    private func makeMouse(_ type: NSEvent.EventType, at point: NSPoint, clickCount: Int = 1, pressure: Float) throws -> NSEvent {
        eventNumber += 1
        guard let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: timestamp,
            windowNumber: targetWindow.windowNumber, context: nil, eventNumber: eventNumber,
            clickCount: clickCount, pressure: pressure
        ) else { throw DriverError.message("マウスイベントを作れなかった") }
        return event
    }

    /// マウスは NSApp.sendEvent から届ける。ローカルモニターも呼ばれ、実際のアプリと同じ経路になる。
    private func deliver(_ event: NSEvent) {
        NSApplication.shared.sendEvent(event)
    }

    /// キーイベントは、windowNumber のウインドウ（このパネル。key にはしない）へ NSApp.sendEvent が渡す。ローカルモニターも呼ばれる。
    /// パネルの sendEvent を重ねて呼ぶと、Esc が 2 回届いてしまう。
    /// パネルは key にしないので、`NSApp.sendEvent` ではキーがパネルに届かない。⌘ 付きのキーはキーボードショートカットとして処理し、
    /// 処理されなかったキーはパネルに直接届ける。1 つのキーは 1 回だけ届ける。
    private func deliverKey(_ event: NSEvent) {
        if event.type == .keyDown, event.modifierFlags.contains(.command), targetWindow.performKeyEquivalent(with: event) { return }
        targetWindow.sendEvent(event)
    }

    /// スクロールは CGEvent 由来で、スクロールの CGEvent は windowNumber のフィールドを保持しないため、event.window が nil になる。
    /// window を差し替えたプロキシを NSApp.sendEvent に渡し、ローカルモニターとウィンドウの両方に届ける。
    private func deliverScroll(_ base: NSEvent) {
        let event = base.window == nil ? ScrollEventProxy.make(base: base, window: targetWindow, location: base.locationInWindow) : base
        NSApplication.shared.sendEvent(event)
    }

    func hover(x: Double, y: Double) throws {
        let point = try windowPoint(x, y)
        deliver(try makeMouse(.mouseMoved, at: point, clickCount: 0, pressure: 0))
    }

    func click(x: Double, y: Double) throws {
        let point = try windowPoint(x, y)
        deliver(try makeMouse(.mouseMoved, at: point, clickCount: 0, pressure: 0))
        let up = try makeMouse(.leftMouseUp, at: point, pressure: 0)
        // AppKit のボタンは mouseDown の中で、mouseUp が届くまでイベントの追跡ループを回す。
        // アプリ自身のイベントキューに mouseUp を積んでおくと、ループがそれを取り出して抜ける。システムのキューには流さない。
        NSApplication.shared.postEvent(up, atStart: false)
        deliver(try makeMouse(.leftMouseDown, at: point, pressure: 1))
        // 追跡ループのないビュー（SwiftUI のボタンなど）では mouseUp が残るので、取り出して届ける。
        while let rest = NSApplication.shared.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true) {
            deliver(rest)
        }
    }

    /// `press` が押下中に撮った PNG。
    private var pressedImage: Data?

    /// ボタンを押したままの表示を `url` に書き、ボタンの外で離す。押したボタンの操作は実行されない。
    ///
    /// AppKit のボタンは mouseDown の中で追跡ループを回すので、撮影と mouseUp は、追跡ループの中でも動くタイマーから行う。
    func press(x: Double, y: Double, to url: URL) async throws {
        let point = try windowPoint(x, y)
        let outside = NSPoint(x: -100, y: -100)
        deliver(try makeMouse(.mouseMoved, at: point, clickCount: 0, pressure: 0))
        await pump(0.2)
        pressedImage = nil
        let timer = Timer(timeInterval: 0.25, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pressedImage = self.capture()?.png
                for type in [NSEvent.EventType.leftMouseDragged, .leftMouseUp] {
                    guard let event = try? self.makeMouse(type, at: outside, pressure: 0) else { continue }
                    NSApplication.shared.postEvent(event, atStart: false)
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        RunLoop.main.add(timer, forMode: .eventTracking)
        deliver(try makeMouse(.leftMouseDown, at: point, pressure: 1))
        while pressedImage == nil, timer.isValid { await pump(0.02) }
        while let rest = NSApplication.shared.nextEvent(
            matching: [.leftMouseDragged, .leftMouseUp], until: .distantPast, inMode: .default, dequeue: true
        ) { deliver(rest) }
        guard let image = pressedImage else { throw DriverError.message("押下中の表示を撮れなかった") }
        try image.write(to: url)
    }

    func pressEscape() async throws {
        try await pressKey(characters: "\u{1b}", keyCode: 53, modifiers: [])
    }

    /// ⌘ と数字のキー。表示モードの切り替えのショートカットを確かめるために使う。
    func pressCommand(digit: Int) async throws {
        let codes = [1: 18, 2: 19]
        guard let code = codes[digit] else { throw DriverError.message("使えるのは cmd+1 と cmd+2 だけである") }
        try await pressKey(characters: String(digit), keyCode: UInt16(code), modifiers: .command)
    }

    private func pressKey(characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags) async throws {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: modifiers, timestamp: timestamp,
                windowNumber: targetWindow.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
            ) else { throw DriverError.message("キーイベントを作れなかった") }
            deliverKey(event)
            await pump(0.02)
        }
    }

    enum ScrollKind: String { case trackpad, wheel, fling, drag }

    /// `fling` の 1 フレームの間隔。120Hz のディスプレイの 1 フレーム。
    static let flingFrameInterval: TimeInterval = 1.0 / 120
    /// `fling` の慣性で、1 フレームごとに変化量に掛ける率。
    private static let flingDecay = 0.94
    /// `fling` の指が触れている間のイベントの数。
    private static let flingTouchEvents = 8

    /// 直前の `fling` の、フレームごとの CPU 時間（ミリ秒）と経過時間（ミリ秒）。
    private(set) var lastFrames: [(cpu: Double, wall: Double, instructions: Double)] = []

    /// CGEvent のスクロールを作って NSEvent に変換する。CGEvent は post しない。
    /// CGEvent の位置には、ウィンドウ内の座標（左下原点）を主ディスプレイの高さで上下反転して入れる。
    /// NSEvent の locationInWindow がウィンドウ内の座標になる。実際の画面の位置とは対応させない。
    private func scrollEvent(
        point: NSPoint, dy: Double, continuous: Bool, phase: Int64, momentum: Int64
    ) throws -> NSEvent {
        guard let cg = CGEvent(
            scrollWheelEvent2Source: nil, units: continuous ? .pixel : .line, wheelCount: 1,
            wheel1: Int32(dy.rounded()), wheel2: 0, wheel3: 0
        ) else { throw DriverError.message("CGEvent を作れなかった") }
        let screenHeight = CGDisplayBounds(CGMainDisplayID()).height
        cg.location = CGPoint(x: point.x, y: screenHeight - point.y)
        // ウィンドウの番号を指定しても、スクロールの CGEvent は保持せず、NSEvent の window は nil になる。deliverScroll で補う。
        cg.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(targetWindow.windowNumber))
        cg.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(targetWindow.windowNumber))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: continuous ? 1 : 0)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        if continuous {
            cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: dy)
            cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: dy)
        }
        guard let event = NSEvent(cgEvent: cg) else { throw DriverError.message("NSEvent に変換できなかった") }
        return event
    }

    /// 不変条件: スクロールの動きは、`NSScrollView` の内部が `NSView.displayLink` の更新で進める。パネルが隠れている、またはディスプレイが消灯していると
    /// 更新が来ず、イベントを渡してもエラーを出さずに何も動かない。そのため、スクロールを送る前に更新が来ることを確かめ、来なければエラーにする。
    private func requireDisplayLink() async throws {
        final class Probe: NSObject {
            nonisolated(unsafe) var ticks = 0
            @objc func tick(_ link: CADisplayLink) { ticks += 1 }
        }
        let probe = Probe()
        let link = hosting.displayLink(target: probe, selector: #selector(Probe.tick(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        let deadline = Date(timeIntervalSinceNow: 0.25)
        while probe.ticks == 0, Date() < deadline { await pump(0.004) }
        if probe.ticks == 0 {
            throw DriverError.message("ディスプレイの更新が来ない。パネルが隠れているか、ディスプレイが消灯している間は NSScrollView のスクロールが反映されないので、show で出すか、ディスプレイを点灯させてから送る")
        }
    }

    /// `dy` の符号は `NSEvent.scrollingDeltaY` と同じ。正で内容が下へ動き、一覧は先頭側へ戻る。
    func scroll(x: Double, y: Double, dy: Double, kind: ScrollKind) async throws {
        let point = try windowPoint(x, y)
        try await requireDisplayLink()
        switch kind {
        case .wheel:
            deliverScroll(try scrollEvent(point: point, dy: dy, continuous: false, phase: 0, momentum: 0))
        case .trackpad:
            // CGScrollPhase: began=1, changed=2, ended=4。CGMomentumScrollPhase: begin=1, continue=2, end=3。
            let steps = 6
            let step = dy / Double(steps)
            deliverScroll(try scrollEvent(point: point, dy: step, continuous: true, phase: 1, momentum: 0))
            await pump(0.016)
            for _ in 1..<steps - 1 {
                deliverScroll(try scrollEvent(point: point, dy: step, continuous: true, phase: 2, momentum: 0))
                await pump(0.016)
            }
            deliverScroll(try scrollEvent(point: point, dy: step, continuous: true, phase: 2, momentum: 0))
            await pump(0.016)
            deliverScroll(try scrollEvent(point: point, dy: 0, continuous: true, phase: 4, momentum: 0))
            await pump(0.016)
            var momentumDelta = step * 0.6
            for index in 0..<4 {
                deliverScroll(try scrollEvent(
                    point: point, dy: momentumDelta, continuous: true, phase: 0, momentum: index == 0 ? 1 : 2
                ))
                momentumDelta *= 0.6
                await pump(0.016)
            }
            deliverScroll(try scrollEvent(point: point, dy: 0, continuous: true, phase: 0, momentum: 3))
        case .fling:
            try await fling(at: point, dy: dy, momentumAsTouch: false)
        case .drag:
            try await fling(at: point, dy: dy, momentumAsTouch: true)
        }
    }

    /// 実際のトラックパッドに近い、細かいイベントのスクロール。指が触れている間は同じ変化量を 1 フレームごとに送り、
    /// 指を離したあとは慣性の変化量を 1 フレームごとに減らしながら、0.5pt を下回るまで送る。合計の移動量はおよそ `dy` になる。
    /// フレームごとに、イベントを渡してから次のフレームまでの CPU 時間と経過時間を記録する。
    ///
    /// 合成した慣性のイベントは `NSScrollView` に反映されないので、`momentumAsTouch` が `true` のとき（`drag`）は、
    /// 慣性と同じ変化量の並びを、指が触れたままのイベントとして送る。慣性で流れる区間と同じ距離と速度で、フレームごとの重さを測るために使う。
    private func fling(at point: NSPoint, dy: Double, momentumAsTouch: Bool) async throws {
        // 指の間の合計 n×g と慣性の合計 g/(1-r) を足して dy にする。
        let delta = dy / (Double(Self.flingTouchEvents) + 1 / (1 - Self.flingDecay))
        var steps: [(dy: Double, phase: Int64, momentum: Int64)] = []
        for index in 0..<Self.flingTouchEvents {
            steps.append((delta, index == 0 ? 1 : 2, 0))
        }
        if !momentumAsTouch { steps.append((0, 4, 0)) }
        var momentum = delta
        var isFirst = true
        while abs(momentum) >= 0.5 {
            steps.append(momentumAsTouch ? (momentum, 2, 0) : (momentum, 0, isFirst ? 1 : 2))
            momentum *= Self.flingDecay
            isFirst = false
        }
        steps.append(momentumAsTouch ? (0, 4, 0) : (0, 0, 3))

        lastFrames = []
        for step in steps {
            // 速度はイベントのタイムスタンプから求められるので、送る直前に作る。
            let event = try scrollEvent(point: point, dy: step.dy, continuous: true, phase: step.phase, momentum: step.momentum)
            let cpuStart = processCPUMilliseconds()
            let wallStart = ProcessInfo.processInfo.systemUptime
            let instructionsStart = processInstructionsMillions()
            deliverScroll(event)
            await pump(Self.flingFrameInterval)
            lastFrames.append((
                processCPUMilliseconds() - cpuStart,
                (ProcessInfo.processInfo.systemUptime - wallStart) * 1000,
                processInstructionsMillions() - instructionsStart
            ))
        }
    }
}

/// パネル下部の「設定」と「終了」が押された回数。操作ツールではアプリを終了せず、設定のウインドウも開かずに数える。
@MainActor
final class FooterActionLog {
    var openSettingsCount = 0
    var quitCount = 0
}
