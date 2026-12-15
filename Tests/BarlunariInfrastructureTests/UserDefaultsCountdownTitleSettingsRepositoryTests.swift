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

@Suite struct UserDefaultsCountdownTitleSettingsRepositoryTests {
    @Test func 保存がなければ何も選んでいない() async {
        await withIsolatedDefaults { defaults in
            #expect(await UserDefaultsCountdownTitleSettingsRepository(defaults: defaults).load() == CountdownTitleSettings())
        }
    }

    @Test func 対象と対象外の両方の選択を読み戻せる() async throws {
        try await withIsolatedDefaults { defaults in
            try await UserDefaultsCountdownTitleSettingsRepository(defaults: defaults).update {
                $0.set("朝会", isTarget: false)
                $0.set("定例", isTarget: true)
            }
            let loaded = await UserDefaultsCountdownTitleSettingsRepository(defaults: defaults).load()
            #expect(loaded.choices == ["朝会": false, "定例": true])
        }
    }

    @Test func タイトルは加工せずに保存し空白と大文字小文字と空文字列を区別する() async throws {
        let titles = ["朝会", "朝会 ", " 朝会", "Standup", "standup", ""]
        try await withIsolatedDefaults { defaults in
            let repository = UserDefaultsCountdownTitleSettingsRepository(defaults: defaults)
            try await repository.update { settings in
                for title in titles { settings.set(title, isTarget: false) }
            }
            let loaded = await UserDefaultsCountdownTitleSettingsRepository(defaults: defaults).load()
            #expect(Set(loaded.choices.keys) == Set(titles))
            #expect(loaded.choices.count == 6)
        }
    }

    @Test func 選び直すと値が上書きされ消すと残らない() async throws {
        try await withIsolatedDefaults { defaults in
            let repository = UserDefaultsCountdownTitleSettingsRepository(defaults: defaults)
            try await repository.update { $0.set("朝会", isTarget: false) }
            try await repository.update { $0.set("朝会", isTarget: true) }
            #expect(await repository.load().choices == ["朝会": true])
            try await repository.update { $0.remove("朝会") }
            #expect(await repository.load() == CountdownTitleSettings())
        }
    }

    @Test func 壊れた保存値は既定に戻す() async {
        await withIsolatedDefaults { defaults in
            defaults.set(Data("not json".utf8), forKey: UserDefaultsCountdownTitleSettingsRepository.key)
            #expect(await UserDefaultsCountdownTitleSettingsRepository(defaults: defaults).load() == CountdownTitleSettings())
        }
    }

    @Test func 以前の形式のキーは読まず書き換えない() async throws {
        let legacy = #"[{"accountID":"a","calendarID":"work","eventID":"e","isTarget":false}]"#
        try await withIsolatedDefaults { defaults in
            defaults.set(Data(legacy.utf8), forKey: UserDefaultsLegacyCountdownEventChoicesStore.targetsKey)
            let repository = UserDefaultsCountdownTitleSettingsRepository(defaults: defaults)
            #expect(await repository.load() == CountdownTitleSettings())
            try await repository.update { $0.set("朝会", isTarget: false) }
            #expect(defaults.data(forKey: UserDefaultsLegacyCountdownEventChoicesStore.targetsKey) == Data(legacy.utf8))
        }
    }

    @Test func 同時に更新しても変更が残る() async throws {
        let titles = (0..<50).map { "title-\($0)" }
        await withIsolatedDefaults { defaults in
            let repository = UserDefaultsCountdownTitleSettingsRepository(defaults: defaults)
            await withTaskGroup(of: Void.self) { group in
                for title in titles {
                    group.addTask { try? await repository.update { $0.set(title, isTarget: false) } }
                }
            }
            #expect(Set(await repository.load().choices.keys) == Set(titles))
        }
    }
}
