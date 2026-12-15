import Foundation
import BarlunariApplication
import BarlunariDomain
import BarlunariPreviewSupport
import Testing

@Suite struct LoadUpcomingEventsUseCaseTests {
    let accountA = Fixtures.accountA
    let accountB = Fixtures.accountB
    let work = Fixtures.userCalendar("work", hex: "#112233")
    let personal = Fixtures.userCalendar("personal", hex: "#AABBCC")
    let now = SampleData.now

    func makeUseCase(
        status: CalendarAuthorizationStatus = .fullAccess,
        accounts: [UserAccount]? = nil,
        calendars: [UserCalendar]? = nil,
        events: any CalendarEventRepository,
        visibility: CalendarVisibility = CalendarVisibility(),
        settings: CountdownTitleSettings = CountdownTitleSettings(),
        calendarSettings: CountdownCalendarSettings = CountdownCalendarSettings(),
        legacy: LegacyCountdownEventChoices = LegacyCountdownEventChoices()
    ) -> LoadUpcomingEventsUseCase {
        let authorizer = FakeCalendarAccessAuthorizer(status: status)
        let titleRepository = InMemoryCountdownTitleSettingsRepository(settings: settings)
        let calendarSettingsRepository = InMemoryCountdownCalendarSettingsRepository(settings: calendarSettings)
        let calendarRepository = InMemoryCalendarRepository(
            accounts: accounts ?? [accountA], calendars: calendars ?? [work, personal]
        )
        return LoadUpcomingEventsUseCase(
            authorizer: authorizer,
            calendarRepository: calendarRepository,
            eventRepository: events,
            visibilityRepository: InMemoryCalendarVisibilityRepository(visibility: visibility),
            titleSettingsRepository: titleRepository,
            calendarSettingsRepository: calendarSettingsRepository,
            migrateEventChoices: MigrateCountdownEventChoicesUseCase(
                authorizer: authorizer, calendarRepository: calendarRepository, eventRepository: events,
                legacyStore: InMemoryLegacyCountdownEventChoicesStore(choices: legacy),
                titleSettingsRepository: titleRepository, calendarSettingsRepository: calendarSettingsRepository
            ),
            dateProvider: FixedDateProvider()
        )
    }

    @Test(arguments: [CalendarAuthorizationStatus.notDetermined, .denied])
    func 完全アクセスでなければ許可の状態に応じたエラーを投げる(status: CalendarAuthorizationStatus) async {
        let useCase = makeUseCase(status: status, events: RecordingEventRepository())
        await #expect(throws: CalendarAccessError.self) { try await useCase.execute() }
    }

    @Test func カレンダーがなければエラーを投げる() async {
        let useCase = makeUseCase(calendars: [], events: RecordingEventRepository())
        await #expect(throws: CalendarAccessError.noCalendars) { try await useCase.execute() }
    }

    @Test func 現在から48時間の範囲を表示中のカレンダーで取得する() async throws {
        let events = RecordingEventRepository()
        var visibility = CalendarVisibility()
        visibility.hide(personal.id)
        let upcoming = try await makeUseCase(events: events, visibility: visibility).execute()
        #expect(await events.requestedIntervals == [DateInterval(start: now, duration: 48 * 3600)])
        #expect(await events.requestedCalendars == [[work.id]])
        #expect(upcoming.rangeEnd == now.addingTimeInterval(48 * 3600))
    }

    @Test func すべて非表示なら取得せず空を返す() async throws {
        let events = RecordingEventRepository()
        var visibility = CalendarVisibility()
        visibility.hide(contentsOf: [work.id, personal.id])
        let upcoming = try await makeUseCase(events: events, visibility: visibility).execute()
        #expect(upcoming.events.isEmpty)
        #expect(await events.requestedIntervals.isEmpty)
    }

    @Test func 辞退した予定も取得し重複を一つにする() async throws {
        let events = RecordingEventRepository(events: [
            Fixtures.event("declined", calendar: "work", hour: 13, attendance: .declined),
            Fixtures.event("a", calendar: "work", hour: 14, uid: "same"),
            Fixtures.event("b", calendar: "work", account: accountB, hour: 14, uid: "same"),
        ])
        let work2 = Fixtures.userCalendar("work", account: accountB)
        let upcoming = try await makeUseCase(
            accounts: [accountA, accountB], calendars: [work, work2], events: events
        ).execute()
        #expect(upcoming.events.map(\.eventID.rawValue).sorted() == ["a", "declined"])
    }

    @Test func 設定を一緒に返し残り時間の計算に使える() async throws {
        let first = Fixtures.event("first", calendar: "work", hour: 13)
        let second = Fixtures.event("second", calendar: "work", hour: 15)
        var settings = CountdownTitleSettings()
        settings.set(first.title, isTarget: false)
        let upcoming = try await makeUseCase(events: RecordingEventRepository(events: [first, second]), settings: settings)
            .execute()
        #expect(upcoming.policy.titles == settings)
        #expect(upcoming.countdown(at: now)?.remainingMinutes == 180)
    }

    @Test func 含めないカレンダーの予定は数えずタイトルの選択が優先される() async throws {
        let inWork = Fixtures.event("work", calendar: "work", hour: 13)
        let inPersonal = Fixtures.event("personal", calendar: "personal", hour: 15)
        let calendarSettings = CountdownCalendarSettings(excludedCalendars: [work.id])
        let events = RecordingEventRepository(events: [inWork, inPersonal])
        let upcoming = try await makeUseCase(events: events, calendarSettings: calendarSettings).execute()
        #expect(upcoming.policy.calendars == calendarSettings)
        #expect(upcoming.countdown(at: now)?.remainingMinutes == 180)

        var settings = CountdownTitleSettings()
        settings.set(inWork.title, isTarget: true)
        let chosen = try await makeUseCase(events: events, settings: settings, calendarSettings: calendarSettings).execute()
        #expect(chosen.countdown(at: now)?.remainingMinutes == 60)
    }

    @Test func 辞退した予定は設定が対象でも残り時間に数えない() async throws {
        let declined = Fixtures.event("declined", calendar: "work", hour: 13, attendance: .declined)
        let later = Fixtures.event("later", calendar: "work", hour: 15)
        var settings = CountdownTitleSettings()
        settings.set(declined.title, isTarget: true)
        let upcoming = try await makeUseCase(events: RecordingEventRepository(events: [declined, later]), settings: settings)
            .execute()
        #expect(upcoming.countdown(at: now)?.remainingMinutes == 180)
    }

    @Test func 同じタイトルの予定はまとめて数えない() async throws {
        let first = Fixtures.event("first", calendar: "work", hour: 13, title: "朝会")
        let sameTitle = Fixtures.event("same", calendar: "personal", hour: 14, title: "朝会")
        let later = Fixtures.event("later", calendar: "work", hour: 15, title: "朝会の準備")
        var settings = CountdownTitleSettings()
        settings.set("朝会", isTarget: false)
        let upcoming = try await makeUseCase(
            events: RecordingEventRepository(events: [first, sameTitle, later]), settings: settings
        ).execute()
        #expect(upcoming.countdown(at: now)?.remainingMinutes == 180)
    }

    @Test func 判定を作る前に以前の形式の選択をタイトルの選択へ移す() async throws {
        let first = Fixtures.event("first", calendar: "work", hour: 13, title: "朝会")
        let sameTitle = Fixtures.event("same", calendar: "work", hour: 14, title: "朝会")
        let later = Fixtures.event("later", calendar: "work", hour: 15, title: "準備")
        let upcoming = try await makeUseCase(
            events: RecordingEventRepository(events: [first, sameTitle, later]),
            legacy: LegacyCountdownEventChoices(choices: [first.id: false])
        ).execute()
        #expect(upcoming.policy.titles.choices == ["朝会": false])
        #expect(upcoming.countdown(at: now)?.remainingMinutes == 180)
    }
}

@Suite struct SetCountdownTargetUseCaseTests {
    let account = SampleData.googleAccount.id

    func event(_ id: String, title: String? = nil, calendar: String = "work", allDay: Bool = false) -> CalendarEvent {
        let day = try! CalendarDay(year: 2026, month: 10, day: 25)
        return CalendarEvent(
            accountID: account, id: try! EventID(id), calendarID: try! CalendarID(calendar), title: title ?? id,
            schedule: allDay
                ? .allDay(try! DayRange(start: day, end: try! CalendarDay(year: 2026, month: 10, day: 26)))
                : .timed(DateInterval(start: SampleData.now.addingTimeInterval(3600), duration: 3600))
        )
    }

    func calendarSettings(excluding calendar: String? = nil) -> InMemoryCountdownCalendarSettingsRepository {
        InMemoryCountdownCalendarSettingsRepository(settings: CountdownCalendarSettings(
            excludedCalendars: calendar.map { [UserCalendar.Identity(accountID: account, calendarID: try! CalendarID($0))] } ?? []
        ))
    }

    @Test func タイトルを対象外にして保存し同じタイトルの別の予定と別のカレンダーの予定も対象外になる() async throws {
        let repository = InMemoryCountdownTitleSettingsRepository()
        let useCase = SetCountdownTargetUseCase(repository: repository, calendarSettingsRepository: calendarSettings())
        try await useCase.execute(event: event("a", title: "朝会"), isTarget: false)
        let policy = CountdownTargetPolicy(titles: await repository.load())
        #expect(await repository.load().choices == ["朝会": false])
        #expect(!policy.isTarget(event("a", title: "朝会")))
        #expect(!policy.isTarget(event("next", title: "朝会")))
        #expect(!policy.isTarget(event("other", title: "朝会", calendar: "personal")))
    }

    @Test func タイトルの一部が同じ予定と末尾に空白があるタイトルと大文字小文字が違うタイトルは対象のまま() async throws {
        let repository = InMemoryCountdownTitleSettingsRepository()
        let useCase = SetCountdownTargetUseCase(repository: repository, calendarSettingsRepository: calendarSettings())
        try await useCase.execute(event: event("a", title: "Standup"), isTarget: false)
        let policy = CountdownTargetPolicy(titles: await repository.load())
        for title in ["Standup の準備", "Standup ", "standup", "Stand"] {
            #expect(policy.isTarget(event("x", title: title)), "「\(title)」は対象のまま")
        }
    }

    @Test func 正準等価なタイトルは同じタイトルとして保存する() async throws {
        let repository = InMemoryCountdownTitleSettingsRepository()
        let useCase = SetCountdownTargetUseCase(repository: repository, calendarSettingsRepository: calendarSettings())
        try await useCase.execute(event: event("a", title: "\u{00E9}"), isTarget: false)
        try await useCase.execute(event: event("b", title: "e\u{0301}"), isTarget: false)
        #expect(await repository.load().choices.count == 1)
        #expect(!CountdownTargetPolicy(titles: await repository.load()).isTarget(event("c", title: "e\u{0301}")))
    }

    @Test func 既定と同じ値を選ぶと選択が消える() async throws {
        let repository = InMemoryCountdownTitleSettingsRepository()
        let useCase = SetCountdownTargetUseCase(repository: repository, calendarSettingsRepository: calendarSettings())
        try await useCase.execute(event: event("a", title: "朝会"), isTarget: false)
        try await useCase.execute(event: event("a", title: "朝会"), isTarget: true)
        #expect(await repository.load() == CountdownTitleSettings())
    }

    @Test func 含めないカレンダーの予定は対象を選ぶと保存し外すと消す() async throws {
        let repository = InMemoryCountdownTitleSettingsRepository()
        let useCase = SetCountdownTargetUseCase(repository: repository, calendarSettingsRepository: calendarSettings(excluding: "work"))
        try await useCase.execute(event: event("a", title: "朝会"), isTarget: false)
        #expect(await repository.load() == CountdownTitleSettings())
        try await useCase.execute(event: event("a", title: "朝会"), isTarget: true)
        #expect(await repository.load().choices == ["朝会": true])
        try await useCase.execute(event: event("a", title: "朝会"), isTarget: false)
        #expect(await repository.load() == CountdownTitleSettings())
    }

    @Test func 終日の予定は何も保存せず対象外のまま() async throws {
        let repository = InMemoryCountdownTitleSettingsRepository()
        let useCase = SetCountdownTargetUseCase(repository: repository, calendarSettingsRepository: calendarSettings())
        try await useCase.execute(event: event("a", title: "朝会", allDay: true), isTarget: true)
        #expect(await repository.load() == CountdownTitleSettings())
        #expect(!CountdownTargetPolicy().isTarget(event("a", title: "朝会", allDay: true)))
    }

    @Test func 保存に失敗したら投げて変更を保存しない() async {
        struct SaveFailure: Error {}
        let repository = InMemoryCountdownTitleSettingsRepository(error: SaveFailure())
        let useCase = SetCountdownTargetUseCase(repository: repository, calendarSettingsRepository: calendarSettings())
        await #expect(throws: SaveFailure.self) {
            try await useCase.execute(event: event("a"), isTarget: false)
        }
        #expect(await repository.load() == CountdownTitleSettings())
    }

    @Test func 読み込みは保存した設定を返す() async {
        var initial = CountdownTitleSettings()
        initial.set("朝会", isTarget: false)
        let excluded = CountdownCalendarSettings(excludedCalendars: [
            UserCalendar.Identity(accountID: account, calendarID: try! CalendarID("work")),
        ])
        let authorizer = FakeCalendarAccessAuthorizer(status: .fullAccess)
        let titles = InMemoryCountdownTitleSettingsRepository(settings: initial)
        let useCase = LoadCountdownTargetPolicyUseCase(
            titleSettingsRepository: titles,
            calendarSettingsRepository: InMemoryCountdownCalendarSettingsRepository(settings: excluded),
            migrateEventChoices: MigrateCountdownEventChoicesUseCase(
                authorizer: authorizer, calendarRepository: InMemoryCalendarRepository(),
                eventRepository: InMemoryCalendarEventRepository(events: []),
                legacyStore: InMemoryLegacyCountdownEventChoicesStore(), titleSettingsRepository: titles,
                calendarSettingsRepository: InMemoryCountdownCalendarSettingsRepository(settings: excluded)
            )
        )
        #expect(await useCase.execute() == CountdownTargetPolicy(titles: initial, calendars: excluded))
    }

    @Test func 読み込みの前に以前の形式の選択を移す() async {
        let old = event("old", title: "朝会")
        let titles = InMemoryCountdownTitleSettingsRepository()
        let useCase = LoadCountdownTargetPolicyUseCase(
            titleSettingsRepository: titles,
            calendarSettingsRepository: InMemoryCountdownCalendarSettingsRepository(),
            migrateEventChoices: MigrateCountdownEventChoicesUseCase(
                authorizer: FakeCalendarAccessAuthorizer(status: .fullAccess),
                calendarRepository: InMemoryCalendarRepository(
                    accounts: [SampleData.googleAccount],
                    calendars: [Fixtures.userCalendar("work", account: SampleData.googleAccount)]
                ),
                eventRepository: InMemoryCalendarEventRepository(events: [old]),
                legacyStore: InMemoryLegacyCountdownEventChoicesStore(choices: LegacyCountdownEventChoices(choices: [old.id: false])),
                titleSettingsRepository: titles,
                calendarSettingsRepository: InMemoryCountdownCalendarSettingsRepository()
            )
        )
        let policy = await useCase.execute()
        #expect(!policy.isTarget(event("other", title: "朝会")))
    }
}

@Suite struct RemoveCountdownTitleChoiceUseCaseTests {
    @Test func タイトルの選択を消すとそのタイトルの予定が対象に戻る() async throws {
        var initial = CountdownTitleSettings()
        initial.set("朝会", isTarget: false)
        initial.set("定例", isTarget: false)
        let repository = InMemoryCountdownTitleSettingsRepository(settings: initial)
        try await RemoveCountdownTitleChoiceUseCase(repository: repository).execute(title: "朝会")
        let loaded = await repository.load()
        #expect(loaded.excludedTitles == ["定例"])
        let event = CalendarEvent(
            accountID: SampleData.googleAccount.id, id: try EventID("a"), calendarID: try CalendarID("work"), title: "朝会",
            schedule: .timed(DateInterval(start: SampleData.now.addingTimeInterval(3600), duration: 3600))
        )
        #expect(CountdownTargetPolicy(titles: loaded).isTarget(event))
    }

    @Test func 保存に失敗したら投げて変更を保存しない() async {
        struct SaveFailure: Error {}
        var initial = CountdownTitleSettings()
        initial.set("朝会", isTarget: false)
        let repository = InMemoryCountdownTitleSettingsRepository(settings: initial, error: SaveFailure())
        await #expect(throws: SaveFailure.self) {
            try await RemoveCountdownTitleChoiceUseCase(repository: repository).execute(title: "朝会")
        }
        #expect(await repository.load() == initial)
    }
}

@Suite struct MigrateCountdownEventChoicesUseCaseTests {
    let account = Fixtures.accountA
    let work = Fixtures.userCalendar("work", hex: "#112233")
    let personal = Fixtures.userCalendar("personal", hex: "#AABBCC")

    struct TitleLookupFailure: Error {}

    /// 移行の入力と保存先を組み立てる。`legacy` は予定の ID と対象にするかの組。
    func make(
        status: CalendarAuthorizationStatus = .fullAccess,
        events: [CalendarEvent],
        legacy: [(CalendarEvent, Bool)],
        titles: CountdownTitleSettings = CountdownTitleSettings(),
        calendarSettings: CountdownCalendarSettings = CountdownCalendarSettings(),
        calendars: [UserCalendar]? = nil,
        calendarError: (any Error)? = nil,
        lookupError: (any Error)? = nil
    ) -> (
        useCase: MigrateCountdownEventChoicesUseCase,
        titles: InMemoryCountdownTitleSettingsRepository,
        legacy: InMemoryLegacyCountdownEventChoicesStore
    ) {
        let titleRepository = InMemoryCountdownTitleSettingsRepository(settings: titles)
        let legacyStore = InMemoryLegacyCountdownEventChoicesStore(
            choices: LegacyCountdownEventChoices(choices: Dictionary(uniqueKeysWithValues: legacy.map { ($0.0.id, $0.1) }))
        )
        let useCase = MigrateCountdownEventChoicesUseCase(
            authorizer: FakeCalendarAccessAuthorizer(status: status),
            calendarRepository: InMemoryCalendarRepository(
                accounts: [account], calendars: calendars ?? [work, personal], error: calendarError
            ),
            eventRepository: InMemoryCalendarEventRepository(events: events, error: lookupError),
            legacyStore: legacyStore,
            titleSettingsRepository: titleRepository,
            calendarSettingsRepository: InMemoryCountdownCalendarSettingsRepository(settings: calendarSettings)
        )
        return (useCase, titleRepository, legacyStore)
    }

    func event(_ id: String, title: String, calendar: String = "work") -> CalendarEvent {
        Fixtures.event(id, calendar: calendar, hour: 13, title: title)
    }

    @Test func 対象外にした予定のタイトルが対象外になり同じタイトルの予定も対象外のまま() async {
        let a = event("a", title: "朝会")
        let sameTitle = event("b", title: "朝会", calendar: "personal")
        let m = make(events: [a, sameTitle], legacy: [(a, false)])
        await m.useCase.execute()
        let loaded = await m.titles.load()
        #expect(loaded.choices == ["朝会": false])
        let policy = CountdownTargetPolicy(titles: loaded)
        #expect(!policy.isTarget(a))
        #expect(!policy.isTarget(sameTitle))
        #expect(!policy.isTarget(event("next", title: "朝会")))
    }

    @Test func 外れていた予定が対象に戻らず別のタイトルは対象のまま() async {
        let off = event("off", title: "朝会")
        let other = event("other", title: "朝会の準備")
        let m = make(events: [off, other], legacy: [(off, false)])
        await m.useCase.execute()
        let policy = CountdownTargetPolicy(titles: await m.titles.load())
        #expect(!policy.isTarget(off))
        #expect(policy.isTarget(other))
    }

    @Test func 同じタイトルに対象外と対象があれば対象外を採る() async {
        let off = event("off", title: "朝会")
        let on = event("on", title: "朝会")
        let m = make(events: [off, on], legacy: [(on, true), (off, false)])
        await m.useCase.execute()
        #expect(await m.titles.load().choices == ["朝会": false])
    }

    @Test func 含めるカレンダーの予定の対象は移さず含めないカレンダーの同じタイトルの予定は対象外のまま() async {
        let on = event("on", title: "朝会", calendar: "work")
        let excludedCalendarEvent = event("other", title: "朝会", calendar: "personal")
        let m = make(
            events: [on, excludedCalendarEvent], legacy: [(on, true)],
            calendarSettings: CountdownCalendarSettings(excludedCalendars: [personal.id])
        )
        await m.useCase.execute()
        let loaded = await m.titles.load()
        #expect(loaded == CountdownTitleSettings())
        let policy = CountdownTargetPolicy(titles: loaded, calendars: CountdownCalendarSettings(excludedCalendars: [personal.id]))
        #expect(!policy.isTarget(excludedCalendarEvent))
        #expect(await m.legacy.load().isEmpty)
    }

    @Test func 含めないカレンダーの予定の対象は移り同じタイトルの予定が対象になる() async {
        let on = event("on", title: "朝会", calendar: "personal")
        let sameTitle = event("same", title: "朝会", calendar: "personal")
        let calendars = CountdownCalendarSettings(excludedCalendars: [personal.id])
        let m = make(events: [on, sameTitle], legacy: [(on, true)], calendarSettings: calendars)
        await m.useCase.execute()
        let loaded = await m.titles.load()
        #expect(loaded.choices == ["朝会": true])
        #expect(CountdownTargetPolicy(titles: loaded, calendars: calendars).isTarget(sameTitle))
        #expect(await m.legacy.load().isEmpty)
    }

    @Test func 含めないカレンダーの予定の対象外もそのまま移す() async {
        let off = event("off", title: "朝会", calendar: "personal")
        let m = make(
            events: [off], legacy: [(off, false)],
            calendarSettings: CountdownCalendarSettings(excludedCalendars: [personal.id])
        )
        await m.useCase.execute()
        #expect(await m.titles.load().choices == ["朝会": false])
    }

    @Test func 終日の予定の選択は移さず同じタイトルの時刻付きの予定は対象のまま() async throws {
        let day = try CalendarDay(year: 2026, month: 10, day: 25)
        let allDay = CalendarEvent(
            accountID: account.id, id: try EventID("all"), calendarID: try CalendarID("work"), title: "朝会",
            schedule: .allDay(try DayRange(start: day, end: try CalendarDay(year: 2026, month: 10, day: 26)))
        )
        let timed = event("timed", title: "朝会")
        for isTarget in [false, true] {
            let m = make(events: [allDay, timed], legacy: [(allDay, isTarget)])
            await m.useCase.execute()
            let loaded = await m.titles.load()
            #expect(loaded == CountdownTitleSettings())
            #expect(CountdownTargetPolicy(titles: loaded).isTarget(timed))
            #expect(await m.legacy.load().isEmpty)
        }
    }

    @Test func 既定で対象の予定の対象だけがあるタイトルは対象外と対象が混ざっても対象外を採る() async {
        let off = event("off", title: "朝会")
        let redundantOn = event("on", title: "朝会")
        let m = make(events: [off, redundantOn], legacy: [(off, false), (redundantOn, true)])
        await m.useCase.execute()
        #expect(await m.titles.load().choices == ["朝会": false])
    }

    @Test func タイトルの選択がすでにあるタイトルは上書きしない() async {
        let off = event("off", title: "朝会")
        let m = make(events: [off], legacy: [(off, false)], titles: CountdownTitleSettings(choices: ["朝会": true]))
        await m.useCase.execute()
        #expect(await m.titles.load().choices == ["朝会": true])
        #expect(await m.legacy.load().isEmpty)
    }

    @Test func 見つからない予定の選択は捨てて移した選択と一緒に以前の形式から消す() async {
        let found = event("found", title: "朝会")
        let missing = event("missing", title: "消えた予定")
        let m = make(events: [found], legacy: [(found, false), (missing, false)])
        await m.useCase.execute()
        #expect(await m.titles.load().choices == ["朝会": false])
        #expect(await m.legacy.load().isEmpty)
        #expect(await m.legacy.removedIDs == [[found.id, missing.id]])
    }

    @Test func カレンダーが1つも返らないときは以前の形式をすべて残しタイトルの選択も作らない() async {
        let a = event("a", title: "朝会")
        let b = event("b", title: "定例", calendar: "personal")
        let m = make(events: [], legacy: [(a, false), (b, false)], calendars: [])
        await m.useCase.execute()
        #expect(await m.titles.load() == CountdownTitleSettings())
        #expect(await m.legacy.load().choices == [a.id: false, b.id: false])
        #expect(await m.legacy.removedIDs.isEmpty)
    }

    @Test func 予定のカレンダーが一覧にないときはその予定の選択だけ残しほかの予定は移す() async {
        let found = event("found", title: "朝会")
        let inList = event("in-list-missing", title: "消えた予定")
        let notInList = event("not-in-list", title: "別の予定", calendar: "personal")
        let m = make(
            events: [found], legacy: [(found, false), (inList, false), (notInList, false)],
            calendars: [work]
        )
        await m.useCase.execute()
        #expect(await m.titles.load().choices == ["朝会": false])
        #expect(await m.legacy.load().choices == [notInList.id: false])
        #expect(await m.legacy.removedIDs == [[found.id, inList.id]])
    }

    @Test func 予定のカレンダーが一覧にあって予定がなければ捨てる() async {
        let missing = event("missing", title: "消えた予定")
        let m = make(events: [], legacy: [(missing, false)], calendars: [work])
        await m.useCase.execute()
        #expect(await m.titles.load() == CountdownTitleSettings())
        #expect(await m.legacy.load().isEmpty)
    }

    @Test func カレンダーの一覧を取得できなければ以前の形式を残して何もしない() async {
        struct CalendarFailure: Error {}
        let a = event("a", title: "朝会")
        let m = make(events: [a], legacy: [(a, false)], calendarError: CalendarFailure())
        await m.useCase.execute()
        #expect(await m.titles.load() == CountdownTitleSettings())
        #expect(await m.legacy.load().choices == [a.id: false])
        #expect(await m.legacy.removedIDs.isEmpty)
    }

    @Test func 以前の形式が空なら何もしない() async {
        let m = make(events: [event("a", title: "朝会")], legacy: [])
        await m.useCase.execute()
        #expect(await m.titles.updateCount == 0)
        #expect(await m.legacy.removedIDs.isEmpty)
    }

    @Test(arguments: [CalendarAuthorizationStatus.notDetermined, .denied])
    func 完全アクセスでなければ以前の形式を残して何もしない(status: CalendarAuthorizationStatus) async {
        let a = event("a", title: "朝会")
        let m = make(status: status, events: [a], legacy: [(a, false)])
        await m.useCase.execute()
        #expect(await m.titles.load() == CountdownTitleSettings())
        #expect(await m.legacy.load().choices == [a.id: false])
        #expect(await m.legacy.removedIDs.isEmpty)
    }

    @Test func タイトルを引く処理が投げたら以前の形式を残して何もしない() async {
        let a = event("a", title: "朝会")
        let m = make(events: [a], legacy: [(a, false)], lookupError: TitleLookupFailure())
        await m.useCase.execute()
        #expect(await m.titles.load() == CountdownTitleSettings())
        #expect(await m.legacy.load().choices == [a.id: false])
        #expect(await m.legacy.removedIDs.isEmpty)
    }

    @Test func タイトルの保存に失敗したら以前の形式を残す() async {
        struct SaveFailure: Error {}
        let a = event("a", title: "朝会")
        let titleRepository = InMemoryCountdownTitleSettingsRepository(error: SaveFailure())
        let legacyStore = InMemoryLegacyCountdownEventChoicesStore(
            choices: LegacyCountdownEventChoices(choices: [a.id: false])
        )
        let useCase = MigrateCountdownEventChoicesUseCase(
            authorizer: FakeCalendarAccessAuthorizer(status: .fullAccess),
            calendarRepository: InMemoryCalendarRepository(accounts: [account], calendars: [work, personal]),
            eventRepository: InMemoryCalendarEventRepository(events: [a]),
            legacyStore: legacyStore, titleSettingsRepository: titleRepository,
            calendarSettingsRepository: InMemoryCountdownCalendarSettingsRepository()
        )
        await useCase.execute()
        #expect(await legacyStore.load().choices == [a.id: false])
    }

    @Test func 設定の一覧を読む前にも移行する() async {
        let off = event("off", title: "朝会")
        let titles = InMemoryCountdownTitleSettingsRepository()
        let legacyStore = InMemoryLegacyCountdownEventChoicesStore(
            choices: LegacyCountdownEventChoices(choices: [off.id: false])
        )
        let migrate = MigrateCountdownEventChoicesUseCase(
            authorizer: FakeCalendarAccessAuthorizer(status: .fullAccess),
            calendarRepository: InMemoryCalendarRepository(accounts: [account], calendars: [work, personal]),
            eventRepository: InMemoryCalendarEventRepository(events: [off]),
            legacyStore: legacyStore, titleSettingsRepository: titles,
            calendarSettingsRepository: InMemoryCountdownCalendarSettingsRepository()
        )
        let loaded = await LoadCountdownTitleSettingsUseCase(repository: titles, migrateEventChoices: migrate).execute()
        #expect(loaded.excludedTitles == ["朝会"])
        #expect(await legacyStore.load().isEmpty)
    }

    @Test func 移行は繰り返しても結果が変わらない() async {
        let a = event("a", title: "朝会")
        let m = make(events: [a], legacy: [(a, false)])
        await m.useCase.execute()
        await m.useCase.execute()
        #expect(await m.titles.load().choices == ["朝会": false])
        #expect(await m.titles.updateCount == 1)
    }

    @Test func 終日の予定は移行しても対象外のまま() async throws {
        let day = try CalendarDay(year: 2026, month: 10, day: 25)
        let allDay = CalendarEvent(
            accountID: account.id, id: try EventID("all"), calendarID: try CalendarID("work"), title: "出張",
            schedule: .allDay(try DayRange(start: day, end: try CalendarDay(year: 2026, month: 10, day: 26)))
        )
        let m = make(events: [allDay], legacy: [(allDay, true)])
        await m.useCase.execute()
        #expect(!CountdownTargetPolicy(titles: await m.titles.load()).isTarget(allDay))
    }
}

@Suite struct SetCountdownCalendarIncludedUseCaseTests {
    let calendar = UserCalendar.Identity(accountID: SampleData.googleAccount.id, calendarID: try! CalendarID("work"))

    @Test func 含めないにも含めるにも切り替えて保存できる() async throws {
        let repository = InMemoryCountdownCalendarSettingsRepository()
        let useCase = SetCountdownCalendarIncludedUseCase(repository: repository)
        try await useCase.execute(calendar: calendar, isIncluded: false)
        #expect(await repository.load().excludedCalendars == [calendar])
        try await useCase.execute(calendar: calendar, isIncluded: true)
        #expect(await repository.load().excludedCalendars.isEmpty)
    }

    @Test func カレンダーの設定を変えてもタイトルの選択は変わらない() async throws {
        var chosen = CountdownTitleSettings()
        chosen.set("朝会", isTarget: false)
        let events = InMemoryCountdownTitleSettingsRepository(settings: chosen)
        let useCase = SetCountdownCalendarIncludedUseCase(repository: InMemoryCountdownCalendarSettingsRepository())
        try await useCase.execute(calendar: calendar, isIncluded: false)
        try await useCase.execute(calendar: calendar, isIncluded: true)
        #expect(await events.load() == chosen)
    }

    @Test func 保存に失敗したら投げて変更を保存しない() async {
        struct SaveFailure: Error {}
        let repository = InMemoryCountdownCalendarSettingsRepository(error: SaveFailure())
        let useCase = SetCountdownCalendarIncludedUseCase(repository: repository)
        await #expect(throws: SaveFailure.self) {
            try await useCase.execute(calendar: calendar, isIncluded: false)
        }
        #expect(await repository.load() == CountdownCalendarSettings())
    }

    @Test func 読み込みは保存した設定を返す() async {
        let initial = CountdownCalendarSettings(excludedCalendars: [calendar])
        let useCase = LoadCountdownCalendarSettingsUseCase(repository: InMemoryCountdownCalendarSettingsRepository(settings: initial))
        #expect(await useCase.execute() == initial)
    }
}
