import Foundation
import BarlunariApplication
import BarlunariDomain
import Testing
@testable import BarlunariInfrastructure

/// 一意の suiteName の `UserDefaults` を作り、テスト後に消す。
private func withIsolatedDefaults<T>(_ body: (UserDefaults) async throws -> T) async rethrows -> T {
    let suiteName = "barlunari.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }
    return try await body(defaults)
}

@Suite struct UserDefaultsLegacyCountdownEventChoicesStoreTests {
    private let targetsKey = UserDefaultsLegacyCountdownEventChoicesStore.targetsKey
    private let exclusionsKey = UserDefaultsLegacyCountdownEventChoicesStore.exclusionsKey

    private func identity(_ account: AccountID, _ event: String, calendar: String = "work") throws -> CalendarEvent.Identity {
        CalendarEvent.Identity(accountID: account, calendarID: try CalendarID(calendar), eventID: try EventID(event))
    }

    private func targets(_ records: [(event: String, isTarget: Bool)]) -> Data {
        let items = records.map {
            #"{"accountID":"\#(TestAccount.a.id.rawValue)","calendarID":"work","eventID":"\#($0.event)","isTarget":\#($0.isTarget)}"#
        }
        return Data("[\(items.joined(separator: ","))]".utf8)
    }

    @Test func 保存がなければ空() async {
        await withIsolatedDefaults { defaults in
            #expect(await UserDefaultsLegacyCountdownEventChoicesStore(defaults: defaults).load().isEmpty)
        }
    }

    @Test func 対象と対象外の両方の選択を読む() async throws {
        let on = try identity(TestAccount.a.id, "event-on")
        let off = try identity(TestAccount.a.id, "event-off")
        await withIsolatedDefaults { defaults in
            defaults.set(targets([("event-on", true), ("event-off", false)]), forKey: targetsKey)
            let loaded = await UserDefaultsLegacyCountdownEventChoicesStore(defaults: defaults).load()
            #expect(loaded.choices == [on: true, off: false])
        }
    }

    @Test func 同じ予定IDでもアカウントとカレンダーごとに別の予定として読む() async throws {
        let a = try identity(TestAccount.a.id, "event-1")
        let other = try identity(TestAccount.a.id, "event-1", calendar: "personal")
        let data = Data(
            #"[{"accountID":"\#(TestAccount.a.id.rawValue)","calendarID":"work","eventID":"event-1","isTarget":false},{"accountID":"\#(TestAccount.a.id.rawValue)","calendarID":"personal","eventID":"event-1","isTarget":true}]"#.utf8
        )
        await withIsolatedDefaults { defaults in
            defaults.set(data, forKey: targetsKey)
            #expect(await UserDefaultsLegacyCountdownEventChoicesStore(defaults: defaults).load().choices == [a: false, other: true])
        }
    }

    @Test func 壊れた項目は読み飛ばす() async {
        await withIsolatedDefaults { defaults in
            defaults.set(Data("not json".utf8), forKey: targetsKey)
            #expect(await UserDefaultsLegacyCountdownEventChoicesStore(defaults: defaults).load().isEmpty)
            defaults.set(
                Data(#"[{"accountID":"","calendarID":"x","eventID":"e","isTarget":true},{"accountID":"a","calendarID":"y","eventID":"e2","isTarget":false}]"#.utf8),
                forKey: targetsKey
            )
            let loaded = await UserDefaultsLegacyCountdownEventChoicesStore(defaults: defaults).load()
            #expect(loaded.choices.keys.map(\.eventID.rawValue) == ["e2"])
        }
    }

    @Test func 対象から外した予定のキーを対象外の選択として読み書き換えない() async throws {
        let id = try identity(TestAccount.a.id, "event-1")
        let exclusions = #"[{"accountID":"\#(TestAccount.a.id.rawValue)","calendarID":"work","eventID":"event-1","start":800000000.5},{"accountID":"","calendarID":"x","eventID":"e","start":1}]"#
        await withIsolatedDefaults { defaults in
            defaults.set(Data(exclusions.utf8), forKey: exclusionsKey)
            #expect(await UserDefaultsLegacyCountdownEventChoicesStore(defaults: defaults).load().choices == [id: false])
            #expect(defaults.data(forKey: exclusionsKey) != nil)
        }
    }

    @Test func 予定ごとの選択のキーがあれば対象から外した予定のキーは読まない() async throws {
        let id = try identity(TestAccount.a.id, "new")
        let exclusions = #"[{"accountID":"\#(TestAccount.a.id.rawValue)","calendarID":"work","eventID":"old","start":1}]"#
        await withIsolatedDefaults { defaults in
            defaults.set(targets([("new", true)]), forKey: targetsKey)
            defaults.set(Data(exclusions.utf8), forKey: exclusionsKey)
            #expect(await UserDefaultsLegacyCountdownEventChoicesStore(defaults: defaults).load().choices == [id: true])
        }
    }

    @Test func 移した予定だけを消して残りを残す() async throws {
        let moved = try identity(TestAccount.a.id, "moved")
        let kept = try identity(TestAccount.a.id, "kept")
        await withIsolatedDefaults { defaults in
            defaults.set(targets([("moved", false), ("kept", false)]), forKey: targetsKey)
            let store = UserDefaultsLegacyCountdownEventChoicesStore(defaults: defaults)
            await store.remove([moved])
            #expect(await store.load().choices == [kept: false])
            #expect(defaults.data(forKey: targetsKey) != nil)
        }
    }

    @Test func 空になったら両方のキーを消す() async throws {
        let id = try identity(TestAccount.a.id, "event-1")
        let exclusions = #"[{"accountID":"\#(TestAccount.a.id.rawValue)","calendarID":"work","eventID":"event-1","start":1}]"#
        await withIsolatedDefaults { defaults in
            defaults.set(targets([("event-1", false)]), forKey: targetsKey)
            defaults.set(Data(exclusions.utf8), forKey: exclusionsKey)
            let store = UserDefaultsLegacyCountdownEventChoicesStore(defaults: defaults)
            await store.remove([id])
            #expect(defaults.data(forKey: targetsKey) == nil)
            #expect(defaults.data(forKey: exclusionsKey) == nil)
            #expect(await store.load().isEmpty)
        }
    }

    @Test func 対象から外した予定のキーから一部を消すと残りを予定ごとの選択のキーへ書き直す() async throws {
        let moved = try identity(TestAccount.a.id, "moved")
        let kept = try identity(TestAccount.a.id, "kept")
        let exclusions = #"[{"accountID":"\#(TestAccount.a.id.rawValue)","calendarID":"work","eventID":"moved","start":1},{"accountID":"\#(TestAccount.a.id.rawValue)","calendarID":"work","eventID":"kept","start":1}]"#
        await withIsolatedDefaults { defaults in
            defaults.set(Data(exclusions.utf8), forKey: exclusionsKey)
            let store = UserDefaultsLegacyCountdownEventChoicesStore(defaults: defaults)
            await store.remove([moved])
            #expect(defaults.data(forKey: exclusionsKey) == nil)
            #expect(await store.load().choices == [kept: false])
        }
    }

    @Test func 移行のあとにタイトルの設定は以前のキーに触れない() async throws {
        // タイトルの設定のキーは以前のキーと別である。
        #expect(UserDefaultsCountdownTitleSettingsRepository.key != targetsKey)
        #expect(UserDefaultsCountdownTitleSettingsRepository.key != exclusionsKey)
    }
}
