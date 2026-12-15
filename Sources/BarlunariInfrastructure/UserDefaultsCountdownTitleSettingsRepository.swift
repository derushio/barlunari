import Foundation
import BarlunariApplication
import BarlunariDomain
import Synchronization

/// 残り時間の対象にするかの、タイトルごとの設定（タイトルと、対象にするかの真偽）を `UserDefaults` に JSON で保存する。
///
/// タイトルは加工せずに保存し、読み込んでも加工しない。
/// `update` の読み込みから保存までをロックで直列化するため、他の更新は割り込まない。
public final class UserDefaultsCountdownTitleSettingsRepository: CountdownTitleSettingsRepository {
    static let key = "countdownTitleTargets"

    private struct Record: Codable, Comparable {
        let title: String
        let isTarget: Bool

        static func < (lhs: Record, rhs: Record) -> Bool {
            (lhs.title, lhs.isTarget ? 1 : 0) < (rhs.title, rhs.isTarget ? 1 : 0)
        }
    }

    // UserDefaults はスレッドセーフだが Sendable と宣言されていないため、ここで安全性を保証する。
    private nonisolated(unsafe) let defaults: UserDefaults
    private let lock = Mutex(())

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() async -> CountdownTitleSettings {
        lock.withLock { _ in read() }
    }

    public func update(_ body: @Sendable (inout CountdownTitleSettings) -> Void) async {
        lock.withLock { _ in
            var settings = read()
            body(&settings)
            let records = settings.choices.map { Record(title: $0.key, isTarget: $0.value) }.sorted()
            // 構造体の配列の符号化は失敗しない。
            defaults.set(try? JSONEncoder().encode(records), forKey: Self.key)
        }
    }

    private func read() -> CountdownTitleSettings {
        guard let data = defaults.data(forKey: Self.key),
              let records = try? JSONDecoder().decode([Record].self, from: data)
        else { return CountdownTitleSettings() }
        var choices: [String: Bool] = [:]
        for record in records { choices[record.title] = record.isTarget }
        return CountdownTitleSettings(choices: choices)
    }
}
