import Foundation
import BarlunariDomain

public struct LoadUpcomingEventsUseCase: Sendable {
    /// 取得する範囲の長さ。残り時間の対象の上限（24 時間）より長く、取得し直す前に対象が尽きにくくする。
    public static let window: TimeInterval = 48 * 60 * 60

    private let authorizer: any CalendarAccessAuthorizer
    private let calendarRepository: any CalendarRepository
    private let eventRepository: any CalendarEventRepository
    private let visibilityRepository: any CalendarVisibilityRepository
    private let titleSettingsRepository: any CountdownTitleSettingsRepository
    private let calendarSettingsRepository: any CountdownCalendarSettingsRepository
    private let migrateEventChoices: MigrateCountdownEventChoicesUseCase
    private let dateProvider: any DateProvider
    private let agendaBuilder: AgendaBuilder

    public init(
        authorizer: any CalendarAccessAuthorizer,
        calendarRepository: any CalendarRepository,
        eventRepository: any CalendarEventRepository,
        visibilityRepository: any CalendarVisibilityRepository,
        titleSettingsRepository: any CountdownTitleSettingsRepository,
        calendarSettingsRepository: any CountdownCalendarSettingsRepository,
        migrateEventChoices: MigrateCountdownEventChoicesUseCase,
        dateProvider: any DateProvider,
        agendaBuilder: AgendaBuilder = AgendaBuilder()
    ) {
        self.authorizer = authorizer
        self.calendarRepository = calendarRepository
        self.eventRepository = eventRepository
        self.visibilityRepository = visibilityRepository
        self.titleSettingsRepository = titleSettingsRepository
        self.calendarSettingsRepository = calendarSettingsRepository
        self.migrateEventChoices = migrateEventChoices
        self.dateProvider = dateProvider
        self.agendaBuilder = agendaBuilder
    }

    /// 現在から `window` の範囲に重なる、表示中のカレンダーの予定を返す。辞退した予定も含む（詳細のチェックボックスの設定は辞退した予定にもある。数えるかどうかは `NextEventCountdown` が決める）。
    ///
    /// - Throws: 完全アクセスでなければ `.notDetermined` か `.denied`、カレンダーが 1 つもなければ `.noCalendars`。
    ///   予定の取得の失敗は、そのまま投げる。
    public func execute() async throws -> UpcomingEvents {
        try await authorizer.status().requireFullAccess()
        let now = dateProvider.now
        let accounts = try await calendarRepository.accounts()
        let calendars = try await calendarRepository.calendars()
        guard !calendars.isEmpty else { throw CalendarAccessError.noCalendars }

        let visibility = await visibilityRepository.load()
        let visibleIdentities = Set(calendars.map(\.id).filter(visibility.isVisible))
        let interval = DateInterval(start: now, duration: Self.window)
        let events = visibleIdentities.isEmpty
            ? []
            : try await eventRepository.events(in: interval, calendars: visibleIdentities)

        await migrateEventChoices.execute()
        return UpcomingEvents(
            events: agendaBuilder.candidateEvents(
                from: events,
                visibleCalendars: visibleIdentities,
                accountOrder: accounts.map(\.id),
                includesDeclined: true
            ),
            policy: CountdownTargetPolicy(
                titles: await titleSettingsRepository.load(),
                calendars: await calendarSettingsRepository.load()
            ),
            rangeEnd: interval.end,
            calendar: dateProvider.calendar
        )
    }
}

/// タイトルごとの選択とカレンダーごとの設定を読み、残り時間の対象の判定にして返す。判定を作る前に、予定ごとの選択の移行を実行する。
public struct LoadCountdownTargetPolicyUseCase: Sendable {
    private let titleSettingsRepository: any CountdownTitleSettingsRepository
    private let calendarSettingsRepository: any CountdownCalendarSettingsRepository
    private let migrateEventChoices: MigrateCountdownEventChoicesUseCase

    public init(
        titleSettingsRepository: any CountdownTitleSettingsRepository,
        calendarSettingsRepository: any CountdownCalendarSettingsRepository,
        migrateEventChoices: MigrateCountdownEventChoicesUseCase
    ) {
        self.titleSettingsRepository = titleSettingsRepository
        self.calendarSettingsRepository = calendarSettingsRepository
        self.migrateEventChoices = migrateEventChoices
    }

    public func execute() async -> CountdownTargetPolicy {
        await migrateEventChoices.execute()
        return CountdownTargetPolicy(
            titles: await titleSettingsRepository.load(),
            calendars: await calendarSettingsRepository.load()
        )
    }
}

public struct LoadCountdownCalendarSettingsUseCase: Sendable {
    private let repository: any CountdownCalendarSettingsRepository

    public init(repository: any CountdownCalendarSettingsRepository) {
        self.repository = repository
    }

    public func execute() async -> CountdownCalendarSettings {
        await repository.load()
    }
}

public struct SetCountdownCalendarIncludedUseCase: Sendable {
    private let repository: any CountdownCalendarSettingsRepository

    public init(repository: any CountdownCalendarSettingsRepository) {
        self.repository = repository
    }

    /// カレンダーを残り時間に含めるか、含めないかを保存する。タイトルごとの選択は変えない。
    ///
    /// - Throws: 保存に失敗したとき。
    public func execute(calendar: UserCalendar.Identity, isIncluded: Bool) async throws {
        try await repository.update { settings in
            if isIncluded {
                settings.include(calendar)
            } else {
                settings.exclude(calendar)
            }
        }
    }
}

/// タイトルごとの選択を読む。読む前に、予定ごとの選択の移行を実行する。
public struct LoadCountdownTitleSettingsUseCase: Sendable {
    private let repository: any CountdownTitleSettingsRepository
    private let migrateEventChoices: MigrateCountdownEventChoicesUseCase

    public init(repository: any CountdownTitleSettingsRepository, migrateEventChoices: MigrateCountdownEventChoicesUseCase) {
        self.repository = repository
        self.migrateEventChoices = migrateEventChoices
    }

    public func execute() async -> CountdownTitleSettings {
        await migrateEventChoices.execute()
        return await repository.load()
    }
}

public struct SetCountdownTargetUseCase: Sendable {
    private let repository: any CountdownTitleSettingsRepository
    private let calendarSettingsRepository: any CountdownCalendarSettingsRepository

    public init(
        repository: any CountdownTitleSettingsRepository,
        calendarSettingsRepository: any CountdownCalendarSettingsRepository
    ) {
        self.repository = repository
        self.calendarSettingsRepository = calendarSettingsRepository
    }

    /// 予定のタイトルを残り時間の対象にするか、対象外にするかを保存する。同じタイトルの予定すべてに効く。
    ///
    /// 選ぶ値が予定の既定の値（カレンダーの設定を含む）と同じなら、タイトルの選択を消す（`CountdownTargetPolicy.choose(_:isTarget:)`）。
    ///
    /// - Throws: 保存に失敗したとき。
    public func execute(event: CalendarEvent, isTarget: Bool) async throws {
        let calendars = await calendarSettingsRepository.load()
        try await repository.update { settings in
            var policy = CountdownTargetPolicy(titles: settings, calendars: calendars)
            policy.choose(event, isTarget: isTarget)
            settings = policy.titles
        }
    }
}

/// 設定の一覧から、対象外にしたタイトルを戻す。
public struct RemoveCountdownTitleChoiceUseCase: Sendable {
    private let repository: any CountdownTitleSettingsRepository

    public init(repository: any CountdownTitleSettingsRepository) {
        self.repository = repository
    }

    /// タイトルの選択を消し、そのタイトルの予定を既定の値に戻す。
    ///
    /// - Throws: 保存に失敗したとき。
    public func execute(title: String) async throws {
        try await repository.update { settings in
            settings.remove(title)
        }
    }
}

/// 予定ごとの選択（以前の形式）を、タイトルごとの選択へ移す。
///
/// - 以前の形式が空なら、何もしない。
/// - 完全アクセスでなければ、予定のタイトルを引けないので何もしない。以前の形式を残し、次の読み込みで再試行する。
/// - タイトルを引く処理や保存が投げたときも、以前の形式を残して何もしない。
/// - 予定が見つからず、予定のカレンダーが今あるカレンダーの一覧にあるときは、削除された予定なので選択を捨てる。
/// - 予定が見つからず、予定のカレンダーが一覧にないときは、選択を以前の形式に残す。許可の直後や同期が外れている間は、
///   カレンダーも予定も返らないことがあり、削除と見分けられないためである。次の読み込みで再試行する。
/// - カレンダーの一覧を取得できなかったときは、以前の形式を残して何もしない。
/// - 終日の予定の選択は、終日の予定が対象にならないので移さず、捨てる。同じタイトルの時刻付きの予定を外さないためである。
/// - 時刻付きの予定の対象外は、カレンダーの設定にかかわらず移す。
/// - 時刻付きの予定の対象は、その予定が既定で対象外（含めないカレンダーの予定）のときだけ移す。既定で対象の予定の対象は効果がないので移さず、捨てる。
///   移すと、含めないカレンダーの同じタイトルの予定が対象に戻るためである。
/// - 同じタイトルに対象外と対象の両方があれば、対象外を採る。外した予定が対象に戻らないためである。
/// - タイトルの選択がすでにあるタイトルは、上書きしない。
/// - タイトルの選択を保存してから、移したものと捨てたものを以前の形式から消す。
public struct MigrateCountdownEventChoicesUseCase: Sendable {
    private let authorizer: any CalendarAccessAuthorizer
    private let calendarRepository: any CalendarRepository
    private let eventRepository: any CalendarEventRepository
    private let legacyStore: any LegacyCountdownEventChoicesStore
    private let titleSettingsRepository: any CountdownTitleSettingsRepository
    private let calendarSettingsRepository: any CountdownCalendarSettingsRepository

    public init(
        authorizer: any CalendarAccessAuthorizer,
        calendarRepository: any CalendarRepository,
        eventRepository: any CalendarEventRepository,
        legacyStore: any LegacyCountdownEventChoicesStore,
        titleSettingsRepository: any CountdownTitleSettingsRepository,
        calendarSettingsRepository: any CountdownCalendarSettingsRepository
    ) {
        self.authorizer = authorizer
        self.calendarRepository = calendarRepository
        self.eventRepository = eventRepository
        self.legacyStore = legacyStore
        self.titleSettingsRepository = titleSettingsRepository
        self.calendarSettingsRepository = calendarSettingsRepository
    }

    public func execute() async {
        let legacy = await legacyStore.load()
        guard !legacy.isEmpty else { return }
        let ids = Set(legacy.choices.keys)
        let events: [CalendarEvent.Identity: CalendarEvent]
        let existingCalendars: Set<UserCalendar.Identity>
        do {
            try await authorizer.status().requireFullAccess()
            existingCalendars = Set(try await calendarRepository.calendars().map(\.id))
            events = try await eventRepository.events(withIDs: ids)
        } catch {
            return
        }

        let policy = CountdownTargetPolicy(calendars: await calendarSettingsRepository.load())
        var migrated: [String: Bool] = [:]
        // 以前の形式から消す ID。見つかった予定と、カレンダーがあるのに見つからない（削除された）予定である。
        var settled: Set<CalendarEvent.Identity> = []
        for (id, isTarget) in legacy.choices {
            guard let event = events[id] else {
                if existingCalendars.contains(UserCalendar.Identity(accountID: id.accountID, calendarID: id.calendarID)) {
                    settled.insert(id)
                }
                continue
            }
            settled.insert(id)
            guard policy.canBeTarget(event) else { continue }
            if isTarget && policy.isTargetByDefault(event) { continue }
            migrated[event.title] = (migrated[event.title] ?? true) && isTarget
        }
        guard !settled.isEmpty else { return }
        do {
            try await titleSettingsRepository.update { [migrated] settings in
                for (title, isTarget) in migrated where settings.choice(for: title) == nil {
                    settings.set(title, isTarget: isTarget)
                }
            }
        } catch {
            return
        }
        await legacyStore.remove(settled)
    }
}
