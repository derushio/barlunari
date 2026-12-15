import Foundation
import Testing
@testable import BarlunariDomain

@Suite struct NextEventCountdownTests {
    let now = TestSupport.date(2026, 10, 24, 12, 0)
    let account = TestSupport.accountID("a")
    let work = TestSupport.calendarID("work")

    func timed(
        _ id: String, after seconds: TimeInterval, duration: TimeInterval = 3600,
        attendance: AttendanceStatus = .accepted
    ) -> CalendarEvent {
        CalendarEvent(
            accountID: account, id: TestSupport.eventID(id), calendarID: work, title: id,
            schedule: .timed(DateInterval(start: now.addingTimeInterval(seconds), duration: duration)),
            attendance: attendance
        )
    }

    func allDay(_ id: String) -> CalendarEvent {
        CalendarEvent(
            accountID: account, id: TestSupport.eventID(id), calendarID: work, title: id,
            schedule: .allDay(TestSupport.range(TestSupport.day(2026, 10, 25), days: 1))
        )
    }

    func countdown(
        _ events: [CalendarEvent],
        settings: CountdownTitleSettings = CountdownTitleSettings(),
        calendars: CountdownCalendarSettings = CountdownCalendarSettings()
    ) -> NextEventCountdown? {
        NextEventCountdown.next(
            in: events, policy: CountdownTargetPolicy(titles: settings, calendars: calendars),
            at: now, calendar: TestSupport.calendar()
        )
    }

    @Test(arguments: [
        (30.0, 1), (60.0, 1), (61.0, 2), (120.0, 2), (121.0, 3), (3600.0, 60), (5100.0, 85), (86_340.0, 1439),
    ])
    func 残りの分は秒の端数を切り上げる(seconds: Double, minutes: Int) {
        #expect(countdown([timed("a", after: seconds)])?.remainingMinutes == minutes)
    }

    @Test func 開始の30秒前は00_01になり00_00を出さない() {
        let result = countdown([timed("a", after: 30)])
        #expect(result?.hours == 0)
        #expect(result?.minutes == 1)
    }

    @Test func 残り24時間未満の境界() {
        #expect(countdown([timed("a", after: 86_340)])?.remainingMinutes == 1439)
        #expect(countdown([timed("a", after: 86_341)]) == nil)
        #expect(countdown([timed("a", after: 86_400)]) == nil)
    }

    @Test func 時間と分の成分に分ける() {
        let result = countdown([timed("a", after: 85 * 60)])
        #expect(result?.hours == 1)
        #expect(result?.minutes == 25)
        let max = countdown([timed("a", after: 1439 * 60)])
        #expect(max?.hours == 23)
        #expect(max?.minutes == 59)
    }

    @Test func 開始済みの予定と開始ちょうどの予定は対象にしない() {
        #expect(countdown([timed("a", after: -60)]) == nil)
        #expect(countdown([timed("a", after: 0)]) == nil)
    }

    @Test func 終日予定は数えない() {
        #expect(countdown([allDay("a")]) == nil)
    }

    @Test func 終日予定はタイトルの選択があっても数えず時刻付きの予定を選ぶ() {
        let event = allDay("a")
        var settings = CountdownTitleSettings()
        settings.set(event.title, isTarget: true)
        // now は 10/24 12:00、終日予定は 10/25 の 0:00 開始で 12 時間先にあるが、数えない。
        #expect(countdown([event], settings: settings) == nil)
        #expect(countdown([event, timed("t", after: 1800)], settings: settings)?.remainingMinutes == 30)
    }

    @Test func 辞退した予定は設定にかかわらず数えず他の参加状況は判定に使わない() {
        let declined = timed("a", after: 600, attendance: .declined)
        #expect(countdown([declined]) == nil)
        var settings = CountdownTitleSettings()
        settings.set(declined.title, isTarget: true)
        #expect(countdown([declined], settings: settings) == nil)
        #expect(countdown([timed("a", after: 600, attendance: .needsAction)])?.remainingMinutes == 10)
        #expect(countdown([timed("a", after: 600, attendance: .tentative)])?.remainingMinutes == 10)
        #expect(countdown([timed("a", after: 600, attendance: .notApplicable)])?.remainingMinutes == 10)
    }

    @Test func 辞退した予定を飛ばして次の予定を選ぶ() {
        let declined = timed("declined", after: 600, attendance: .declined)
        #expect(countdown([declined, timed("next", after: 1800)])?.remainingMinutes == 30)
    }

    @Test func 対象外にした予定は数えず次の予定を選ぶ() {
        let first = timed("first", after: 600)
        let second = timed("second", after: 1800)
        var settings = CountdownTitleSettings()
        settings.set(first.title, isTarget: false)
        #expect(countdown([first, second], settings: settings)?.remainingMinutes == 30)
        settings.set(first.title, isTarget: true)
        #expect(countdown([first, second], settings: settings)?.remainingMinutes == 10)
    }

    @Test func 同じタイトルの予定はまとめて数えず題が違う予定を選ぶ() {
        func titled(_ id: String, _ title: String, after seconds: TimeInterval) -> CalendarEvent {
            CalendarEvent(
                accountID: account, id: TestSupport.eventID(id), calendarID: work, title: title,
                schedule: .timed(DateInterval(start: now.addingTimeInterval(seconds), duration: 3600))
            )
        }
        var settings = CountdownTitleSettings()
        settings.set("朝会", isTarget: false)
        let events = [
            titled("a", "朝会", after: 600), titled("b", "朝会", after: 900),
            titled("c", "朝会の準備", after: 1200), titled("d", "朝会 ", after: 1800),
        ]
        #expect(countdown(events, settings: settings)?.remainingMinutes == 20)
        #expect(countdown(Array(events.prefix(2)), settings: settings) == nil)
    }

    @Test func 含めないカレンダーの予定は数えずタイトルの選択が優先される() {
        let personal = TestSupport.calendarID("personal")
        let excluded = CountdownCalendarSettings(excludedCalendars: [
            UserCalendar.Identity(accountID: account, calendarID: work),
        ])
        let inWork = timed("work", after: 600)
        let inPersonal = CalendarEvent(
            accountID: account, id: TestSupport.eventID("personal"), calendarID: personal, title: "personal",
            schedule: .timed(DateInterval(start: now.addingTimeInterval(1800), duration: 3600))
        )
        #expect(countdown([inWork, inPersonal], calendars: excluded)?.remainingMinutes == 30)
        var settings = CountdownTitleSettings()
        settings.set(inWork.title, isTarget: true)
        #expect(countdown([inWork, inPersonal], settings: settings, calendars: excluded)?.remainingMinutes == 10)
    }

    @Test func 含めないカレンダーでも辞退した予定は選んでも数えない() {
        let excluded = CountdownCalendarSettings(excludedCalendars: [
            UserCalendar.Identity(accountID: account, calendarID: work),
        ])
        let declined = timed("a", after: 600, attendance: .declined)
        var settings = CountdownTitleSettings()
        settings.set(declined.title, isTarget: true)
        #expect(countdown([declined], settings: settings, calendars: excluded) == nil)
    }

    @Test func 開始が最も早い予定を選ぶ() {
        let result = countdown([timed("late", after: 3000), timed("early", after: 900), timed("mid", after: 1800)])
        #expect(result?.remainingMinutes == 15)
        #expect(result?.start == now.addingTimeInterval(900))
    }

    @Test func 対象の予定がなければnil() {
        #expect(countdown([]) == nil)
    }

    @Test func 表示が次に変わる時刻() {
        let start = now.addingTimeInterval(125 * 60 + 30)
        // 残り 126 分（切り上げ）。次に変わるのは、残りが 125 分になる開始の 125 分前。
        let result = NextEventCountdown(start: start, now: now)
        #expect(result?.remainingMinutes == 126)
        #expect(result?.nextChange == start.addingTimeInterval(-125 * 60))
        if let change = result?.nextChange {
            #expect(NextEventCountdown(start: start, now: change)?.remainingMinutes == 125)
        }
    }

    @Test func 残り1分なら開始の時刻に変わる() {
        let start = now.addingTimeInterval(45)
        let result = NextEventCountdown(start: start, now: now)
        #expect(result?.remainingMinutes == 1)
        #expect(result?.nextChange == start)
        #expect(NextEventCountdown(start: start, now: start) == nil)
    }

    @Test func 分の境目ちょうどでは次の値に変わる() {
        let start = now.addingTimeInterval(61)
        #expect(NextEventCountdown(start: start, now: now)?.remainingMinutes == 2)
        let change = NextEventCountdown(start: start, now: now)!.nextChange
        #expect(change == now.addingTimeInterval(1))
        #expect(NextEventCountdown(start: start, now: change)?.remainingMinutes == 1)
    }
}

@Suite struct CountdownTitleSettingsTests {
    @Test func 何も選んでいなければ選択も対象外のタイトルもない() {
        let settings = CountdownTitleSettings()
        #expect(settings.choice(for: "朝会") == nil)
        #expect(settings.excludedTitles.isEmpty)
    }

    @Test func タイトルごとに選び直せて消せる() {
        var settings = CountdownTitleSettings()
        settings.set("朝会", isTarget: false)
        #expect(settings.choice(for: "朝会") == false)
        settings.set("朝会", isTarget: true)
        #expect(settings.choice(for: "朝会") == true)
        settings.remove("朝会")
        #expect(settings.choice(for: "朝会") == nil)
        settings.remove("朝会")
        #expect(settings == CountdownTitleSettings())
    }

    @Test func 一致は完全一致で部分一致と空白の違いと大文字小文字を区別しない() {
        var settings = CountdownTitleSettings()
        settings.set("朝会", isTarget: false)
        #expect(settings.choice(for: "朝会の準備") == nil)
        #expect(settings.choice(for: "朝会 ") == nil)
        #expect(settings.choice(for: "") == nil)
        settings.set("Standup", isTarget: false)
        #expect(settings.choice(for: "standup") == nil)
    }

    @Test func 対象外のタイトルだけを自然な順に並べる() {
        var settings = CountdownTitleSettings()
        for title in ["Item 10", "Item 2", "zebra", "", "Apple", "対象"] { settings.set(title, isTarget: false) }
        settings.set("対象", isTarget: true)
        #expect(settings.excludedTitles == ["", "Apple", "Item 2", "Item 10", "zebra"])
    }
}

@Suite struct CountdownTargetPolicyTests {
    let account = TestSupport.accountID("a")
    let work = TestSupport.calendarID("work")
    let personal = TestSupport.calendarID("personal")
    let start = TestSupport.date(2026, 10, 24, 14, 0)

    func event(
        _ id: String, title: String? = nil, account: AccountID? = nil, calendarID: CalendarID? = nil, allDay: Bool = false,
        attendance: AttendanceStatus = .accepted
    ) -> CalendarEvent {
        CalendarEvent(
            accountID: account ?? self.account, id: TestSupport.eventID(id), calendarID: calendarID ?? work, title: title ?? id,
            schedule: allDay
                ? .allDay(TestSupport.range(TestSupport.day(2026, 10, 25), days: 1))
                : .timed(DateInterval(start: start, duration: 3600)),
            attendance: attendance
        )
    }

    func excluding(_ calendarID: CalendarID, of accountID: AccountID? = nil) -> CountdownCalendarSettings {
        CountdownCalendarSettings(excludedCalendars: [
            UserCalendar.Identity(accountID: accountID ?? account, calendarID: calendarID),
        ])
    }

    @Test func 設定がなければ時刻付きは対象で終日は対象外() {
        let policy = CountdownTargetPolicy()
        #expect(policy.isTarget(event("a")))
        #expect(!policy.isTarget(event("a", allDay: true)))
        #expect(policy.isTargetByDefault(event("a")))
        #expect(!policy.isTargetByDefault(event("a", allDay: true)))
    }

    @Test func 終日の予定は対象になりえずタイトルの選択とカレンダーの設定にかかわらず対象外() {
        let allDay = event("a", allDay: true)
        #expect(CountdownTargetPolicy().canBeTarget(event("t")))
        #expect(!CountdownTargetPolicy().canBeTarget(allDay))
        var policy = CountdownTargetPolicy()
        policy.choose(allDay, isTarget: true)
        #expect(!policy.isTarget(allDay))
        #expect(!policy.isTargetByDefault(allDay))
        #expect(policy.titles.choices.isEmpty)
        // 含めるカレンダーでも、含めないカレンダーでも同じ。保存済みの選択があっても対象外のまま。
        let saved = CountdownTitleSettings(choices: [allDay.title: true])
        #expect(!CountdownTargetPolicy(titles: saved).isTarget(allDay))
        #expect(!CountdownTargetPolicy(titles: saved, calendars: excluding(work)).isTarget(allDay))
    }

    @Test func 含めないカレンダーの予定は既定も対象外になる() {
        let policy = CountdownTargetPolicy(calendars: excluding(work))
        #expect(!policy.isTarget(event("a")))
        #expect(!policy.isTargetByDefault(event("a")))
        #expect(!policy.isTarget(event("b", allDay: true)))
        #expect(policy.isTarget(event("c", calendarID: personal)))
    }

    @Test func タイトルの選択はカレンダーの設定より優先される() {
        var policy = CountdownTargetPolicy(calendars: excluding(work))
        let inWork = event("a")
        policy.choose(inWork, isTarget: true)
        #expect(policy.isTarget(inWork))
        #expect(!policy.isTargetByDefault(inWork))
        #expect(policy.titles.choice(for: "a") == true)
        var included = CountdownTargetPolicy()
        included.choose(inWork, isTarget: false)
        #expect(!included.isTarget(inWork))
        #expect(included.titles.choice(for: "a") == false)
    }

    @Test func カレンダーの設定を変えてもタイトルの選択は消えない() {
        var calendars = CountdownCalendarSettings()
        var settings = CountdownTitleSettings()
        let inWork = event("a")
        settings.set(inWork.title, isTarget: false)
        calendars.exclude(UserCalendar.Identity(accountID: account, calendarID: work))
        calendars.include(UserCalendar.Identity(accountID: account, calendarID: work))
        let policy = CountdownTargetPolicy(titles: settings, calendars: calendars)
        #expect(policy.titles.choice(for: inWork.title) == false)
        #expect(!policy.isTarget(inWork))
    }

    @Test func 同じカレンダーIDでもアカウントが違えば別のカレンダー() {
        let policy = CountdownTargetPolicy(calendars: excluding(work))
        #expect(policy.isTarget(event("a", account: TestSupport.accountID("b"))))
    }

    @Test func 辞退した予定もこの型では参加状況に左右されない() {
        #expect(CountdownTargetPolicy().isTarget(event("a", attendance: .declined)))
    }

    @Test func 同じタイトルの別の予定と別のカレンダーと別のアカウントの予定がまとめて対象外になる() {
        var policy = CountdownTargetPolicy()
        policy.choose(event("a", title: "朝会"), isTarget: false)
        #expect(!policy.isTarget(event("a", title: "朝会")))
        // 繰り返しの次の回、新しく作られた同じタイトルの予定。
        #expect(!policy.isTarget(event("next", title: "朝会")))
        #expect(!policy.isTarget(event("other-calendar", title: "朝会", calendarID: personal)))
        #expect(!policy.isTarget(event("other-account", title: "朝会", account: TestSupport.accountID("b"))))
    }

    @Test func タイトルの一部が同じ予定と末尾に空白があるタイトルと大文字小文字が違うタイトルは対象のまま() {
        var policy = CountdownTargetPolicy()
        policy.choose(event("a", title: "朝会"), isTarget: false)
        for title in ["朝会の準備", "定例の朝会", "朝会 ", " 朝会", "朝", ""] {
            #expect(policy.isTarget(event("x", title: title)), "「\(title)」は対象のまま")
        }
        var latin = CountdownTargetPolicy()
        latin.choose(event("a", title: "Standup"), isTarget: false)
        #expect(latin.isTarget(event("b", title: "standup")))
        #expect(latin.isTarget(event("c", title: "STANDUP")))
        // 全角と半角も区別する。
        var width = CountdownTargetPolicy()
        width.choose(event("a", title: "1on1"), isTarget: false)
        #expect(width.isTarget(event("b", title: "１on１")))
    }

    @Test func 正準等価なタイトルは同じタイトルとして扱う() {
        let composed = "\u{00E9}"
        let decomposed = "e\u{0301}"
        #expect(composed.unicodeScalars.count != decomposed.unicodeScalars.count)
        var policy = CountdownTargetPolicy()
        policy.choose(event("a", title: composed), isTarget: false)
        #expect(!policy.isTarget(event("b", title: decomposed)))
        #expect(policy.titles.choices.count == 1)
    }

    @Test func タイトルのない予定は空文字列のタイトルとして同じに扱う() {
        var policy = CountdownTargetPolicy()
        policy.choose(event("a", title: ""), isTarget: false)
        #expect(!policy.isTarget(event("b", title: "")))
        #expect(policy.isTarget(event("c", title: " ")))
    }

    @Test func 既定と同じ値を選ぶとタイトルの選択が消える() {
        var policy = CountdownTargetPolicy()
        let timed = event("a", title: "朝会")
        policy.choose(timed, isTarget: false)
        #expect(policy.titles.choice(for: "朝会") == false)
        policy.choose(timed, isTarget: true)
        #expect(policy.titles.choices.isEmpty)
        #expect(policy.isTarget(timed))
        // 含めないカレンダーでは、既定が対象外。対象を選ぶと保存し、外すと消す。
        var excluded = CountdownTargetPolicy(calendars: excluding(work))
        excluded.choose(timed, isTarget: false)
        #expect(excluded.titles.choices.isEmpty)
        excluded.choose(timed, isTarget: true)
        #expect(excluded.titles.choice(for: "朝会") == true)
        excluded.choose(timed, isTarget: false)
        #expect(excluded.titles.choices.isEmpty)
    }

    @Test func 含めないカレンダーで対象を選ぶと含めるカレンダーの同じタイトルの予定も対象のまま() {
        var policy = CountdownTargetPolicy(calendars: excluding(work))
        policy.choose(event("a", title: "朝会"), isTarget: true)
        #expect(policy.isTarget(event("b", title: "朝会", calendarID: work)))
        #expect(policy.isTarget(event("c", title: "朝会", calendarID: personal)))
    }

    @Test func 終日の予定にタイトルの選択は保存しない() {
        var policy = CountdownTargetPolicy()
        policy.choose(event("a", title: "朝会", allDay: true), isTarget: false)
        policy.choose(event("a", title: "朝会", allDay: true), isTarget: true)
        #expect(policy.titles.choices.isEmpty)
        // 同じタイトルの時刻付きの予定を対象外にしても、終日の予定は対象外のまま。
        policy.choose(event("b", title: "朝会"), isTarget: false)
        #expect(!policy.isTarget(event("c", title: "朝会", allDay: true)))
    }
}
