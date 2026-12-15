import AppKit
import BarlunariApplication
import BarlunariDomain
import BarlunariInfrastructure
import BarlunariPresentation

/// コンポジションルート。具象型の生成と依存の組み立ては、ここでだけ行う。
@MainActor
final class AppContainer {
    let popoverViewModel: CalendarPopoverViewModel
    let settingsViewModel: SettingsViewModel
    let countdownViewModel: MenuBarCountdownViewModel
    /// 起動時に、ログイン項目のパスを今のバンドルへ向け直すために使う。
    let launchAtLoginService: SMAppServiceLaunchAtLoginService

    init() {
        // 設定の「週の始まり」を保存する。ポップオーバーと設定画面に同じ保存先を渡す。
        let firstWeekdayStore = UserDefaultsFirstWeekdayStore()
        // 保存した曜日があれば、システムの暦の週の開始曜日を置き換える。暦を使うすべての処理が同じ日付の提供元を使う。
        let dateProvider = FirstWeekdayOverridingDateProvider(base: SystemDateProvider(), store: firstWeekdayStore)
        // EKEventStore は 1 つだけ持つ。カレンダー・予定・許可・同期・出欠の回答の 5 つのポートを同じインスタンスが実装する。
        let calendarStore = EventKitCalendarStore(dateProvider: dateProvider)
        let urlOpener = WorkspaceURLOpener()
        let systemSettingsOpener = WorkspaceSystemSettingsOpener()
        let visibilityRepository = UserDefaultsCalendarVisibilityRepository()
        // 残り時間の対象にするかの、タイトルごとの設定。ポップオーバーの詳細で切り替え、メニューバーの表示が読む。
        let countdownTitleSettingsRepository = UserDefaultsCountdownTitleSettingsRepository()
        // 残り時間に含めないカレンダーの設定。タイトルごとの設定とは別に保存し、設定画面の「残り時間」タブで切り替える。
        let countdownCalendarSettingsRepository = UserDefaultsCountdownCalendarSettingsRepository()
        // 予定ごとに選んだ以前の形式の値。読み込みのたびに、タイトルごとの設定へ移す。
        let migrateCountdownEventChoices = MigrateCountdownEventChoicesUseCase(
            authorizer: calendarStore,
            calendarRepository: calendarStore,
            eventRepository: calendarStore,
            legacyStore: UserDefaultsLegacyCountdownEventChoicesStore(),
            titleSettingsRepository: countdownTitleSettingsRepository,
            calendarSettingsRepository: countdownCalendarSettingsRepository
        )
        let displayModeStore = UserDefaultsDisplayModeStore()
        let showDeclinedEventsStore = UserDefaultsShowDeclinedEventsStore()
        let launchAtLoginService = SMAppServiceLaunchAtLoginService()
        self.launchAtLoginService = launchAtLoginService

        let requestCalendarAccess = RequestCalendarAccessUseCase(authorizer: calendarStore)
        let openSystemSettings = OpenSystemSettingsUseCase(opener: systemSettingsOpener)
        // ポップオーバーと設定画面で共有し、設定の変更をポップオーバーの再読み込みにつなぐ。
        let changeNotifier = DataChangeNotifier()
        // ポップオーバーの「表示するカレンダー」の一覧と設定画面のカレンダータブで共有する。
        let listCalendars = ListCalendarsUseCase(
            authorizer: calendarStore,
            calendarRepository: calendarStore,
            visibilityRepository: visibilityRepository
        )
        let setCalendarVisibility = SetCalendarVisibilityUseCase(visibilityRepository: visibilityRepository)

        popoverViewModel = CalendarPopoverViewModel(
            loadAgenda: LoadAgendaUseCase(
                authorizer: calendarStore,
                calendarRepository: calendarStore,
                eventRepository: calendarStore,
                visibilityRepository: visibilityRepository,
                showDeclinedEventsStore: showDeclinedEventsStore,
                dateProvider: dateProvider
            ),
            requestCalendarAccess: requestCalendarAccess,
            openSystemSettings: openSystemSettings,
            refreshCalendarSources: RefreshCalendarSourcesUseCase(refresher: calendarStore),
            respondToEvent: RespondToEventUseCase(responder: calendarStore),
            openEventInCalendarApp: OpenEventInCalendarAppUseCase(
                opener: EventKitCalendarAppOpener(store: calendarStore, urlOpener: urlOpener)
            ),
            dateProvider: dateProvider,
            urlOpener: urlOpener,
            changeNotifier: changeNotifier,
            loadDisplayMode: LoadDisplayModeUseCase(store: displayModeStore),
            saveDisplayMode: SaveDisplayModeUseCase(store: displayModeStore),
            listCalendars: listCalendars,
            setCalendarVisibility: setCalendarVisibility,
            loadCountdownPolicy: LoadCountdownTargetPolicyUseCase(
                titleSettingsRepository: countdownTitleSettingsRepository,
                calendarSettingsRepository: countdownCalendarSettingsRepository,
                migrateEventChoices: migrateCountdownEventChoices
            ),
            setCountdownTarget: SetCountdownTargetUseCase(
                repository: countdownTitleSettingsRepository,
                calendarSettingsRepository: countdownCalendarSettingsRepository
            ),
            workspaceNotificationCenter: NSWorkspace.shared.notificationCenter
        )
        // メニューバーの項目の残り時間。パネルを開かなくても予定を取得する。ポップオーバーと同じ `changeNotifier` を共有する。
        countdownViewModel = MenuBarCountdownViewModel(
            loadUpcomingEvents: LoadUpcomingEventsUseCase(
                authorizer: calendarStore,
                calendarRepository: calendarStore,
                eventRepository: calendarStore,
                visibilityRepository: visibilityRepository,
                titleSettingsRepository: countdownTitleSettingsRepository,
                calendarSettingsRepository: countdownCalendarSettingsRepository,
                migrateEventChoices: migrateCountdownEventChoices,
                dateProvider: dateProvider
            ),
            dateProvider: dateProvider,
            changeNotifier: changeNotifier,
            workspaceNotificationCenter: NSWorkspace.shared.notificationCenter
        )
        settingsViewModel = SettingsViewModel(
            getLaunchAtLogin: GetLaunchAtLoginUseCase(service: launchAtLoginService),
            setLaunchAtLogin: SetLaunchAtLoginUseCase(service: launchAtLoginService),
            loadShowDeclinedEvents: LoadShowDeclinedEventsUseCase(store: showDeclinedEventsStore),
            saveShowDeclinedEvents: SaveShowDeclinedEventsUseCase(store: showDeclinedEventsStore),
            loadFirstWeekday: LoadFirstWeekdayUseCase(store: firstWeekdayStore),
            saveFirstWeekday: SaveFirstWeekdayUseCase(store: firstWeekdayStore),
            listCalendars: listCalendars,
            setCalendarVisibility: setCalendarVisibility,
            loadCountdownCalendarSettings: LoadCountdownCalendarSettingsUseCase(repository: countdownCalendarSettingsRepository),
            setCountdownCalendarIncluded: SetCountdownCalendarIncludedUseCase(repository: countdownCalendarSettingsRepository),
            loadCountdownTitleSettings: LoadCountdownTitleSettingsUseCase(
                repository: countdownTitleSettingsRepository, migrateEventChoices: migrateCountdownEventChoices
            ),
            removeCountdownTitleChoice: RemoveCountdownTitleChoiceUseCase(repository: countdownTitleSettingsRepository),
            requestCalendarAccess: requestCalendarAccess,
            openSystemSettings: openSystemSettings,
            changeNotifier: changeNotifier
        )
    }
}
