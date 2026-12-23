import AppKit
import Testing

@testable import BarlunariPresentation

/// 設定のウインドウのタブ。ウインドウは画面に出さない。
@MainActor
@Suite struct SettingsWindowTests {
    private func makeWindow() -> (window: NSWindow, tabs: SettingsTabViewController) {
        SettingsWindowController.makeWindow(viewModel: Harness().settings)
    }

    @Test func タブは一般_カレンダー_残り時間の順に並ぶ() {
        let (window, tabs) = makeWindow()
        #expect(SettingsTab.allCases == [.general, .calendars, .countdown])
        #expect(tabs.tabViewItems.map(\.label) == ["一般", "カレンダー", "残り時間"])
        #expect(tabs.tabViewItems.allSatisfy { $0.image != nil })
        #expect(tabs.tabStyle == .toolbar)
        #expect(tabs.selectedTabViewItemIndex == 0)
        #expect(window.toolbarStyle == .preference)
        #expect(!window.isVisible)
    }

    @Test func タブを選ぶとウインドウのタイトルと内容の高さが変わり_上端は動かない() {
        let (window, tabs) = makeWindow()
        let top = window.frame.maxY
        func expectSelected(_ tab: SettingsTab, height: CGFloat) {
            #expect(window.title == tab.title)
            #expect(tabs.selectedContentSize == CGSize(width: 480, height: height))
            #expect(window.contentRect(forFrameRect: window.frame).size == CGSize(width: 480, height: height))
            #expect(window.frame.maxY == top)
            #expect(!window.isVisible)
        }

        expectSelected(.general, height: 168)
        tabs.select(.calendars)
        expectSelected(.calendars, height: 460)
        tabs.select(.countdown)
        expectSelected(.countdown, height: 460)
        tabs.select(.general)
        expectSelected(.general, height: 168)
    }
}
