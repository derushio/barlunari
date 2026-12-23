import AppKit
import SwiftUI

/// 設定のタブを、ウインドウのツールバーに並べて切り替える。ウインドウのタイトルは選んでいるタブの名前になり、高さはタブの内容に合わせて変わる。
@MainActor
public final class SettingsTabViewController: NSTabViewController {
    public init(viewModel: SettingsViewModel) {
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        for tab in SettingsTab.allCases {
            let controller = NSHostingController(rootView: SettingsView(viewModel: viewModel, tab: tab))
            controller.sizingOptions = .preferredContentSize
            controller.title = tab.title
            let item = NSTabViewItem(viewController: controller)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.systemImage, accessibilityDescription: nil)
            addTabViewItem(item)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) は使わない")
    }

    override public func tabView(_ tabView: NSTabView, willSelect tabViewItem: NSTabViewItem?) {
        transitionOptions = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? [] : [.crossfade, .allowUserInteraction]
        super.tabView(tabView, willSelect: tabViewItem)
    }

    override public func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        guard let window = view.window else { return }
        // 上端を保ったまま、選んだタブの内容の高さに合わせる。
        let height = window.frameRect(forContentRect: NSRect(origin: .zero, size: selectedContentSize)).height
        let frame = NSRect(x: window.frame.minX, y: window.frame.maxY - height, width: window.frame.width, height: height)
        window.setFrame(frame, display: true, animate: window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// タブを選ぶ。
    public func select(_ tab: SettingsTab) {
        guard let index = SettingsTab.allCases.firstIndex(of: tab) else { return }
        selectedTabViewItemIndex = index
    }

    /// 選んでいるタブの内容の大きさ。
    public var selectedContentSize: CGSize {
        CGSize(width: SettingsView.width, height: SettingsTab.allCases[max(selectedTabViewItemIndex, 0)].height)
    }
}

/// 設定のウインドウ。`NSWindow` に `SettingsTabViewController` を載せ、同じウインドウを使い回す。位置は保存する。
@MainActor
public final class SettingsWindowController {
    /// 位置の保存名。
    static let frameAutosaveName = "BarlunariSettings"

    private let viewModel: SettingsViewModel
    private var window: NSWindow?

    public init(viewModel: SettingsViewModel) {
        self.viewModel = viewModel
    }

    /// 設定を開く。利用者が押したときだけ呼ばれるので、アプリを前面にしてフォーカスを得る。
    public func show() {
        let window = window ?? makeWindow()
        self.window = window
        // LSUIElement のアプリは前面にならないため、先にアクティブにしないとウインドウが背面に開く。
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let (window, tabs) = Self.makeWindow(viewModel: viewModel)
        window.center()
        // 保存された位置があれば、ここで復元される。大きさも一緒に復元されるので、上端を保ったままタブの内容の大きさに戻す。
        window.setFrameAutosaveName(Self.frameAutosaveName)
        let topLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        window.setContentSize(tabs.selectedContentSize)
        window.setFrameTopLeftPoint(topLeft)
        return window
    }

    /// 設定のウインドウを作る。スナップショットと操作ツールも、アプリと同じウインドウで確かめるために使う。画面には出さない。
    public static func makeWindow(viewModel: SettingsViewModel) -> (window: NSWindow, tabs: SettingsTabViewController) {
        let tabs = SettingsTabViewController(viewModel: viewModel)
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.setContentSize(tabs.selectedContentSize)
        return (window, tabs)
    }
}
