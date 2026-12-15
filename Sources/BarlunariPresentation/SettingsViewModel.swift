import Foundation
import BarlunariApplication
import BarlunariDomain
import Observation

/// 設定画面の状態と操作。一般・カレンダー・残り時間の 3 タブ分を持つ。
@MainActor
@Observable
public final class SettingsViewModel {
    public enum CalendarsPhase: Equatable, Sendable {
        case idle
        case loading
        case loaded
        /// 許可の状態やカレンダーの有無により、一覧の代わりに案内を出す。
        case guide(CalendarAccessGuide)
        /// 利用者に見せる日本語の文を持つ。
        case failed(String)
    }

    // 一般
    public private(set) var launchAtLogin = false
    public private(set) var launchAtLoginError: String?
    /// 辞退した予定を、ポップオーバーの一覧・日の欄・月のマス目に出すか。
    public private(set) var showDeclinedEvents = ShowDeclinedEventsDefault.value
    /// 週の始まりの曜日。`nil` はシステムの設定に従う。
    public private(set) var firstWeekday: Weekday?

    // カレンダー
    public private(set) var calendars: [CalendarListItem] = []
    public private(set) var accounts: [UserAccount] = []
    public private(set) var calendarsPhase: CalendarsPhase = .idle
    public private(set) var calendarsError: String?
    /// メニューバーの残り時間に含めないカレンダー。残り時間のタブのチェックボックスの状態になる。タイトルごとの選択とは別に持つ。
    public private(set) var countdownCalendarSettings = CountdownCalendarSettings()
    /// 残り時間に含めないタイトル。残り時間のタブの一覧になる。
    public private(set) var countdownTitleSettings = CountdownTitleSettings()
    /// 残り時間のタブの保存に失敗したときの、利用者に見せる文。
    public private(set) var countdownError: String?

    /// 許可を求めている間は `true`。許可のダイアログは 1 つしか出せないため、続けて押されても求め直さない。
    public private(set) var isRequestingAccess = false

    /// この ViewModel が把握している `DataChangeNotifier` の版。これと違えば他の画面での変更である。
    private var observedRevision = 0
    /// 解放時に通知の購読を解除する。
    @ObservationIgnored private var observations: [NotificationObservation] = []

    private let getLaunchAtLogin: GetLaunchAtLoginUseCase
    private let setLaunchAtLoginUseCase: SetLaunchAtLoginUseCase
    private let loadShowDeclinedEvents: LoadShowDeclinedEventsUseCase
    private let saveShowDeclinedEvents: SaveShowDeclinedEventsUseCase
    private let loadFirstWeekday: LoadFirstWeekdayUseCase
    private let saveFirstWeekday: SaveFirstWeekdayUseCase
    private let listCalendars: ListCalendarsUseCase
    private let setCalendarVisibility: SetCalendarVisibilityUseCase
    private let loadCountdownCalendarSettings: LoadCountdownCalendarSettingsUseCase
    private let setCountdownCalendarIncluded: SetCountdownCalendarIncludedUseCase
    private let loadCountdownTitleSettings: LoadCountdownTitleSettingsUseCase
    private let removeCountdownTitleChoice: RemoveCountdownTitleChoiceUseCase
    private let requestCalendarAccess: RequestCalendarAccessUseCase
    private let openSystemSettings: OpenSystemSettingsUseCase
    private let changeNotifier: DataChangeNotifier

    public init(
        getLaunchAtLogin: GetLaunchAtLoginUseCase,
        setLaunchAtLogin: SetLaunchAtLoginUseCase,
        loadShowDeclinedEvents: LoadShowDeclinedEventsUseCase,
        saveShowDeclinedEvents: SaveShowDeclinedEventsUseCase,
        loadFirstWeekday: LoadFirstWeekdayUseCase,
        saveFirstWeekday: SaveFirstWeekdayUseCase,
        listCalendars: ListCalendarsUseCase,
        setCalendarVisibility: SetCalendarVisibilityUseCase,
        loadCountdownCalendarSettings: LoadCountdownCalendarSettingsUseCase,
        setCountdownCalendarIncluded: SetCountdownCalendarIncludedUseCase,
        loadCountdownTitleSettings: LoadCountdownTitleSettingsUseCase,
        removeCountdownTitleChoice: RemoveCountdownTitleChoiceUseCase,
        requestCalendarAccess: RequestCalendarAccessUseCase,
        openSystemSettings: OpenSystemSettingsUseCase,
        changeNotifier: DataChangeNotifier,
        notificationCenter: NotificationCenter = .default
    ) {
        self.getLaunchAtLogin = getLaunchAtLogin
        self.setLaunchAtLoginUseCase = setLaunchAtLogin
        self.loadShowDeclinedEvents = loadShowDeclinedEvents
        self.saveShowDeclinedEvents = saveShowDeclinedEvents
        self.loadFirstWeekday = loadFirstWeekday
        self.saveFirstWeekday = saveFirstWeekday
        self.listCalendars = listCalendars
        self.setCalendarVisibility = setCalendarVisibility
        self.loadCountdownCalendarSettings = loadCountdownCalendarSettings
        self.setCountdownCalendarIncluded = setCountdownCalendarIncluded
        self.loadCountdownTitleSettings = loadCountdownTitleSettings
        self.removeCountdownTitleChoice = removeCountdownTitleChoice
        self.requestCalendarAccess = requestCalendarAccess
        self.openSystemSettings = openSystemSettings
        self.changeNotifier = changeNotifier

        // カレンダーのデータが変わったら、一覧を読み直す。
        observations = [
            NotificationObservation(center: notificationCenter, name: .calendarStoreDidChange) { [weak self] _ in
                // queue に .main を指定しているため、メインスレッドで呼ばれる。
                MainActor.assumeIsolated { self?.reloadCalendarsInBackground() }
            },
        ]
    }

    /// アカウントごとに分けたカレンダーの一覧。アカウントの並び順で、カレンダーを持たないアカウントは含まない。
    public var calendarSections: [CalendarAccountSection] {
        CalendarAccountSection.sections(accounts: accounts, items: calendars)
    }

    /// ポップオーバーでの許可の操作などによる変更を示す版。View が変化を監視する。
    public var changeRevision: Int { changeNotifier.revision }

    /// 設定画面を開いたときに呼ぶ。すべてのタブの内容を最新にする。
    public func load() async {
        launchAtLogin = await getLaunchAtLogin.execute()
        showDeclinedEvents = loadShowDeclinedEvents.execute()
        firstWeekday = loadFirstWeekday.execute()
        observedRevision = changeNotifier.revision
        await reloadCalendars()
    }

    /// ポップオーバーなど他の画面で変更が通知されていれば、カレンダーの一覧を読み直す。自分で起こした変更では読み直さない。
    public func refreshIfChangedElsewhere() async {
        guard changeNotifier.revision != observedRevision else { return }
        observedRevision = changeNotifier.revision
        await reloadCalendars()
    }

    private func reloadCalendarsInBackground() {
        Task { await reloadCalendars() }
    }

    /// 自分で起こした変更を通知する。自分の通知で読み直さないよう、把握している版も進める。
    private func notifyChange() {
        changeNotifier.notifyChange()
        observedRevision = changeNotifier.revision
    }

    // MARK: - 一般

    /// 失敗したらトグルを元の値に戻し、エラーの文を出す。
    public func setLaunchAtLogin(_ enabled: Bool) async {
        let previous = launchAtLogin
        launchAtLogin = enabled
        launchAtLoginError = nil
        do {
            try await setLaunchAtLoginUseCase.execute(enabled: enabled)
        } catch {
            launchAtLogin = previous
            launchAtLoginError = "ログイン時の起動を変更できませんでした。"
        }
    }

    /// 保存して変更を通知する。開いているポップオーバーは、通知を受けて予定を読み直す。
    public func setShowDeclinedEvents(_ show: Bool) {
        guard show != showDeclinedEvents else { return }
        showDeclinedEvents = show
        saveShowDeclinedEvents.execute(show)
        notifyChange()
    }

    /// 週の始まりを保存して変更を通知する。`nil` は保存を消し、システムの設定に従う。
    /// 開いているポップオーバーと、閉じているポップオーバーは、通知を受けて週の並びを作り直す。
    public func setFirstWeekday(_ weekday: Weekday?) {
        guard weekday != firstWeekday else { return }
        firstWeekday = weekday
        saveFirstWeekday.execute(weekday)
        notifyChange()
    }

    // MARK: - カレンダー

    public func reloadCalendars() async {
        calendarsError = nil
        countdownError = nil
        countdownCalendarSettings = await loadCountdownCalendarSettings.execute()
        countdownTitleSettings = await loadCountdownTitleSettings.execute()
        // 読み込み済みの一覧は、読み直すあいだも出したままにする。
        if calendarsPhase != .loaded { calendarsPhase = .loading }
        do {
            let list = try await listCalendars.execute()
            accounts = list.accounts
            calendars = list.items
            calendarsPhase = list.items.isEmpty ? .guide(.noCalendars) : .loaded
        } catch {
            accounts = []
            calendars = []
            if let guide = (error as? CalendarAccessError).map(CalendarAccessGuide.init) {
                calendarsPhase = .guide(guide)
            } else {
                calendarsPhase = .failed(UserFacingMessage.text(for: error))
            }
        }
    }

    /// 案内のボタンを押したときの操作。許可の状態により、許可を求めるか、システム設定を開く。
    public func perform(_ guide: CalendarAccessGuide) async {
        switch guide {
        case .notDetermined:
            await requestAccess()
        case .denied:
            openSystemSettings.execute(.calendarPrivacy)
        case .noCalendars:
            openInternetAccounts()
        }
    }

    /// アカウントの追加と削除は、システム設定の「インターネットアカウント」で行う。
    public func openInternetAccounts() {
        openSystemSettings.execute(.internetAccounts)
    }

    /// 許可を求め、結果に合わせて一覧を読み直す。求めている間は何もしない。
    private func requestAccess() async {
        guard !isRequestingAccess else { return }
        isRequestingAccess = true
        defer { isRequestingAccess = false }
        do {
            try await requestCalendarAccess.execute()
        } catch {
            calendarsPhase = .failed(UserFacingMessage.text(for: error))
            return
        }
        await reloadCalendars()
        notifyChange()
    }

    /// 画面の反応を速くするため先に表示を変え、失敗したら元に戻す。
    public func setVisibility(of calendarID: UserCalendar.Identity, isVisible: Bool) async {
        guard let index = calendars.firstIndex(where: { $0.id == calendarID }) else { return }
        let previous = calendars[index]
        calendars[index] = CalendarListItem(calendar: previous.calendar, isVisible: isVisible)
        calendarsError = nil
        do {
            try await setCalendarVisibility.execute(calendar: calendarID, isVisible: isVisible)
            notifyChange()
        } catch {
            if let current = calendars.firstIndex(where: { $0.id == calendarID }) {
                calendars[current] = previous
            }
            calendarsError = UserFacingMessage.text(for: error)
        }
    }

    // MARK: - 残り時間

    /// カレンダーを残り時間に含めるか。含めないカレンダーの集合にないものは含める。
    public func isIncludedInCountdown(_ id: UserCalendar.Identity) -> Bool {
        countdownCalendarSettings.isIncluded(id)
    }

    /// 画面の反応を速くするため先に表示を変え、失敗したら元に戻す。保存できたら変更を通知し、メニューバーの残り時間とポップオーバーが読み直す。
    ///
    /// タイトルごとの選択は変えない。非表示のカレンダーも設定を変えられる（表示に戻したときに効く）が、画面では操作できない。
    public func setIncludedInCountdown(_ calendarID: UserCalendar.Identity, isIncluded: Bool) async {
        let previous = countdownCalendarSettings
        if isIncluded {
            countdownCalendarSettings.include(calendarID)
        } else {
            countdownCalendarSettings.exclude(calendarID)
        }
        countdownError = nil
        do {
            try await setCountdownCalendarIncluded.execute(calendar: calendarID, isIncluded: isIncluded)
            notifyChange()
        } catch {
            // 失敗した操作だけを戻す。待っている間に別のカレンダーを変えていても、その変更は残す。
            if isIncluded == countdownCalendarSettings.isIncluded(calendarID) {
                if previous.isIncluded(calendarID) {
                    countdownCalendarSettings.include(calendarID)
                } else {
                    countdownCalendarSettings.exclude(calendarID)
                }
            }
            countdownError = UserFacingMessage.text(for: error)
        }
    }

    /// 残り時間に含めないタイトル。`localizedStandardCompare` の昇順。
    public var excludedCountdownTitles: [String] {
        countdownTitleSettings.excludedTitles
    }

    /// 含めないタイトルを、残り時間に含めるように戻す。タイトルの選択を消す。
    ///
    /// 先に一覧から消してから保存し、失敗したら元に戻す。保存できたら変更を通知し、メニューバーの残り時間とポップオーバーが読み直す。
    public func includeCountdownTitle(_ title: String) async {
        let previous = countdownTitleSettings.choice(for: title)
        countdownTitleSettings.remove(title)
        countdownError = nil
        do {
            try await removeCountdownTitleChoice.execute(title: title)
            notifyChange()
        } catch {
            // 失敗した操作だけを戻す。待っている間に同じタイトルを別の操作で変えていれば、その変更は残す。
            if countdownTitleSettings.choice(for: title) == nil, let previous {
                countdownTitleSettings.set(title, isTarget: previous)
            }
            countdownError = UserFacingMessage.text(for: error)
        }
    }
}
