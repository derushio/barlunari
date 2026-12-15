/// 予定をメニューバーの残り時間の対象にするかを、タイトルごとの選択とカレンダーごとの設定を合わせて決める値。
///
/// 終日の予定は、タイトルごとの選択とカレンダーの設定にかかわらず、常に対象外である（`canBeTarget(_:)`）。
/// 終日以外の予定の優先順位は次のとおり。
/// 1. 利用者がタイトルごとに選んだ値（`CountdownTitleSettings`）。同じタイトルの予定は、カレンダーや回にかかわらずまとめて決まる
/// 2. 予定のカレンダーの設定（`CountdownCalendarSettings`）。含めないカレンダーの予定は対象外
/// 3. 既定の値。時刻付きは対象
///
/// 参加状況（辞退など）は、この型の判定に影響しない。辞退した予定を残り時間に数えないのは `NextEventCountdown` が決める。
public struct CountdownTargetPolicy: Sendable, Hashable {
    public private(set) var titles: CountdownTitleSettings
    public private(set) var calendars: CountdownCalendarSettings

    public init(
        titles: CountdownTitleSettings = CountdownTitleSettings(),
        calendars: CountdownCalendarSettings = CountdownCalendarSettings()
    ) {
        self.titles = titles
        self.calendars = calendars
    }

    /// 予定が残り時間の対象になりうるか。終日の予定は、選択や設定にかかわらず `false`。
    public func canBeTarget(_ event: CalendarEvent) -> Bool {
        !event.schedule.isAllDay
    }

    /// タイトルの選択がないときの値。対象になりえない予定と、含めないカレンダーの予定は対象外、それ以外は対象。
    public func isTargetByDefault(_ event: CalendarEvent) -> Bool {
        canBeTarget(event) && calendars.isIncluded(event.calendarIdentity)
    }

    /// 予定を残り時間の対象にするか。対象になりえない予定は `false`。それ以外は、タイトルの選択があればそれ、なければ `isTargetByDefault(_:)`。
    public func isTarget(_ event: CalendarEvent) -> Bool {
        guard canBeTarget(event) else { return false }
        return titles.choice(for: event.title) ?? isTargetByDefault(event)
    }

    /// 予定のタイトルを対象にするか対象外にするかを選ぶ。同じタイトルの予定すべてに効く。
    ///
    /// `isTarget` がその予定の既定の値（`isTargetByDefault(_:)`）と同じなら、タイトルの選択を消す。違えば保存する。
    /// 対象になりえない予定（終日）では何もしない。
    public mutating func choose(_ event: CalendarEvent, isTarget: Bool) {
        guard canBeTarget(event) else { return }
        if isTarget == isTargetByDefault(event) {
            titles.remove(event.title)
        } else {
            titles.set(event.title, isTarget: isTarget)
        }
    }
}
