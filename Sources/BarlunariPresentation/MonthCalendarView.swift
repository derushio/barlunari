import BarlunariDomain
import SwiftUI

/// 月表示。予定をマス目の中に並べた、大きな 1 枚のカレンダーと、その右の日の欄と詳細の列。
///
/// 上に見出し、中央にマス目・日の欄・詳細（可視領域が狭いときは出さない）の 3 つの面、下に全体の幅のフッターを置く。
/// 面の上端と下端はそろえ、間は線でなく間隔で分ける。見出し、曜日の行、フッターの高さは固定で、マス目に使える高さを `MonthPopoverSizing` が求める。
/// 案内とエラーは、マス目の上の中央に重ねる。
/// この View は ViewModel の値を読まない。マス目の View にも、日の欄の状態で変わる引数や環境の値を渡さない
/// （渡すと、日の欄を切り替えるたびにマス目の全行が評価し直される）。
struct MonthCalendarView: View {
    let viewModel: CalendarPopoverViewModel
    let openSettings: @MainActor () -> Void
    let quit: @MainActor () -> Void
    let visibleFrame: CGRect

    var body: some View {
        let size = MonthPopoverSizing.size(visibleFrame: visibleFrame)
        let rowHeight = MonthPopoverSizing.rowHeight(popoverHeight: size.height)
        let cardHeight = MonthPopoverSizing.cardHeight(popoverHeight: size.height)
        let layout = MonthPopoverSizing.layout(visibleFrame: visibleFrame)
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: MonthPopoverSizing.columnSpacing) {
                VStack(spacing: MonthPopoverSizing.sectionSpacing) {
                    PopoverHeader(viewModel: viewModel)
                        .frame(height: MonthPopoverSizing.headerHeight)
                    gridCard(rowHeight: rowHeight).frame(height: cardHeight).card()
                }
                .frame(width: MonthPopoverSizing.gridWidth(popoverWidth: size.width, layout: layout))
                MonthDayPane(viewModel: viewModel, showsDetail: layout == .twoColumn, cardHeight: cardHeight)
                    .frame(width: MonthPopoverSizing.dayPaneWidth)
                if layout == .threeColumn {
                    MonthDetailColumn(viewModel: viewModel)
                        .frame(width: MonthPopoverSizing.detailColumnWidth, height: cardHeight)
                        .card()
                        .padding(.top, MonthPopoverSizing.headerHeight + MonthPopoverSizing.sectionSpacing)
                }
            }
            Spacer(minLength: 0)
            PopoverFooter(viewModel: viewModel, openSettings: openSettings, quit: quit)
                .frame(height: MonthPopoverSizing.footerHeight)
        }
        .padding(MonthPopoverSizing.contentPadding)
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    private func gridCard(rowHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            WeekdayHeaderRow(viewModel: viewModel)
                .frame(height: MonthPopoverSizing.weekdayRowHeight)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.Fill.grid).frame(height: Theme.Line.hairline) }
            ZStack(alignment: .topLeading) {
                WeekScrollView(
                    viewModel: viewModel, rowHeight: rowHeight,
                    viewportHeight: rowHeight * CGFloat(MonthPopoverSizing.visibleWeekCount),
                    preparesMonthEvents: true,
                    row: { MonthWeekCellsRow(viewModel: viewModel, weekIndex: $0) },
                    shade: { MonthShadeStrip(viewModel: viewModel, rowHeight: rowHeight) },
                    upperRow: { MonthWeekRowView(viewModel: viewModel, weekIndex: $0, rowHeight: rowHeight) }
                )
                MonthStatusOverlay(viewModel: viewModel)
            }
            .clipped()
        }
    }
}

/// 案内（許可の依頼など）とエラーを、マス目の上の中央に重ねて出す。読む値は `phase` と `isRequestingAccess`。
private struct MonthStatusOverlay: View {
    let viewModel: CalendarPopoverViewModel

    var body: some View {
        switch viewModel.phase {
        case .guide(let guide):
            panel(guide.message) {
                Button(guide.buttonTitle) { Task { await viewModel.perform(guide) } }
                    .buttonStyle(ActionButtonStyle(isProminent: true, height: Theme.Size.action))
                    .disabled(viewModel.isRequestingAccess)
            }
        case .failed(let text):
            panel(text) {
                Button("再試行") { viewModel.reload() }.buttonStyle(ActionButtonStyle(height: Theme.Size.action))
            }
        case .idle, .loading, .loaded:
            EmptyView()
        }
    }

    private func panel<Actions: View>(_ text: String, @ViewBuilder actions: () -> Actions) -> some View {
        StatusMessage(text: text, actions: actions)
            .frame(width: 380)
            .background(Color(nsColor: .windowBackgroundColor))
            .card()
            .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
