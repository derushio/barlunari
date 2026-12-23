import BarlunariApplication
import BarlunariDomain
import SwiftUI

/// 設定のタブ。
public enum SettingsTab: CaseIterable, Sendable {
    case general, calendars, countdown

    /// タブの名前。ウインドウのタイトルにもなる。
    public var title: String {
        switch self {
        case .general: "一般"
        case .calendars: "カレンダー"
        case .countdown: "残り時間"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .calendars: "calendar"
        case .countdown: "clock"
        }
    }

    /// 内容の高さ。項目の数が決まっているタブは内容に合わせ、カレンダーの数で変わるタブは固定にしてスクロールする。
    var height: CGFloat {
        switch self {
        case .general: 168
        case .calendars, .countdown: 460
        }
    }
}

/// 設定の 1 つのタブの内容。`SettingsTabViewController` がタブごとに載せる。
public struct SettingsView: View {
    public static let width: CGFloat = 480

    private let viewModel: SettingsViewModel
    private let tab: SettingsTab

    public init(viewModel: SettingsViewModel, tab: SettingsTab) {
        self.viewModel = viewModel
        self.tab = tab
    }

    public var body: some View {
        Group {
            switch tab {
            case .general: GeneralSettingsTab(viewModel: viewModel)
            case .calendars: CalendarsSettingsTab(viewModel: viewModel)
            case .countdown: CountdownSettingsTab(viewModel: viewModel)
            }
        }
        .formStyle(.grouped)
        .frame(width: Self.width, height: tab.height)
        .task { await viewModel.load() }
        .onChange(of: viewModel.changeRevision) { Task { await viewModel.refreshIfChangedElsewhere() } }
    }
}

private struct GeneralSettingsTab: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: Theme.Space.xs) {
                    Toggle("ログイン時に起動", isOn: Binding(
                        get: { viewModel.launchAtLogin },
                        set: { enabled in Task { await viewModel.setLaunchAtLogin(enabled) } }
                    ))
                    if let error = viewModel.launchAtLoginError { SettingsErrorText(error) }
                }
                Toggle("辞退した予定を一覧と日の欄に表示", isOn: Binding(
                    get: { viewModel.showDeclinedEvents },
                    set: { viewModel.setShowDeclinedEvents($0) }
                ))
                Picker("週の始まり", selection: Binding(
                    get: { viewModel.firstWeekday },
                    set: { viewModel.setFirstWeekday($0) }
                )) {
                    Text("システムの設定に従う").tag(Weekday?.none)
                    Divider()
                    ForEach(Weekday.allCases, id: \.self) { weekday in
                        Text(weekday.displayName).tag(Weekday?.some(weekday))
                    }
                }
                .pickerStyle(.menu)
            }
        }
    }
}

/// 操作に失敗したときの文。
private struct SettingsErrorText: View {
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(Theme.Text.meta).foregroundStyle(Theme.Ink.error).fixedSize(horizontal: false, vertical: true)
    }
}

/// カレンダーの色の丸と名前。
private struct CalendarNameLabel: View {
    let calendar: UserCalendar

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: Theme.Space.m) {
            Circle().fill(calendar.color.paletteRoles(colorScheme).accentColor)
                .frame(width: Theme.Size.swatch, height: Theme.Size.swatch)
            Text(calendar.name)
        }
    }
}

/// 読み込み中、案内、エラーを、タブの中央に出す。
private struct SettingsStatus<Actions: View>: View {
    let text: String
    @ViewBuilder let actions: Actions

    var body: some View {
        StatusMessage(text: text) { actions }
            .frame(maxWidth: Theme.Size.statusWidth, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
    }
}

/// メニューバーの残り時間に含めるカレンダーを選ぶタブ。階層のある設定なので、スイッチでなくチェックボックスを使う。
private struct CountdownSettingsTab: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        switch viewModel.calendarsPhase {
        case .idle, .loading:
            LoadingIndicator().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            SettingsStatus(text: message) {}
        case .guide(let guide):
            SettingsStatus(text: guide.message) {}
        case .loaded:
            VStack(alignment: .leading, spacing: 0) {
                Text("メニューバーの残り時間に含めるカレンダー")
                    .font(Theme.Text.heading)
                    .padding(.horizontal, Theme.Space.xxl + Theme.Space.s)
                    .padding(.top, Theme.Space.l)
                list
            }
        }
    }

    private var list: some View {
        Form {
            ForEach(viewModel.calendarSections) { section in
                Section(section.title) {
                    ForEach(section.items) { item in
                        row(item)
                    }
                }
            }
            if !viewModel.excludedCountdownTitles.isEmpty {
                Section("残り時間に含めないタイトル") {
                    ForEach(viewModel.excludedCountdownTitles, id: \.self) { title in
                        titleRow(title)
                    }
                }
            }
            if let error = viewModel.countdownError { SettingsErrorText(error) }
        }
    }

    /// 含めないタイトルの行。タイトルがない予定は「(タイトルなし)」と出す。「含める」を押すと、そのタイトルの選択を消す。
    /// 合成したクリックが届くよう、`.borderless` でなく `.bordered` のボタンにする。
    private func titleRow(_ title: String) -> some View {
        HStack(spacing: Theme.Space.m) {
            Text(title.isEmpty ? "(タイトルなし)" : title)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
            Button("含める") { Task { await viewModel.includeCountdownTitle(title) } }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
    }

    private func row(_ item: CalendarListItem) -> some View {
        HStack(spacing: Theme.Space.m) {
            Toggle(isOn: Binding(
                get: { viewModel.isIncludedInCountdown(item.id) },
                set: { included in Task { await viewModel.setIncludedInCountdown(item.id, isIncluded: included) } }
            )) {
                CalendarNameLabel(calendar: item.calendar)
            }
            .toggleStyle(.checkbox)
            // 非表示のカレンダーは予定を取得しないので、残り時間にも数えない。
            .disabled(!item.isVisible)
            if !item.isVisible {
                Spacer()
                Text("非表示").foregroundStyle(Theme.Ink.secondary)
            }
        }
    }
}

private struct CalendarsSettingsTab: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        switch viewModel.calendarsPhase {
        case .idle, .loading:
            LoadingIndicator().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            SettingsStatus(text: message) { accountsButton }
        case .guide(let guide):
            SettingsStatus(text: guide.message) {
                VStack(spacing: Theme.Space.m) {
                    // カレンダーがないときの操作は、下の「インターネットアカウント」のボタンと同じなので出さない。
                    if guide != .noCalendars {
                        Button(guide.buttonTitle) { Task { await viewModel.perform(guide) } }
                            .buttonStyle(.borderedProminent)
                            .disabled(viewModel.isRequestingAccess)
                    }
                    accountsButton
                }
            }
        case .loaded:
            Form {
                ForEach(viewModel.calendarSections) { section in
                    Section(section.title) {
                        ForEach(section.items) { item in
                            HStack(spacing: Theme.Space.m) {
                                CalendarNameLabel(calendar: item.calendar)
                                Spacer()
                                Toggle(item.calendar.name, isOn: Binding(
                                    get: { item.isVisible },
                                    set: { isVisible in
                                        Task { await viewModel.setVisibility(of: item.id, isVisible: isVisible) }
                                    }
                                ))
                                .labelsHidden()
                            }
                        }
                    }
                }
                if let error = viewModel.calendarsError { SettingsErrorText(error) }
                // アカウントの追加と削除、サインインのし直しは、システム設定で行う。
                Section {
                    LabeledContent("アカウントの追加とサインイン") { accountsButton }
                }
            }
        }
    }

    private var accountsButton: some View {
        Button("「インターネットアカウント」を開く") { viewModel.openInternetAccounts() }
    }
}
