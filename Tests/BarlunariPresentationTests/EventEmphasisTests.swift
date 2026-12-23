import BarlunariDomain
import BarlunariPreviewSupport
import Foundation
import Testing

@testable import BarlunariPresentation

/// 予定一覧と日の欄の、次の予定と進行中の予定の強調。
@MainActor
@Suite(.timeLimit(.minutes(1))) struct EventEmphasisTests {
    private let today = SampleData.today
    private let tomorrow = SampleData.day(2026, 10, 25)

    private func timed(
        _ title: String, from start: Date, to end: Date, attendance: AttendanceStatus = .accepted,
        owner: UserCalendar = SampleData.workCalendar
    ) throws -> CalendarEvent {
        CalendarEvent(
            accountID: owner.accountID, id: try EventID(title), calendarID: owner.calendarID, title: title,
            schedule: .timed(DateInterval(start: start, end: end)), attendance: attendance
        )
    }

    /// 2026 年 10 月の `day` 日の `hour` 時 `minute` 分。
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        SampleData.date(2026, 10, day, hour, minute)
    }

    private func loaded(
        _ events: [CalendarEvent], now: Date = SampleData.now, excluded: [UserCalendar] = []
    ) async -> CalendarPopoverViewModel {
        await Harness(events: events, countdownExcludedCalendars: excluded, dateProvider: MutableDateProvider(now: now))
            .loadedPopover()
    }

    /// `day` の一覧の、強調の付いた行。
    private func emphasized(_ popover: CalendarPopoverViewModel, on day: CalendarDay) -> [String: EventEmphasis] {
        Dictionary(
            popover.section(of: day).rows.filter { $0.emphasis != .none }.map { ($0.title, $0.emphasis) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    @Test func 次の予定は残り時間の対象の中で開始が最も早い一件に付き_終わった予定と辞退した予定には付かない() async throws {
        let popover = await Harness().loadedPopover()
        // 現在は 12:00。朝会は終わり、デザインレビュー（14:00）が次で、辞退した会議（16:00）と夕食（19:00）が続く。
        #expect(popover.section(of: today).rows.count == 4)
        #expect(emphasized(popover, on: today) == ["デザインレビュー": .next])
        #expect(emphasized(popover, on: tomorrow).isEmpty)
    }

    @Test func 同じ時刻に始まる次の予定は_すべてに付く() async throws {
        let popover = await loaded([
            try timed("A", from: at(24, 13), to: at(24, 14)),
            try timed("B", from: at(24, 13), to: at(24, 15), owner: SampleData.personalCalendar),
            try timed("C", from: at(24, 13, 1), to: at(24, 14)),
        ])
        #expect(emphasized(popover, on: today) == ["A": .next, "B": .next])
    }

    @Test func 次の予定の開始は_メニューバーの残り時間の判定と一致する() async throws {
        let events = [
            try timed("辞退", from: at(24, 12, 30), to: at(24, 13), attendance: .declined),
            try timed("次", from: at(24, 13), to: at(24, 14)),
        ]
        let popover = await loaded(events)
        let next = NextEventCountdown.next(
            in: events, policy: CountdownTargetPolicy(), at: SampleData.now, calendar: SampleData.calendar
        )
        #expect(next?.start == at(24, 13))
        #expect(emphasized(popover, on: today) == ["次": .next])
    }

    @Test(arguments: [(13, 59, false), (14, 0, true), (15, 29, true), (15, 30, false)])
    func 開始の時刻から終了の時刻の直前までが進行中(hour: Int, minute: Int, isOngoing: Bool) async throws {
        let popover = await loaded([try timed("会議", from: at(24, 14), to: at(24, 15, 30))], now: at(24, hour, minute))
        let row = try #require(popover.section(of: today).rows.first)
        #expect((row.emphasis == .ongoing) == isOngoing)
    }

    @Test func 進行中の予定と次の予定は同時に付く() async throws {
        let popover = await loaded(SampleData.events, now: at(24, 14, 30))
        #expect(emphasized(popover, on: today) == ["デザインレビュー": .ongoing, "夕食": .next])
    }

    @Test func 辞退した予定には進行中も次の予定も付かない() async throws {
        let popover = await loaded([
            try timed("進行中の辞退", from: at(24, 11), to: at(24, 13), attendance: .declined),
            try timed("今後の辞退", from: at(24, 14), to: at(24, 15), attendance: .declined),
        ])
        #expect(popover.section(of: today).rows.count == 2)
        #expect(emphasized(popover, on: today).isEmpty)
    }

    @Test func 終日の予定には付かない() async throws {
        let allDay = CalendarEvent(
            accountID: SampleData.workCalendar.accountID, id: try EventID("all-day"), calendarID: SampleData.workCalendar.calendarID,
            title: "終日", schedule: .allDay(try DayRange(start: today, dayCount: 2, calendar: SampleData.calendar))
        )
        let popover = await loaded([allDay])
        #expect(popover.section(of: today).rows.map(\.emphasis) == [.none])
        #expect(popover.section(of: tomorrow).rows.map(\.emphasis) == [.none])
        #expect(popover.selectedDaySchedule.allDay.map(\.emphasis) == [.none])
    }

    @Test func 含めないカレンダーの予定には付かず_次の対象の予定に付く() async throws {
        let events = [
            try timed("対象外の進行中", from: at(24, 11), to: at(24, 13), owner: SampleData.personalCalendar),
            try timed("対象外の今後", from: at(24, 13), to: at(24, 14), owner: SampleData.personalCalendar),
            try timed("対象", from: at(24, 15), to: at(24, 16)),
        ]
        let popover = await loaded(events, excluded: [SampleData.personalCalendar])
        #expect(emphasized(popover, on: today) == ["対象": .next])
    }

    @Test func 詳細で残り時間の対象から外すと_次の予定が後の予定に移る() async throws {
        let popover = await Harness().loadedPopover()
        let row = try #require(popover.section(of: today).rows.first { $0.title == "デザインレビュー" })
        popover.showDetail(of: row)
        await popover.setIncludedInCountdown(false)
        #expect(emphasized(popover, on: today) == ["夕食": .next])
    }

    @Test func 今日に次の予定がなければ_24時間未満の明日の予定に付く() async throws {
        let events = [
            try timed("明日", from: at(25, 9), to: at(25, 10)),
            try timed("明日の後の予定", from: at(25, 11), to: at(25, 12)),
        ]
        let popover = await loaded(events, now: at(24, 22))
        #expect(emphasized(popover, on: tomorrow) == ["明日": .next])
    }

    @Test func 開始まで24時間以上ある予定には付かない() async throws {
        let popover = await loaded([try timed("明日の昼", from: at(25, 12), to: at(25, 13))])
        #expect(popover.section(of: tomorrow).rows.map(\.emphasis) == [.none])
    }

    @Test func 日をまたぐ予定は_次の予定なら始まる日にだけ付く() async throws {
        let popover = await loaded([try timed("夜行", from: at(24, 23), to: at(25, 6))])
        #expect(emphasized(popover, on: today) == ["夜行": .next])
        #expect(popover.section(of: tomorrow).rows.map(\.emphasis) == [.none])
    }

    @Test func 日をまたぐ進行中の予定は_今日にだけ付く() async throws {
        let popover = await loaded([try timed("夜行", from: at(23, 23), to: at(25, 6))])
        #expect(emphasized(popover, on: today) == ["夜行": .ongoing])
        #expect(popover.section(of: SampleData.day(2026, 10, 23)).rows.map(\.emphasis) == [.none])
        #expect(popover.section(of: tomorrow).rows.map(\.emphasis) == [.none])
    }

    @Test func 日の欄にも同じ判定が付く() async throws {
        let popover = await loaded(SampleData.events, now: at(24, 14, 30))
        let blocks = popover.selectedDaySchedule.blocks
        let emphases = Dictionary(blocks.map { ($0.item.title, $0.item.emphasis) }, uniquingKeysWith: { first, _ in first })
        #expect(emphases == ["朝会": .none, "デザインレビュー": .ongoing, "辞退した会議": .none, "夕食": .next])
    }

    @Test func 明日を選んだ日の欄にも次の予定が付く() async throws {
        let popover = await loaded([try timed("明日", from: at(25, 9), to: at(25, 10))], now: at(24, 22))
        popover.select(tomorrow)
        #expect(popover.selectedDaySchedule.blocks.map(\.item.emphasis) == [.next])
    }

    @Test func 読み上げは次の予定か進行中を先頭に付ける() async throws {
        let popover = await loaded(SampleData.events, now: at(24, 14, 30))
        let rows = popover.section(of: today).rows
        let ongoing = try #require(rows.first { $0.title == "デザインレビュー" })
        let next = try #require(rows.first { $0.title == "夕食" })
        let past = try #require(rows.first { $0.title == "朝会" })
        #expect(ongoing.accessibilityLabel.hasPrefix("進行中、\(ongoing.timeText)、デザインレビュー"))
        #expect(next.accessibilityLabel.hasPrefix("次の予定、\(next.timeText)、夕食"))
        #expect(past.accessibilityLabel.hasPrefix("\(past.timeText)、朝会"))

        let blocks = popover.selectedDaySchedule.blocks
        let ongoingBlock = try #require(blocks.first { $0.item.title == "デザインレビュー" })
        let nextBlock = try #require(blocks.first { $0.item.title == "夕食" })
        #expect(ongoingBlock.item.accessibilityLabel.hasPrefix("進行中、\(ongoingBlock.item.timeText)、デザインレビュー"))
        #expect(nextBlock.item.accessibilityLabel.hasPrefix("次の予定、\(nextBlock.item.timeText)、夕食"))
    }

    @Test func 詳細にも一覧と同じ判定が付く() async throws {
        let popover = await loaded(SampleData.events, now: at(24, 14, 30))
        func detailEmphasis(_ title: String) throws -> EventEmphasis? {
            popover.showDetail(of: try #require(popover.section(of: today).rows.first { $0.title == title }))
            defer { popover.closeDetail() }
            return popover.eventDetail?.emphasis
        }
        #expect(try detailEmphasis("デザインレビュー") == .ongoing)
        #expect(try detailEmphasis("夕食") == .next)
        #expect(try detailEmphasis("朝会") == EventEmphasis.none)
        #expect(try detailEmphasis("辞退した会議") == EventEmphasis.none)
    }

    @Test func 日をまたぐ予定の詳細は_どの日から開いても同じ判定になる() async throws {
        let ongoing = await loaded([try timed("夜行", from: at(23, 23), to: at(25, 6))])
        for day in [SampleData.day(2026, 10, 23), today, tomorrow] {
            ongoing.showDetail(of: try #require(ongoing.section(of: day).rows.first))
            #expect(ongoing.eventDetail?.emphasis == .ongoing)
            ongoing.closeDetail()
        }
        let next = await loaded([try timed("夜行", from: at(24, 23), to: at(25, 6))])
        next.showDetail(of: try #require(next.section(of: tomorrow).rows.first))
        #expect(next.eventDetail?.emphasis == .next)
    }

    // MARK: 詳細の「参加」の位置と塗り

    @Test(arguments: [("デザインレビュー", true), ("朝会", false), ("夕食", false)])
    func 参加を先に出して塗るのは次の予定の詳細だけ(title: String, isNext: Bool) async throws {
        let popover = await Harness().loadedPopover()
        popover.showDetail(of: try #require(popover.section(of: today).rows.first { $0.title == title }))
        let detail = try #require(popover.eventDetail)
        #expect(detail.joinComesFirst == isNext)
        #expect(detail.isJoinProminent == isNext)
    }

    /// 次の予定の、回答できる招待。
    private func invitation(_ attendance: AttendanceStatus = .needsAction) throws -> CalendarEvent {
        CalendarEvent(
            accountID: SampleData.workCalendar.accountID, id: try EventID("招待"), calendarID: SampleData.workCalendar.calendarID,
            title: "招待", schedule: .timed(DateInterval(start: at(24, 13), end: at(24, 14))),
            participants: [
                try EventParticipant(name: "主催者", emailAddress: nil, attendance: .accepted, isOrganizer: true),
                try EventParticipant(name: "自分", emailAddress: nil, attendance: attendance, isCurrentUser: true),
            ],
            attendance: attendance
        )
    }

    @Test func 次の予定が未回答なら参加を塗らず_回答すると塗る() async throws {
        let popover = await loaded([try invitation()])
        popover.showDetail(of: try #require(popover.section(of: today).rows.first))
        #expect(popover.eventDetail?.emphasis == .next)
        #expect(popover.eventDetail?.awaitsResponse == true)
        #expect(popover.eventDetail?.isJoinProminent == false)
        await popover.respond(.accepted)
        #expect(popover.eventDetail?.awaitsResponse == false)
        #expect(popover.eventDetail?.isJoinProminent == true)
    }

    @Test func 辞退しても参加の位置は変わらず_塗りだけが消える() async throws {
        let popover = await loaded([try invitation(.accepted)])
        let row = try #require(popover.section(of: today).rows.first)
        popover.showDetail(of: row)
        #expect(popover.eventDetail?.joinComesFirst == true)
        await popover.respond(.declined)
        #expect(popover.eventDetail?.emphasis == EventEmphasis.none)
        #expect(popover.eventDetail?.isJoinProminent == false)
        #expect(popover.eventDetail?.joinComesFirst == true)
    }

    @Test func 残り時間の対象から外しても参加の位置は変わらず_開き直すと変わる() async throws {
        let popover = await Harness().loadedPopover()
        let row = try #require(popover.section(of: today).rows.first { $0.title == "デザインレビュー" })
        popover.showDetail(of: row)
        await popover.setIncludedInCountdown(false)
        #expect(popover.eventDetail?.isJoinProminent == false)
        #expect(popover.eventDetail?.joinComesFirst == true)
        popover.closeDetail()
        popover.showDetail(of: row)
        #expect(popover.eventDetail?.joinComesFirst == false)
    }

    @Test func 一覧の状態の語は_次の予定と未回答を並べる() async throws {
        let popover = await loaded([try invitation()] + [try timed("後の予定", from: at(24, 15), to: at(24, 16))])
        let rows = popover.section(of: today).rows
        #expect(rows.map(\.statusLabels) == [["次の予定", "未回答"], []])
        let ongoing = await loaded([try invitation()], now: at(24, 13, 30))
        #expect(ongoing.section(of: today).rows.map(\.statusLabels) == [["進行中", "未回答"]])
        let declined = await loaded([try invitation(.declined)])
        #expect(declined.section(of: today).rows.map(\.statusLabels) == [["辞退"]])
    }

    @Test func 日を丸ごと埋める進行中の予定は_終日の欄でも強調する() async throws {
        let popover = await loaded([try timed("夜行", from: at(23, 23), to: at(25, 6))])
        #expect(popover.selectedDaySchedule.allDay.map(\.emphasis) == [.ongoing])
    }

    @Test func 時刻の経過で作り直すのは今日と明日の一覧だけ() async throws {
        let popover = await Harness().loadedPopover()
        #expect(!popover.section(of: SampleData.day(2026, 10, 23)).changesWithTime)
        #expect(popover.section(of: today).changesWithTime)
        #expect(popover.section(of: tomorrow).changesWithTime)
        #expect(!popover.section(of: SampleData.day(2026, 10, 26)).changesWithTime)
    }

    @Test func 日の欄の見出しは今日と明日にだけ語を添える() async throws {
        let popover = await Harness().loadedPopover()
        #expect(popover.selectedDayHeader.title == popover.section(of: today).title)
        #expect(popover.selectedDayHeader.relativeLabel == "今日")
        popover.select(tomorrow)
        #expect(popover.selectedDayHeader.title == popover.section(of: tomorrow).title)
        #expect(popover.selectedDayHeader.relativeLabel == "明日")
        popover.select(SampleData.day(2026, 10, 23))
        #expect(popover.selectedDayHeader.relativeLabel == nil)
    }
}
