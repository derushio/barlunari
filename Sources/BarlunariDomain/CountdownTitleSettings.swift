import Foundation

/// メニューバーの残り時間の対象にするかを、利用者が予定のタイトルごとに選んだ値の集約ルート。
///
/// タイトルは、EventKit が返した文字列（`CalendarEvent.title`）を `String` の `==` で比べる。
/// 前後の空白を除かず、大文字と小文字、全角と半角を区別し、部分一致にしない。見た目が同じで合成済みか分解済みかだけが違う文字列は、正準等価なので同じタイトルである。
/// タイトルのない予定は空文字列のタイトルとして扱う。
/// 選んでいないタイトルの既定の値と、選択があっても対象にならない終日の予定の判定は、`CountdownTargetPolicy` が行う。この型は選択を保存済みの値のまま持つ。
/// 参加状況（辞退など）は、この設定にも既定の値にも影響しない。辞退した予定を残り時間に数えないのは `NextEventCountdown` が決める。
public struct CountdownTitleSettings: Sendable, Hashable {
    /// 利用者が選んだ値。選んでいないタイトルは持たない。
    public private(set) var choices: [String: Bool]

    public init(choices: [String: Bool] = [:]) {
        self.choices = choices
    }

    /// 利用者が選んだ値。選んでいなければ `nil`。
    public func choice(for title: String) -> Bool? {
        choices[title]
    }

    /// タイトルを対象にするか対象外にするかを選ぶ。
    public mutating func set(_ title: String, isTarget: Bool) {
        choices[title] = isTarget
    }

    /// タイトルの選択を消し、既定の値に戻す。選択がなければ何もしない。
    public mutating func remove(_ title: String) {
        choices[title] = nil
    }

    /// 対象外を選んだタイトル。`localizedStandardCompare` の昇順に並べる。
    public var excludedTitles: [String] {
        choices.filter { !$0.value }.map(\.key).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
