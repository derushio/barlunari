/// 予定ごとに選んだ残り時間の対象にするかの値。タイトルごとの選択（`CountdownTitleSettings`）へ移すための、移行の入力である。
///
/// 予定の同一性（`CalendarEvent.Identity`）と、対象にするかの真偽の組を持つ。新しい選択はこの型に書かない。
public struct LegacyCountdownEventChoices: Sendable, Hashable {
    public let choices: [CalendarEvent.Identity: Bool]

    public init(choices: [CalendarEvent.Identity: Bool] = [:]) {
        self.choices = choices
    }

    public var isEmpty: Bool { choices.isEmpty }
}
