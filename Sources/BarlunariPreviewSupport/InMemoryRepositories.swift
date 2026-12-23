import Foundation
import BarlunariApplication
import BarlunariDomain
import Synchronization

/// 失敗を注入できるインメモリのリポジトリ群。`error` を設定すると、取得系の呼び出しがそのエラーで失敗する。
public struct InMemoryCalendarRepository: CalendarRepository {
    private let storedAccounts: [UserAccount]
    private let items: [UserCalendar]
    private let error: (any Error)?

    public init(
        accounts: [UserAccount] = SampleData.accounts,
        calendars: [UserCalendar] = SampleData.calendars,
        error: (any Error)? = nil
    ) {
        self.storedAccounts = accounts
        self.items = calendars
        self.error = error
    }

    public func accounts() async throws -> [UserAccount] {
        if let error { throw error }
        return storedAccounts
    }

    public func calendars() async throws -> [UserCalendar] {
        if let error { throw error }
        return items
    }
}

public struct InMemoryCalendarEventRepository: CalendarEventRepository {
    private let items: [CalendarEvent]
    private let error: (any Error)?

    public init(events: [CalendarEvent] = SampleData.events, error: (any Error)? = nil) {
        self.items = events
        self.error = error
    }

    public func events(withIDs ids: Set<CalendarEvent.Identity>) async throws -> [CalendarEvent.Identity: CalendarEvent] {
        if let error { throw error }
        var found: [CalendarEvent.Identity: CalendarEvent] = [:]
        for event in items where ids.contains(event.id) { found[event.id] = event }
        return found
    }

    public func events(in interval: DateInterval, calendars: Set<UserCalendar.Identity>) async throws -> [CalendarEvent] {
        if let error { throw error }
        return items.filter { event in
            guard calendars.contains(event.calendarIdentity) else { return false }
            switch event.schedule {
            case .allDay(let range):
                let eventInterval = range.dateInterval(calendar: SampleData.calendar)
                return eventInterval.start < interval.end && eventInterval.end > interval.start
            case .timed(let eventInterval):
                return eventInterval.start < interval.end
                    && (eventInterval.end > interval.start || eventInterval.duration == 0 && eventInterval.start >= interval.start)
            }
        }
    }
}

public actor InMemoryCalendarVisibilityRepository: CalendarVisibilityRepository {
    private var visibility: CalendarVisibility

    public init(visibility: CalendarVisibility = CalendarVisibility()) {
        self.visibility = visibility
    }

    public func load() async -> CalendarVisibility { visibility }
    public func update(_ body: @Sendable (inout CalendarVisibility) -> Void) async { body(&visibility) }
}

/// 保存した値を記録するインメモリの表示モードの保存先。
public final class InMemoryDisplayModeStore: DisplayModeStore {
    private struct State {
        var mode: CalendarDisplayMode?
        var savedModes: [CalendarDisplayMode] = []
    }

    private let state: Mutex<State>

    public init(mode: CalendarDisplayMode? = nil) {
        state = Mutex(State(mode: mode))
    }

    public func load() -> CalendarDisplayMode? { state.withLock { $0.mode } }

    public func save(_ mode: CalendarDisplayMode) {
        state.withLock {
            $0.mode = mode
            $0.savedModes.append(mode)
        }
    }

    /// `save` で保存したモードを、呼ばれた順に並べたもの。初期値は含まない。
    public var savedModes: [CalendarDisplayMode] { state.withLock { $0.savedModes } }
}

/// 保存した値を記録するインメモリの「辞退した予定を一覧と日の欄に表示」の保存先。
public final class InMemoryShowDeclinedEventsStore: ShowDeclinedEventsStore {
    private struct State {
        var value: Bool?
        var savedValues: [Bool] = []
    }

    private let state: Mutex<State>

    public init(value: Bool? = nil) {
        state = Mutex(State(value: value))
    }

    public func load() -> Bool? { state.withLock { $0.value } }

    public func save(_ show: Bool) {
        state.withLock {
            $0.value = show
            $0.savedValues.append(show)
        }
    }

    /// `save` で保存した値を、呼ばれた順に並べたもの。初期値は含まない。
    public var savedValues: [Bool] { state.withLock { $0.savedValues } }
}

/// 保存した値を記録するインメモリの「週の始まり」の保存先。`nil` はシステムの設定に従うことを表す。
public final class InMemoryFirstWeekdayStore: FirstWeekdayStore {
    private struct State {
        var value: Weekday?
        var savedValues: [Weekday?] = []
    }

    private let state: Mutex<State>

    public init(value: Weekday? = nil) {
        state = Mutex(State(value: value))
    }

    public func load() -> Weekday? { state.withLock { $0.value } }

    public func save(_ weekday: Weekday?) {
        state.withLock {
            $0.value = weekday
            $0.savedValues.append(weekday)
        }
    }

    /// `save` で保存した値を、呼ばれた順に並べたもの。初期値は含まない。`nil` は保存を消した呼び出し。
    public var savedValues: [Weekday?] { state.withLock { $0.savedValues } }
}

/// サーバーにだけある予定を持てるインメモリの予定リポジトリ。
///
/// `stageRemote(_:)` で足した予定は、`pullRemote()` が呼ばれるまでローカルに届かず、取得にも含まれない。
/// 取得の回数は `fetchCount` に数える。
public final class SyncableEventRepository: CalendarEventRepository {
    private struct State {
        var local: [CalendarEvent]
        var remote: [CalendarEvent] = []
        var fetchCount = 0
    }

    private let state: Mutex<State>

    public init(events: [CalendarEvent] = SampleData.events) {
        state = Mutex(State(local: events))
    }

    /// サーバーにだけある予定を足す。ローカルには届かない。
    public func stageRemote(_ event: CalendarEvent) {
        state.withLock { $0.remote.append(event) }
    }

    /// サーバーの予定をローカルに取り込む。取り込んだ予定があれば `true`。
    @discardableResult
    public func pullRemote() -> Bool {
        state.withLock { state in
            guard !state.remote.isEmpty else { return false }
            state.local += state.remote
            state.remote = []
            return true
        }
    }

    /// 予定の自分の出欠を変える。回答が保存されたことの再現に使う。予定がなければ何もしない。
    public func setAttendance(_ response: AttendanceResponse, of id: CalendarEvent.Identity) {
        state.withLock { state in
            guard let index = state.local.firstIndex(where: { $0.id == id }) else { return }
            state.local[index] = state.local[index].responded(with: response)
        }
    }

    public func events(withIDs ids: Set<CalendarEvent.Identity>) async throws -> [CalendarEvent.Identity: CalendarEvent] {
        let local = state.withLock { $0.local }
        return try await InMemoryCalendarEventRepository(events: local).events(withIDs: ids)
    }

    /// `events(in:calendars:)` が呼ばれた回数。
    public var fetchCount: Int { state.withLock { $0.fetchCount } }

    public func events(in interval: DateInterval, calendars: Set<UserCalendar.Identity>) async throws -> [CalendarEvent] {
        let local = state.withLock { state in
            state.fetchCount += 1
            return state.local
        }
        return try await InMemoryCalendarEventRepository(events: local).events(in: interval, calendars: calendars)
    }
}

/// 保存を失敗させられるインメモリの残り時間の対象の、タイトルごとの設定の保存先。`setFailure(_:)` で失敗させると、`update` は変更を保存せずに投げる。
public actor InMemoryCountdownTitleSettingsRepository: CountdownTitleSettingsRepository {
    private var settings: CountdownTitleSettings
    private var failure: (any Error)?
    /// 成功した `update` の回数。
    public private(set) var updateCount = 0

    public init(settings: CountdownTitleSettings = CountdownTitleSettings(), error: (any Error)? = nil) {
        self.settings = settings
        self.failure = error
    }

    /// 以後の `update` を `error` で失敗させる。`nil` で元に戻す。
    public func setFailure(_ error: (any Error)?) { failure = error }

    public func load() async -> CountdownTitleSettings { settings }

    public func update(_ body: @Sendable (inout CountdownTitleSettings) -> Void) async throws {
        if let failure { throw failure }
        body(&settings)
        updateCount += 1
    }
}

/// 保存を失敗させられるインメモリの、残り時間に含めないカレンダーの設定の保存先。`setFailure(_:)` で失敗させると、`update` は変更を保存せずに投げる。
public actor InMemoryCountdownCalendarSettingsRepository: CountdownCalendarSettingsRepository {
    private var settings: CountdownCalendarSettings
    private var failure: (any Error)?
    /// 成功した `update` の回数。
    public private(set) var updateCount = 0

    public init(settings: CountdownCalendarSettings = CountdownCalendarSettings(), error: (any Error)? = nil) {
        self.settings = settings
        self.failure = error
    }

    /// 以後の `update` を `error` で失敗させる。`nil` で元に戻す。
    public func setFailure(_ error: (any Error)?) { failure = error }

    public func load() async -> CountdownCalendarSettings { settings }

    public func update(_ body: @Sendable (inout CountdownCalendarSettings) -> Void) async throws {
        if let failure { throw failure }
        body(&settings)
        updateCount += 1
    }
}

/// 以前の形式の予定ごとの選択を持つインメモリの保存先。`remove` を呼ばれた回数と、消された ID を記録する。
public actor InMemoryLegacyCountdownEventChoicesStore: LegacyCountdownEventChoicesStore {
    private var choices: LegacyCountdownEventChoices
    /// `remove` で渡された ID を、呼ばれた順に並べたもの。
    public private(set) var removedIDs: [Set<CalendarEvent.Identity>] = []

    public init(choices: LegacyCountdownEventChoices = LegacyCountdownEventChoices()) {
        self.choices = choices
    }

    public func load() async -> LegacyCountdownEventChoices { choices }

    public func remove(_ ids: Set<CalendarEvent.Identity>) async {
        removedIDs.append(ids)
        choices = LegacyCountdownEventChoices(choices: choices.choices.filter { !ids.contains($0.key) })
    }
}
