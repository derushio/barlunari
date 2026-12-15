import Foundation
import BarlunariApplication
import BarlunariDomain
import Synchronization

/// 予定ごとに選んだ残り時間の対象にするかの値（以前の形式）を `UserDefaults` から読み、移したものを消す。
///
/// 読む形式は 2 つある。
/// - `countdownTargets`: アカウント・カレンダー・予定の ID の組と、対象にするかの真偽の JSON の配列
/// - `countdownExclusions`: 対象から外した予定の ID の組と開始日時の JSON の配列。「対象外」を選んだ値として読む。開始日時は使わない
///
/// `countdownTargets` があれば `countdownExclusions` は読まない。
/// `remove` は、残る予定を `countdownTargets` の形式で書き、`countdownExclusions` を消す。空になったら両方のキーを消す。
/// 読み込みから消去までをロックで直列化する。
public final class UserDefaultsLegacyCountdownEventChoicesStore: LegacyCountdownEventChoicesStore {
    static let targetsKey = "countdownTargets"
    static let exclusionsKey = "countdownExclusions"

    private struct Record: Codable, Comparable {
        let accountID: String
        let calendarID: String
        let eventID: String
        let isTarget: Bool

        static func < (lhs: Record, rhs: Record) -> Bool {
            (lhs.accountID, lhs.calendarID, lhs.eventID) < (rhs.accountID, rhs.calendarID, rhs.eventID)
        }
    }

    /// `countdownExclusions` の項目。開始日時は使わない。
    private struct ExclusionRecord: Decodable {
        let accountID: String
        let calendarID: String
        let eventID: String
    }

    // UserDefaults はスレッドセーフだが Sendable と宣言されていないため、ここで安全性を保証する。
    private nonisolated(unsafe) let defaults: UserDefaults
    private let lock = Mutex(())

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() async -> LegacyCountdownEventChoices {
        lock.withLock { _ in read() }
    }

    public func remove(_ ids: Set<CalendarEvent.Identity>) async {
        lock.withLock { _ in
            var choices = read().choices
            for id in ids { choices[id] = nil }
            guard !choices.isEmpty else {
                defaults.removeObject(forKey: Self.targetsKey)
                defaults.removeObject(forKey: Self.exclusionsKey)
                return
            }
            let records = choices
                .map { id, isTarget in
                    Record(
                        accountID: id.accountID.rawValue, calendarID: id.calendarID.rawValue,
                        eventID: id.eventID.rawValue, isTarget: isTarget
                    )
                }
                .sorted()
            // 構造体の配列の符号化は失敗しない。
            defaults.set(try? JSONEncoder().encode(records), forKey: Self.targetsKey)
            defaults.removeObject(forKey: Self.exclusionsKey)
        }
    }

    private func identity(_ accountID: String, _ calendarID: String, _ eventID: String) -> CalendarEvent.Identity? {
        // 空の ID は作れない。壊れた項目は読み飛ばす。
        guard let accountID = try? AccountID(accountID),
              let calendarID = try? CalendarID(calendarID),
              let eventID = try? EventID(eventID)
        else { return nil }
        return CalendarEvent.Identity(accountID: accountID, calendarID: calendarID, eventID: eventID)
    }

    private func read() -> LegacyCountdownEventChoices {
        var choices: [CalendarEvent.Identity: Bool] = [:]
        if let data = defaults.data(forKey: Self.targetsKey) {
            let records = (try? JSONDecoder().decode([Record].self, from: data)) ?? []
            for record in records {
                guard let id = identity(record.accountID, record.calendarID, record.eventID) else { continue }
                choices[id] = record.isTarget
            }
        } else if let data = defaults.data(forKey: Self.exclusionsKey),
                  let records = try? JSONDecoder().decode([ExclusionRecord].self, from: data) {
            for record in records {
                guard let id = identity(record.accountID, record.calendarID, record.eventID) else { continue }
                choices[id] = false
            }
        }
        return LegacyCountdownEventChoices(choices: choices)
    }
}
