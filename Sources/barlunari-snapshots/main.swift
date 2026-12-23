import AppKit
import BarlunariApplication
import BarlunariDomain
import BarlunariPresentation
import BarlunariPreviewSupport
import SwiftUI

// View を PNG に書き出す。ウィンドウは画面に出さず、オフスクリーンの NSWindow の中で描く。
// 利用者のカーソルとフォーカスを奪わないよう、前面化や activate は呼ばない。

/// 何も流れない `AsyncStream` を待ち続け、決して戻らない。`continuation` を保持して、ストリームが閉じるのを防ぐ。
func neverReturn() async {
    let (stream, continuation) = AsyncStream<Void>.makeStream()
    for await _ in stream {}
    continuation.finish()
}

/// 結果を返さずに止められる予定のリポジトリ。読み込み中の見た目を描くために使う。
actor SnapshotEventRepository: CalendarEventRepository {
    private let base: InMemoryCalendarEventRepository
    private var isSuspended = false

    init(events: [CalendarEvent], error: (any Error)?) {
        base = InMemoryCalendarEventRepository(events: events, error: error)
    }

    /// 以後の取得は、結果を返さず待ち続ける。
    func suspendFutureRequests() { isSuspended = true }

    func events(in interval: DateInterval, calendars: Set<UserCalendar.Identity>) async throws -> [CalendarEvent] {
        if isSuspended {
            await neverReturn()
        }
        return try await base.events(in: interval, calendars: calendars)
    }

    func events(withIDs ids: Set<CalendarEvent.Identity>) async throws -> [CalendarEvent.Identity: CalendarEvent] {
        try await base.events(withIDs: ids)
    }
}

/// カレンダーの一覧を返さずに止まるリポジトリ。一覧の読み込み中の見た目を描くために使う。
struct SuspendedCalendarRepository: CalendarRepository {
    func accounts() async throws -> [UserAccount] {
        await neverReturn()
        return []
    }

    func calendars() async throws -> [UserCalendar] {
        await neverReturn()
        return []
    }
}

/// 組み立て済みの ViewModel 群。状態ごとに作り直す。
@MainActor
struct Fixture {
    let popover: CalendarPopoverViewModel
    let settings: SettingsViewModel
    let events: SnapshotEventRepository
    let responder: FakeEventResponder

    init(
        status: CalendarAuthorizationStatus = .fullAccess,
        accounts: [UserAccount] = SampleData.accounts,
        calendars: [UserCalendar] = SampleData.calendars,
        eventError: (any Error)? = nil,
        events sampleEvents: [CalendarEvent] = SampleData.events,
        displayMode: CalendarDisplayMode = .compact,
        showDeclinedEvents: Bool? = nil,
        firstWeekday: Weekday? = nil,
        rsvpFailure: (any Error)? = nil,
        rsvpOutcome: EventResponseOutcome = .saved,
        hiddenCalendars: [UserCalendar] = [],
        countdownExcludedCalendars: [UserCalendar] = [],
        countdownExcludedTitles: [String] = [],
        now: Date = SampleData.now,
        suspendsCalendars: Bool = false,
        settingsError: (any Error)? = nil
    ) {
        responder = FakeEventResponder(failure: rsvpFailure, outcome: rsvpOutcome)
        let firstWeekdayStore = InMemoryFirstWeekdayStore(value: firstWeekday)
        let dateProvider = FirstWeekdayOverridingDateProvider(base: FixedDateProvider(now: now), store: firstWeekdayStore)
        let authorizer = FakeCalendarAccessAuthorizer(status: status)
        let calendarRepository: any CalendarRepository = suspendsCalendars
            ? SuspendedCalendarRepository() : InMemoryCalendarRepository(accounts: accounts, calendars: calendars)
        let eventRepository = SnapshotEventRepository(events: sampleEvents, error: eventError)
        events = eventRepository
        var hidden = CalendarVisibility()
        hiddenCalendars.forEach { hidden.hide($0.id) }
        let visibility = InMemoryCalendarVisibilityRepository(visibility: hidden)
        let countdownSettings = InMemoryCountdownTitleSettingsRepository(
            settings: CountdownTitleSettings(choices: Dictionary(uniqueKeysWithValues: countdownExcludedTitles.map { ($0, false) })),
            error: settingsError
        )
        let countdownCalendarSettings = InMemoryCountdownCalendarSettingsRepository(
            settings: CountdownCalendarSettings(excludedCalendars: Set(countdownExcludedCalendars.map(\.id)))
        )
        let migrateEventChoices = MigrateCountdownEventChoicesUseCase(
            authorizer: authorizer, calendarRepository: calendarRepository, eventRepository: eventRepository,
            legacyStore: InMemoryLegacyCountdownEventChoicesStore(), titleSettingsRepository: countdownSettings,
            calendarSettingsRepository: countdownCalendarSettings
        )
        let launchAtLogin = FakeLaunchAtLoginService(isEnabled: true, setEnabledError: settingsError)
        let requestAccess = RequestCalendarAccessUseCase(authorizer: authorizer)
        let openSystemSettings = OpenSystemSettingsUseCase(opener: FakeSystemSettingsOpener())
        let notifier = DataChangeNotifier()
        let displayModeStore = InMemoryDisplayModeStore(mode: displayMode)
        let showDeclinedEventsStore = InMemoryShowDeclinedEventsStore(value: showDeclinedEvents)

        popover = CalendarPopoverViewModel(
            loadAgenda: LoadAgendaUseCase(
                authorizer: authorizer,
                calendarRepository: calendarRepository,
                eventRepository: eventRepository,
                visibilityRepository: visibility,
                showDeclinedEventsStore: showDeclinedEventsStore,
                dateProvider: dateProvider
            ),
            requestCalendarAccess: requestAccess,
            openSystemSettings: openSystemSettings,
            refreshCalendarSources: RefreshCalendarSourcesUseCase(refresher: FakeCalendarSourceRefresher()),
            respondToEvent: RespondToEventUseCase(responder: responder),
            openEventInCalendarApp: OpenEventInCalendarAppUseCase(opener: FakeCalendarAppOpener()),
            dateProvider: dateProvider,
            urlOpener: FakeURLOpener(),
            changeNotifier: notifier,
            loadDisplayMode: LoadDisplayModeUseCase(store: displayModeStore),
            saveDisplayMode: SaveDisplayModeUseCase(store: displayModeStore),
            listCalendars: ListCalendarsUseCase(
                authorizer: authorizer, calendarRepository: calendarRepository, visibilityRepository: visibility
            ),
            setCalendarVisibility: SetCalendarVisibilityUseCase(visibilityRepository: visibility),
            loadCountdownPolicy: LoadCountdownTargetPolicyUseCase(
                titleSettingsRepository: countdownSettings,
                calendarSettingsRepository: countdownCalendarSettings,
                migrateEventChoices: migrateEventChoices
            ),
            setCountdownTarget: SetCountdownTargetUseCase(
                repository: countdownSettings, calendarSettingsRepository: countdownCalendarSettings
            ),
            workspaceNotificationCenter: NotificationCenter()
        )
        settings = SettingsViewModel(
            getLaunchAtLogin: GetLaunchAtLoginUseCase(service: launchAtLogin),
            setLaunchAtLogin: SetLaunchAtLoginUseCase(service: launchAtLogin),
            loadShowDeclinedEvents: LoadShowDeclinedEventsUseCase(store: showDeclinedEventsStore),
            saveShowDeclinedEvents: SaveShowDeclinedEventsUseCase(store: showDeclinedEventsStore),
            loadFirstWeekday: LoadFirstWeekdayUseCase(store: firstWeekdayStore),
            saveFirstWeekday: SaveFirstWeekdayUseCase(store: firstWeekdayStore),
            listCalendars: ListCalendarsUseCase(
                authorizer: authorizer, calendarRepository: calendarRepository, visibilityRepository: visibility
            ),
            setCalendarVisibility: SetCalendarVisibilityUseCase(visibilityRepository: visibility),
            loadCountdownCalendarSettings: LoadCountdownCalendarSettingsUseCase(repository: countdownCalendarSettings),
            setCountdownCalendarIncluded: SetCountdownCalendarIncludedUseCase(repository: countdownCalendarSettings),
            loadCountdownTitleSettings: LoadCountdownTitleSettingsUseCase(
                repository: countdownSettings, migrateEventChoices: migrateEventChoices
            ),
            removeCountdownTitleChoice: RemoveCountdownTitleChoiceUseCase(repository: countdownSettings),
            requestCalendarAccess: requestAccess,
            openSystemSettings: openSystemSettings,
            changeNotifier: notifier
        )
    }
}

/// 月表示の大きさを決める画面の可視領域。実行する機械の画面に依らず、同じ大きさで出す。
let snapshotVisibleFrame = CGRect(x: 0, y: 0, width: 2056, height: 1215)

enum SnapshotError: Error {
    case renderFailed(String)
}

/// PNG に描く外観。ファイル名の末尾に `suffix` を付ける。
struct SnapshotAppearance {
    let suffix: String
    let name: NSAppearance.Name

    static let light = SnapshotAppearance(suffix: "light", name: .aqua)
    static let dark = SnapshotAppearance(suffix: "dark", name: .darkAqua)
    /// 「コントラストを上げる」をオンにしたときに AppKit が返す外観。
    static let contrastLight = SnapshotAppearance(suffix: "contrast-light", name: .accessibilityHighContrastAqua)
    static let contrastDark = SnapshotAppearance(suffix: "contrast-dark", name: .accessibilityHighContrastDarkAqua)

    static let both = [light, dark]

    static func isHighContrast(_ name: NSAppearance.Name) -> Bool {
        name == .accessibilityHighContrastAqua || name == .accessibilityHighContrastDarkAqua
    }
    static let all = [light, dark, contrastLight, contrastDark]
}

/// `view` を、画面に出さないウィンドウの中で描いて PNG にする。
@MainActor
func render(
    _ view: some View, appearance: NSAppearance.Name, to url: URL
) async throws {
    // cacheDisplay はウィンドウの背景を含まないため、背景は View の側に敷く。
    // SwiftUI の配色は NSApp の外観に従うので、描く間だけ外観を切り替える。
    NSApplication.shared.appearance = NSAppearance(named: appearance)
    let hosting = NSHostingView(
        // アプリのパネルは key で開くので、標準のコントロールを、アクティブなウインドウの見た目で描く。
        rootView: view.background(Color(nsColor: .windowBackgroundColor)).environment(\.controlActiveState, .key)
            // 「コントラストを上げる」の値は、ウインドウの外観からは伝わらず、システムの設定から決まるので、外観に合わせて渡す。
            .environment(\._colorSchemeContrast, SnapshotAppearance.isHighContrast(appearance) ? .increased : .standard)
    )
    hosting.appearance = NSAppearance(named: appearance)
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    window.appearance = NSAppearance(named: appearance)
    window.backgroundColor = .windowBackgroundColor
    window.contentView = hosting

    // onGeometryChange などの状態更新を反映させるため、ランループを少し回してから大きさを決める。
    for _ in 0..<3 {
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        window.setContentSize(size)
        hosting.frame = NSRect(origin: .zero, size: size)
        await pump(0.05)
    }
    hosting.layoutSubtreeIfNeeded()

    guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
        throw SnapshotError.renderFailed("bitmapImageRep を作れなかった: \(url.lastPathComponent)")
    }
    hosting.cacheDisplay(in: hosting.bounds, to: rep)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw SnapshotError.renderFailed("PNG に変換できなかった: \(url.lastPathComponent)")
    }
    try data.write(to: url)
    print("\(url.path) \(Int(hosting.bounds.width))x\(Int(hosting.bounds.height))")
}

/// 指定の時間、ランループを回す。この処理はメインアクターの 1 つのジョブの中で動くので、ランループを回すだけでは、
/// View のメインアクターの Task（予定一覧の見出しの合わせ直しなど）が動かない。短く回しては `Task.yield()` で順番を譲る。
@MainActor
func pump(_ seconds: TimeInterval) async {
    let deadline = Date(timeIntervalSinceNow: seconds)
    repeat {
        runLoop(until: min(deadline, Date(timeIntervalSinceNow: 0.001)))
        await Task.yield()
    } while Date() < deadline
}

private func runLoop(until date: Date) {
    RunLoop.current.run(until: date)
}

/// 今日の予定一覧から、タイトルが一致する行の詳細を開く。
@MainActor
func showDetail(titled title: String, in fixture: Fixture) throws {
    let today = fixture.popover.today
    guard let section = fixture.popover.agendaIndex(of: today).flatMap(fixture.popover.agendaSection(at:)),
          let row = section.rows.first(where: { $0.title == title })
    else {
        throw SnapshotError.renderFailed("予定一覧に「\(title)」がない")
    }
    fixture.popover.showDetail(of: row)
}

@MainActor
func runSnapshots(outputDirectory: URL) async throws {
    try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
    // 前回の出力が残ると、いまは出していない状態の古い PNG を見てしまうため、先に消す。
    let existing = try FileManager.default.contentsOfDirectory(at: outputDirectory, includingPropertiesForKeys: nil)
    for file in existing where file.pathExtension == "png" {
        try FileManager.default.removeItem(at: file)
    }
    func output(_ name: String) -> URL { outputDirectory.appendingPathComponent("\(name).png") }

    /// ライトとダークの PNG を、`<名前>-light` と `<名前>-dark` に書く。
    func renderBoth(_ view: some View, named name: String, appearances: [SnapshotAppearance] = SnapshotAppearance.both) async throws {
        for appearance in appearances {
            try await render(view, appearance: appearance.name, to: output("\(name)-\(appearance.suffix)"))
        }
    }

    func popoverView(_ fixture: Fixture, visibleFrame: CGRect = snapshotVisibleFrame) -> some View {
        CalendarPopoverView(viewModel: fixture.popover, openSettings: {}, quit: {}, visibleFrame: visibleFrame)
    }

    // メニューバーのラベル。実際のメニューバーに近い余白を付けて描く。
    for (name, appearance) in [("menubar-label-light", NSAppearance.Name.aqua), ("menubar-label-dark", .darkAqua)] {
        try await render(MenuBarLabelView().padding(12), appearance: appearance, to: output(name))
    }
    // 次の予定までの残り時間を出したメニューバーのラベル（等幅数字）。
    for (name, appearance) in [("menubar-countdown-light", NSAppearance.Name.aqua), ("menubar-countdown-dark", .darkAqua)] {
        try await render(MenuBarLabelView(countdownText: "01:25").padding(12), appearance: appearance, to: output(name))
    }

    // カラーパレットの一覧（全色を役割ごとに並べる）。
    for (name, appearance) in [("palette-light", NSAppearance.Name.aqua), ("palette-dark", .darkAqua)] {
        try await render(CalendarPalettePreviewView(), appearance: appearance, to: output(name))
    }

    // 明るい色、暗い色、低彩度の色を含む多数のカレンダーの月表示。
    for (name, appearance) in [("month-colorful-light", NSAppearance.Name.aqua), ("month-colorful-dark", .darkAqua)] {
        let fixture = Fixture(
            accounts: ColorfulSampleData.accounts, calendars: ColorfulSampleData.calendars,
            events: ColorfulSampleData.events, displayMode: .month
        )
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }

    // ポップオーバー（読み込み済み）
    for (name, appearance) in [("popover-light", NSAppearance.Name.aqua), ("popover-dark", .darkAqua)] {
        let fixture = Fixture()
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }

    // 予定の詳細。すべての項目がある予定をライトとダークで、項目が少ない予定をライトで描く。
    for (name, appearance) in [("popover-detail-light", NSAppearance.Name.aqua), ("popover-detail-dark", .darkAqua)] {
        let fixture = Fixture()
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try showDetail(titled: "デザインレビュー", in: fixture)
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }
    do {
        let fixture = Fixture()
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try showDetail(titled: "夕食", in: fixture)
        try await renderBoth(popoverView(fixture), named: "popover-detail-minimal")
    }

    // 残り時間の対象のチェックボックス。オン（既定）とオフ（除外した後）を、ライトとダークで描く。
    for (isIncluded, scheme) in [(true, "on"), (false, "off")] {
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let fixture = Fixture()
            fixture.popover.reload()
            await fixture.popover.waitForLoad()
            try showDetail(titled: "デザインレビュー", in: fixture)
            await fixture.popover.setIncludedInCountdown(isIncluded)
            try await render(popoverView(fixture), appearance: appearance, to: output("popover-detail-countdown-\(scheme)-\(suffix)"))
        }
    }

    // 終日の予定の詳細（チェックボックスがなく、残り時間に含めない説明が出る）と、辞退した予定の詳細（チェックがオンで、残り時間に含めない説明が出る）。
    for (title, name, showDeclined) in [("引っ越し", "popover-detail-countdown-allday", false), ("辞退した会議", "popover-detail-countdown-declined", true)] {
        guard let id = SampleData.events.first(where: { $0.title == title })?.id else {
            throw SnapshotError.renderFailed("サンプルに「\(title)」がない")
        }
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let fixture = Fixture(showDeclinedEvents: showDeclined)
            fixture.popover.reload()
            await fixture.popover.waitForLoad()
            fixture.popover.showDetail(of: id)
            try await render(popoverView(fixture), appearance: appearance, to: output("\(name)-\(suffix)"))
        }
    }

    // カレンダーの設定で残り時間に含めない予定の詳細。チェックがオフで、説明が出る。チェックを入れた後は、記号の付く予定になる。
    for (isIncluded, tag) in [(false, "off"), (true, "on")] {
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let fixture = Fixture(countdownExcludedCalendars: [SampleData.workCalendar])
            fixture.popover.reload()
            await fixture.popover.waitForLoad()
            try showDetail(titled: "デザインレビュー", in: fixture)
            if isIncluded { await fixture.popover.setIncludedInCountdown(true) }
            try await render(popoverView(fixture), appearance: appearance, to: output("popover-detail-countdown-calendar-excluded-\(tag)-\(suffix)"))
        }
    }

    // 出欠の回答欄。未回答の招待をライトとダークで、承諾した後と、保存に失敗した後（カレンダーで開くボタン付き）を描く。
    guard let invitationID = SampleData.events.first(where: { $0.title == "新機能の企画会議" })?.id else {
        throw SnapshotError.renderFailed("サンプルに「新機能の企画会議」がない")
    }
    for (name, appearance) in [("popover-detail-rsvp-light", NSAppearance.Name.aqua), ("popover-detail-rsvp-dark", .darkAqua)] {
        let fixture = Fixture()
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.showDetail(of: invitationID)
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }
    for (name, appearance) in [("popover-detail-rsvp-accepted-light", NSAppearance.Name.aqua), ("popover-detail-rsvp-accepted-dark", .darkAqua)] {
        let fixture = Fixture()
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.showDetail(of: invitationID)
        await fixture.popover.respond(.accepted)
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }
    do {
        let fixture = Fixture()
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.showDetail(of: invitationID)
        await fixture.popover.respond(.declined)
        try await renderBoth(popoverView(fixture), named: "popover-detail-rsvp-declined")
    }
    for (name, appearance) in [("popover-detail-rsvp-error-light", NSAppearance.Name.aqua), ("popover-detail-rsvp-error-dark", .darkAqua)] {
        let fixture = Fixture(rsvpFailure: EventResponseError.saveFailed)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.showDetail(of: invitationID)
        await fixture.popover.respond(.accepted)
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }

    do {
        let fixture = Fixture(rsvpOutcome: .savedWithoutAlarms)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.showDetail(of: invitationID)
        await fixture.popover.respond(.accepted)
        try await renderBoth(popoverView(fixture), named: "popover-detail-rsvp-alarms")
    }

    // ポップオーバー（月曜始まりの別の日を選択した状態）
    do {
        let fixture = Fixture()
        fixture.popover.select(SampleData.day(2026, 10, 27))
        await fixture.popover.waitForLoad()
        try await renderBoth(popoverView(fixture), named: "popover-selected-other-day")
    }

    // ポップオーバー（未回答の予定を含む日を選択した状態）。
    for (name, appearance) in [("popover-selected-needs-response-light", NSAppearance.Name.aqua), ("popover-selected-needs-response-dark", .darkAqua)] {
        let fixture = Fixture()
        fixture.popover.select(SampleData.day(2026, 10, 28))
        await fixture.popover.waitForLoad()
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }

    // 許可が未決定・拒否・カレンダーなし・エラー。
    let guides: [(String, Fixture)] = [
        ("popover-not-determined", Fixture(status: .notDetermined)),
        ("popover-denied", Fixture(status: .denied)),
        ("popover-no-calendars", Fixture(accounts: [], calendars: [])),
        ("popover-error", Fixture(eventError: CocoaError(.fileReadUnknown))),
    ]
    for (name, fixture) in guides {
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await renderBoth(popoverView(fixture), named: name)
    }

    // 読み込み済みのあと、読み込み直している状態（「予定はありません」を出さない）。
    let navigating = Fixture()
    navigating.popover.reload()
    await navigating.popover.waitForLoad()
    await navigating.events.suspendFutureRequests()
    navigating.popover.reload()
    while !navigating.popover.isLoading { await Task.yield() }
    try await renderBoth(popoverView(navigating), named: "popover-reloading")

    // 月表示。入りきらない日、週をまたぐバー、日をまたぐ予定、長いタイトルを含むサンプルで描く。
    func monthFixture(
        status: CalendarAuthorizationStatus = .fullAccess, eventError: (any Error)? = nil
    ) -> Fixture {
        Fixture(status: status, eventError: eventError, events: SampleData.monthViewEvents, displayMode: .month)
    }
    func loadedMonth() async -> Fixture {
        let fixture = monthFixture()
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        return fixture
    }
    func eventID(titled title: String) throws -> CalendarEvent.Identity {
        guard let event = SampleData.monthViewEvents.first(where: { $0.title == title }) else {
            throw SnapshotError.renderFailed("サンプルに「\(title)」がない")
        }
        return event.id
    }
    for (name, appearance) in [("month-light", NSAppearance.Name.aqua), ("month-dark", .darkAqua)] {
        try await render(popoverView(await loadedMonth()), appearance: appearance, to: output(name))
    }
    for (name, appearance) in [("month-detail-light", NSAppearance.Name.aqua), ("month-detail-dark", .darkAqua)] {
        let fixture = await loadedMonth()
        fixture.popover.showDetail(of: try eventID(titled: "デザインレビュー"))
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }
    do {
        let fixture = await loadedMonth()
        fixture.popover.showDetail(of: invitationID)
        try await renderBoth(popoverView(fixture), named: "month-detail-rsvp")
    }
    func openedCalendarFilter(_ fixture: Fixture) async {
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.openCalendarFilter()
        await fixture.popover.waitForCalendarFilter()
        await fixture.popover.setVisibility(of: SampleData.holidayCalendar.id, isVisible: false)
        await fixture.popover.waitForLoad()
    }
    // 狭い画面の 2 列（余白を引いた幅が 3 列の下限に届かない可視領域）。詳細の列を出さず、日の欄で詳細と一覧をスケジュールと入れ替える。
    let twoColumnFrame = CGRect(x: 0, y: 0, width: 1440, height: 1215)
    do {
        let fixture = await loadedMonth()
        try await renderBoth(popoverView(fixture, visibleFrame: twoColumnFrame), named: "month-two-column")
        fixture.popover.showDetail(of: try eventID(titled: "デザインレビュー"))
        try await renderBoth(popoverView(fixture, visibleFrame: twoColumnFrame), named: "month-two-column-detail")
    }
    do {
        let fixture = monthFixture()
        await openedCalendarFilter(fixture)
        try await renderBoth(popoverView(fixture, visibleFrame: twoColumnFrame), named: "month-two-column-calendars")
    }
    // 日の欄。選択日のスケジュール（今日、予定の多い日、重なる予定の日、予定のない日、詳細からの戻り）を描く。
    do {
        // 今日（既定の選択日）。現在時刻の線と、過去の予定の薄め。
        let fixture = await loadedMonth()
        try await renderBoth(popoverView(fixture), named: "month-day-today")
    }
    do {
        let fixture = await loadedMonth()
        fixture.popover.showSchedule(of: SampleData.day(2026, 10, 22))
        try await renderBoth(popoverView(fixture), named: "month-day-events")
        fixture.popover.showDetail(of: try eventID(titled: "レビュー"))
        try await renderBoth(popoverView(fixture), named: "month-day-events-detail")
    }
    for (name, appearance) in [("month-day-overlap-light", NSAppearance.Name.aqua), ("month-day-overlap-dark", .darkAqua)] {
        let fixture = await loadedMonth()
        fixture.popover.showSchedule(of: SampleData.day(2026, 10, 23))
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }
    // 残り時間の記号。「仕事」カレンダーを残り時間に含めない設定にして、対象から外した時刻付きの予定（確認）と、
    // 含めないカレンダーの予定を個別に対象にしたもの（設計会議、週次定例、1on1）に付く。終日の予定（創立記念日、引っ越し）には付かない。
    // 日の欄（時間軸と終日の行）、月のマス目、2 列の月表示、コンパクト表示の予定一覧で確かめる。
    func loadedMarkMonth() async -> Fixture {
        let fixture = Fixture(
            events: SampleData.monthViewEvents, displayMode: .month, countdownExcludedCalendars: [SampleData.workCalendar]
        )
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        return fixture
    }
    func markCountdown(_ fixture: Fixture, titles: [(String, Bool)]) async throws {
        for (title, included) in titles {
            fixture.popover.showDetail(of: try eventID(titled: title))
            await fixture.popover.setIncludedInCountdown(included)
            fixture.popover.closeDetail()
        }
    }
    let marked: [(String, Bool)] = [("確認", false), ("設計会議", true), ("週次定例", true), ("1on1", true)]
    for (name, appearance) in [("month-day-countdown-marks-light", NSAppearance.Name.aqua), ("month-day-countdown-marks-dark", .darkAqua)] {
        let fixture = await loadedMarkMonth()
        try await markCountdown(fixture, titles: marked)
        fixture.popover.showSchedule(of: SampleData.day(2026, 10, 23))
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }
    do {
        let fixture = await loadedMarkMonth()
        try await markCountdown(fixture, titles: marked)
        fixture.popover.showSchedule(of: SampleData.day(2026, 10, 23))
        try await renderBoth(popoverView(fixture, visibleFrame: twoColumnFrame), named: "month-two-column-countdown-marks")
    }
    for (name, appearance) in [("popover-countdown-marks-light", NSAppearance.Name.aqua), ("popover-countdown-marks-dark", .darkAqua)] {
        let fixture = Fixture(countdownExcludedCalendars: [SampleData.workCalendar])
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await markCountdown(fixture, titles: marked)
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }
    // タイトルの完全一致。「朝会」を対象外にすると、別の日と別のカレンダーの同じタイトルの予定に記号が付く。
    // 「朝会の準備」（一部が同じ）と「朝会 」（末尾に空白）には付かない。
    for (name, appearance) in [("month-title-marks-light", NSAppearance.Name.aqua), ("month-title-marks-dark", .darkAqua)] {
        let fixture = Fixture(events: SampleData.titleRuleEvents, displayMode: .month)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.showDetail(of: try eventID(titled: "朝会"))
        await fixture.popover.setIncludedInCountdown(false)
        fixture.popover.closeDetail()
        fixture.popover.showSchedule(of: SampleData.day(2026, 10, 25))
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }
    // 辞退した予定（10 月 24 日）と未回答の予定（10 月 28 日）を含む日の欄。
    for (name, day, appearance) in [
        ("month-day-declined-light", 24, NSAppearance.Name.aqua), ("month-day-declined-dark", 24, .darkAqua),
        ("month-day-needs-response-light", 28, .aqua), ("month-day-needs-response-dark", 28, .darkAqua),
    ] {
        let fixture = await loadedMonth()
        fixture.popover.showSchedule(of: SampleData.day(2026, 10, day))
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }
    // 週の始まりを月曜日にした月表示とコンパクト表示。曜日の見出し、マス目、日曜（赤）と土曜（青）の列が月曜始まりで並ぶ。
    do {
        let fixture = Fixture(events: SampleData.monthViewEvents, displayMode: .month, firstWeekday: .monday)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await renderBoth(popoverView(fixture), named: "month-first-weekday-monday")
    }
    do {
        let fixture = Fixture(firstWeekday: .monday)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await renderBoth(popoverView(fixture), named: "popover-first-weekday-monday")
    }
    // 「辞退した予定を一覧と日の欄に表示」をオフにした月表示。10 月 24 日の日の欄から辞退した予定が消え、月のマス目にも出ない。
    do {
        let fixture = Fixture(events: SampleData.monthViewEvents, displayMode: .month, showDeclinedEvents: false)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.showSchedule(of: SampleData.day(2026, 10, 24))
        try await renderBoth(popoverView(fixture), named: "month-day-declined-hidden")
    }
    // 未回答と辞退の終日の予定。月のマス目の帯と、日の欄の終日の行を確かめる。
    for (name, appearance) in [("month-attendance-allday-light", NSAppearance.Name.aqua), ("month-attendance-allday-dark", .darkAqua)] {
        func allDay(_ id: String, _ title: String, from day: Int, days: Int, attendance: AttendanceStatus) -> CalendarEvent {
            CalendarEvent(
                accountID: SampleData.workCalendar.accountID, id: try! EventID(id), calendarID: SampleData.workCalendar.calendarID,
                title: title,
                schedule: .allDay(try! DayRange(start: SampleData.day(2026, 10, day), dayCount: days, calendar: SampleData.calendar)),
                attendance: attendance
            )
        }
        let extra = [
            allDay("allday-needs-response", "未回答の研修", from: 25, days: 2, attendance: .needsAction),
            allDay("allday-declined", "辞退した懇親会", from: 26, days: 1, attendance: .declined),
        ]
        let fixture = Fixture(events: SampleData.monthViewEvents + extra, displayMode: .month)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.showSchedule(of: SampleData.day(2026, 10, 26))
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }
    do {
        // 予定のない日。
        let fixture = await loadedMonth()
        fixture.popover.showSchedule(of: SampleData.day(2026, 10, 21))
        try await renderBoth(popoverView(fixture), named: "month-day-events-empty")
    }
    do {
        // 予定の多い日（密なサンプル）。
        let fixture = Fixture(events: SampleData.denseMonthViewEvents, displayMode: .month)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.showSchedule(of: SampleData.day(2026, 10, 27))
        try await renderBoth(popoverView(fixture), named: "month-day-dense")
    }
    // 月表示で次の月へ移った状態。
    do {
        let fixture = await loadedMonth()
        fixture.popover.showNextMonth()
        await pump(0.8)
        try await renderBoth(popoverView(fixture), named: "month-next-month")
    }
    // 案内とエラー。読み込み中の状態（初回）も描く。
    let monthGuides: [(String, Fixture)] = [
        ("month-not-determined", monthFixture(status: .notDetermined)),
        ("month-denied", monthFixture(status: .denied)),
        ("month-error", monthFixture(eventError: CocoaError(.fileReadUnknown))),
    ]
    for (name, fixture) in monthGuides {
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await renderBoth(popoverView(fixture), named: name)
    }
    do {
        let fixture = monthFixture()
        await fixture.events.suspendFutureRequests()
        fixture.popover.reload()
        while !fixture.popover.isLoading { await Task.yield() }
        try await renderBoth(popoverView(fixture), named: "month-loading")
    }

    // 表示するカレンダーの一覧。月表示とコンパクト表示を、ライトとダークで描く。
    // 1 アカウントのカレンダーを一部だけ非表示にして、アカウントのチェックボックスの混在の状態も描く。
    for (name, appearance) in [("month-calendars-light", NSAppearance.Name.aqua), ("month-calendars-dark", .darkAqua)] {
        let fixture = monthFixture()
        await openedCalendarFilter(fixture)
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }
    for (name, appearance) in [("popover-calendars-light", NSAppearance.Name.aqua), ("popover-calendars-dark", .darkAqua)] {
        let fixture = Fixture()
        await openedCalendarFilter(fixture)
        try await render(popoverView(fixture), appearance: appearance, to: output(name))
    }

    // 設定の一般タブと、2 アカウントのカレンダータブ。
    let settings = Fixture()
    await settings.settings.load()
    for (name, tab) in [("general", SettingsTab.general), ("calendars", .calendars)] {
        try await renderBoth(SettingsView(viewModel: settings.settings, tab: tab), named: "settings-\(name)")
    }
    // アプリと同じウインドウ。タブの切り替えの部品と、タブごとの高さを確かめる。
    for appearance in SnapshotAppearance.both {
        for (name, tab) in [("general", SettingsTab.general), ("calendars", .calendars), ("countdown", .countdown)] {
            try await renderSettingsWindow(
                settings.settings, tab: tab, appearance: appearance.name, to: output("settings-window-\(name)-\(appearance.suffix)")
            )
        }
    }

    // 設定の「残り時間」タブ。すべて含める状態と、「仕事」を含めず「日本の祝日」（Google）を非表示にした状態。
    for (name, fixture) in [
        ("settings-countdown", Fixture()),
        ("settings-countdown-excluded", Fixture(
            hiddenCalendars: [SampleData.holidayCalendar], countdownExcludedCalendars: [SampleData.workCalendar]
        )),
        // 含めないタイトルの一覧。タイトルのない予定の行（「(タイトルなし)」）と、末尾に空白のあるタイトルを含む。
        ("settings-countdown-titles", Fixture(
            accounts: [SampleData.googleAccount], calendars: [SampleData.personalCalendar], countdownExcludedTitles: ["朝会", "定例", "", "1on1", "朝会の準備", "面談 "]
        )),
    ] {
        await fixture.settings.load()
        try await renderBoth(SettingsView(viewModel: fixture.settings, tab: .countdown), named: name)
    }

    // 「辞退した予定を一覧と日の欄に表示」をオフにして保存したあとに開いた一般タブ。
    let settingsDeclinedOff = Fixture(showDeclinedEvents: false)
    await settingsDeclinedOff.settings.load()
    try await renderBoth(SettingsView(viewModel: settingsDeclinedOff.settings, tab: .general), named: "settings-general-declined-off")

    // 「週の始まり」に月曜日を選んで保存したあとに開いた一般タブ。
    let settingsMonday = Fixture(firstWeekday: .monday)
    await settingsMonday.settings.load()
    try await renderBoth(SettingsView(viewModel: settingsMonday.settings, tab: .general), named: "settings-general-first-weekday-monday")

    // 設定のカレンダータブの案内。
    let settingsGuides: [(String, Fixture)] = [
        ("settings-calendars-not-determined", Fixture(status: .notDetermined)),
        ("settings-calendars-denied", Fixture(status: .denied)),
        ("settings-calendars-no-calendars", Fixture(accounts: [], calendars: [])),
    ]
    for (name, fixture) in settingsGuides {
        await fixture.settings.load()
        try await renderBoth(SettingsView(viewModel: fixture.settings, tab: .calendars), named: name)
    }

    // 進行中の予定がある時刻（14:30。「デザインレビュー」の途中）。
    let ongoingTime = SampleData.date(2026, 10, 24, 14, 30)
    for (mode, name) in [(CalendarDisplayMode.compact, "popover-ongoing"), (.month, "month-ongoing")] {
        let fixture = Fixture(events: SampleData.monthViewEvents, displayMode: mode, now: ongoingTime)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await renderBoth(popoverView(fixture), named: name)
    }

    // 次の予定が未回答の時刻（10 月 28 日 14:30。15:00 から「新機能の企画会議」）。
    do {
        let fixture = Fixture(events: SampleData.monthViewEvents, now: SampleData.date(2026, 10, 28, 14, 30))
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await renderBoth(popoverView(fixture), named: "popover-next-needs-response")
        fixture.popover.showDetail(of: invitationID)
        try await renderBoth(popoverView(fixture), named: "popover-detail-next-needs-response")
    }

    // 選択日を丸ごと埋める進行中の予定。終日の欄に出る。
    do {
        let overnight = CalendarEvent(
            accountID: SampleData.workCalendar.accountID, id: try EventID("overnight"), calendarID: SampleData.workCalendar.calendarID,
            title: "夜行の移動", schedule: .timed(DateInterval(
                start: SampleData.date(2026, 10, 23, 23, 0), end: SampleData.date(2026, 10, 25, 6, 0)
            )), attendance: .accepted
        )
        let fixture = Fixture(events: SampleData.monthViewEvents + [overnight], displayMode: .month)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await renderBoth(popoverView(fixture), named: "month-ongoing-entire-day")
    }

    // 詳細のタイトルが長い予定。月表示では 4 行で切り、下の内容を押し出さない。
    do {
        let long = SampleData.workEvent(String(repeating: "全社会議に向けた事前資料の読み合わせと論点整理、", count: 20), on: SampleData.today, hour: 15)
        for (mode, name) in [(CalendarDisplayMode.compact, "popover"), (.month, "month")] {
            let fixture = Fixture(events: [long], displayMode: mode)
            fixture.popover.reload()
            await fixture.popover.waitForLoad()
            fixture.popover.showDetail(of: long.id)
            try await renderBoth(popoverView(fixture), named: "\(name)-detail-long-title")
        }
    }

    // コンパクト表示の最初の読み込み中。
    do {
        let fixture = Fixture()
        await fixture.events.suspendFutureRequests()
        fixture.popover.reload()
        while !fixture.popover.isLoading { await Task.yield() }
        try await renderBoth(popoverView(fixture), named: "popover-loading")
    }

    // 出欠の回答の保存中。回答欄のボタンは無効になる。
    do {
        let fixture = Fixture()
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.showDetail(of: invitationID)
        fixture.responder.hold()
        let response = Task { await fixture.popover.respond(.accepted) }
        while fixture.responder.attemptCount == 0 { await Task.yield() }
        try await renderBoth(popoverView(fixture), named: "popover-detail-rsvp-responding")
        fixture.responder.release()
        await response.value
    }

    // 表示するカレンダーの一覧の読み込み中と、許可がない状態。
    do {
        let fixture = Fixture(suspendsCalendars: true)
        fixture.popover.openCalendarFilter()
        try await renderBoth(popoverView(fixture), named: "popover-calendars-loading")
    }
    do {
        let fixture = Fixture(status: .denied)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        fixture.popover.openCalendarFilter()
        await fixture.popover.waitForCalendarFilter()
        try await renderBoth(popoverView(fixture), named: "popover-calendars-denied")
    }

    // 設定の、非表示のカレンダー、カレンダーの読み込み中、許可がない「残り時間」タブ、保存の失敗。
    do {
        let fixture = Fixture(hiddenCalendars: [SampleData.holidayCalendar])
        await fixture.settings.load()
        try await renderBoth(SettingsView(viewModel: fixture.settings, tab: .calendars), named: "settings-calendars-hidden")
    }
    do {
        let fixture = Fixture(suspendsCalendars: true)
        try await renderBoth(SettingsView(viewModel: fixture.settings, tab: .calendars), named: "settings-calendars-loading")
        try await renderBoth(SettingsView(viewModel: fixture.settings, tab: .countdown), named: "settings-countdown-loading")
    }
    do {
        let fixture = Fixture(status: .denied)
        await fixture.settings.load()
        try await renderBoth(SettingsView(viewModel: fixture.settings, tab: .countdown), named: "settings-countdown-denied")
    }
    do {
        let fixture = Fixture(countdownExcludedTitles: ["朝会"], settingsError: CocoaError(.fileWriteUnknown))
        await fixture.settings.load()
        await fixture.settings.setLaunchAtLogin(false)
        try await renderBoth(SettingsView(viewModel: fixture.settings, tab: .general), named: "settings-general-error")
    }

    // 「コントラストを上げる」をオンにした外観。
    for (mode, name) in [(CalendarDisplayMode.compact, "popover"), (.month, "month")] {
        let fixture = Fixture(events: SampleData.monthViewEvents, displayMode: mode)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await renderBoth(popoverView(fixture), named: name, appearances: [.contrastLight, .contrastDark])
        fixture.popover.showDetail(of: invitationID)
        try await renderBoth(popoverView(fixture), named: "\(name)-detail-rsvp", appearances: [.contrastLight, .contrastDark])
    }
    try await renderBoth(SettingsView(viewModel: settings.settings, tab: .general), named: "settings-general", appearances: [.contrastLight, .contrastDark])

    // 共通の部品の、ホバー中の見た目。すべての部品を同じ状態で描く。
    for (mode, name) in [(CalendarDisplayMode.compact, "popover"), (.month, "month")] {
        let fixture = Fixture(events: SampleData.monthViewEvents, displayMode: mode)
        fixture.popover.reload()
        await fixture.popover.waitForLoad()
        try await renderBoth(popoverView(fixture).environment(\.showsHoverState, true), named: "\(name)-hover")
        fixture.popover.showDetail(of: invitationID)
        try await renderBoth(popoverView(fixture).environment(\.showsHoverState, true), named: "\(name)-detail-hover")
    }
}

NSApplication.shared.setActivationPolicy(.prohibited)

let arguments = CommandLine.arguments
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("使い方: barlunari-snapshots <出力ディレクトリ>\n".utf8))
    exit(2)
}
do {
    try await runSnapshots(outputDirectory: URL(fileURLWithPath: arguments[1], isDirectory: true))
} catch {
    FileHandle.standardError.write(Data("スナップショットの出力に失敗した: \(error)\n".utf8))
    exit(1)
}

/// 設定画面を、`SettingsWindowController` と同じタイトルバー付きのウインドウに載せ、タイトルバーを含めて PNG にする。
/// ウインドウは画面の外に置き、前面にも key にもしない。
@MainActor
func renderSettingsWindow(_ viewModel: SettingsViewModel, tab: SettingsTab, appearance: NSAppearance.Name, to url: URL) async throws {
    NSApplication.shared.appearance = NSAppearance(named: appearance)
    let (window, tabs) = SettingsWindowController.makeWindow(viewModel: viewModel)
    tabs.select(tab)
    window.appearance = NSAppearance(named: appearance)
    window.setFrameOrigin(NSPoint(x: -5000, y: -5000))
    await pump(0.5)
    // タイトルバーはコンテンツビューの外にあるため、その親のウインドウの枠のビューを描く。
    guard let frameView = window.contentView?.superview,
          let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else {
        throw SnapshotError.renderFailed("ウインドウの枠を描けなかった: \(url.lastPathComponent)")
    }
    frameView.cacheDisplay(in: frameView.bounds, to: rep)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw SnapshotError.renderFailed("PNG に変換できなかった: \(url.lastPathComponent)")
    }
    try data.write(to: url)
    print("\(url.path) \(Int(frameView.bounds.width))x\(Int(frameView.bounds.height))")
}
