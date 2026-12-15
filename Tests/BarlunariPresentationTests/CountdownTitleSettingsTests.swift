import Foundation
import BarlunariApplication
import BarlunariDomain
import BarlunariPreviewSupport
import Testing

@testable import BarlunariPresentation

/// 設定の「残り時間」タブの、残り時間に含めないタイトルの一覧。設定画面の ViewModel と、メニューバーの残り時間、ポップオーバーを通して確かめる。
@MainActor
@Suite(.timeLimit(.minutes(1))) struct CountdownTitleSettingsTests {
    func harness(excluding titles: [String]) async throws -> Harness {
        let harness = Harness(events: SampleData.titleRuleEvents)
        try await harness.countdownSettings.update { settings in
            for title in titles { settings.set(title, isTarget: false) }
        }
        return harness
    }

    @Test func 読み込むと対象外のタイトルが自然な順に並ぶ() async throws {
        let harness = try await harness(excluding: ["zebra", "Item 10", "Item 2", ""])
        await harness.settings.load()
        #expect(harness.settings.excludedCountdownTitles == ["", "Item 2", "Item 10", "zebra"])
    }

    @Test func 対象を選んだタイトルは一覧に出さない() async throws {
        let harness = try await harness(excluding: ["朝会"])
        try await harness.countdownSettings.update { $0.set("定例", isTarget: true) }
        await harness.settings.load()
        #expect(harness.settings.excludedCountdownTitles == ["朝会"])
    }

    @Test func 設定がなければ一覧は空() async throws {
        let harness = try await harness(excluding: [])
        await harness.settings.load()
        #expect(harness.settings.excludedCountdownTitles.isEmpty)
    }

    @Test func 含めるを押すとタイトルの選択を消して保存し変更を通知する() async throws {
        let harness = try await harness(excluding: ["朝会", "定例"])
        let settings = harness.settings
        await settings.load()

        await settings.includeCountdownTitle("朝会")

        #expect(settings.excludedCountdownTitles == ["定例"])
        #expect(settings.countdownError == nil)
        #expect(await harness.countdownSettings.load().choices == ["定例": false])
        #expect(harness.notifier.revision == 1)
    }

    @Test func 戻すとそのタイトルの予定がまた残り時間の対象になる() async throws {
        let harness = try await harness(excluding: ["朝会"])
        let popover = await harness.loadedPopover()
        let event = try #require(SampleData.titleRuleEvents.first { $0.id.eventID.rawValue == "title-same" })
        popover.showDetail(of: event.id)
        #expect(popover.eventDetail?.includedInCountdown == false)

        await harness.settings.load()
        await harness.settings.includeCountdownTitle("朝会")
        popover.reload()
        await popover.waitForLoad()

        popover.showDetail(of: event.id)
        #expect(popover.eventDetail?.includedInCountdown == true)
    }

    @Test func 保存に失敗したら一覧に戻しエラーを出し通知しない() async throws {
        struct SaveFailure: Error {}
        let harness = try await harness(excluding: ["朝会"])
        let settings = harness.settings
        await settings.load()
        await harness.countdownSettings.setFailure(SaveFailure())

        await settings.includeCountdownTitle("朝会")

        #expect(settings.excludedCountdownTitles == ["朝会"])
        #expect(settings.countdownError == "予期しないエラーが発生しました。もう一度お試しください。")
        #expect(harness.notifier.revision == 0)
        #expect(await harness.countdownSettings.load().choices == ["朝会": false])
    }

    @Test func 同じタイトルの予定はメニューバーの残り時間に数えない() async throws {
        let harness = try await harness(excluding: ["朝会"])
        harness.countdown.start()
        await harness.countdown.waitForLoad()
        #expect(harness.countdown.displayText != nil)
        let policy = await LoadCountdownTargetPolicyUseCase(
            titleSettingsRepository: harness.countdownSettings,
            calendarSettingsRepository: harness.countdownCalendarSettings,
            migrateEventChoices: MigrateCountdownEventChoicesUseCase(
                authorizer: harness.authorizer, calendarRepository: harness.calendarRepository, eventRepository: harness.eventRepository,
                legacyStore: harness.legacyCountdownChoices, titleSettingsRepository: harness.countdownSettings,
                calendarSettingsRepository: harness.countdownCalendarSettings
            )
        ).execute()
        for event in SampleData.titleRuleEvents where event.title == "朝会" {
            #expect(!policy.isTarget(event))
        }
    }

    @Test func ポップオーバーより先に設定を開いても以前の形式の選択が一覧に出る() async throws {
        let off = try #require(SampleData.titleRuleEvents.first { $0.id.eventID.rawValue == "title-same" })
        let harness = Harness(
            events: SampleData.titleRuleEvents,
            legacyCountdownChoices: LegacyCountdownEventChoices(choices: [off.id: false])
        )
        await harness.settings.load()
        #expect(harness.settings.excludedCountdownTitles == ["朝会"])
        #expect(await harness.legacyCountdownChoices.load().isEmpty)
    }
}
