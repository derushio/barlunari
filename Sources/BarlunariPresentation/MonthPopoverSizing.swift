import CoreGraphics
import BarlunariDomain

/// 月表示のポップオーバーの大きさと、その中の寸法。SwiftUI に依存しない。
///
/// 大きさは、ポップオーバーを出す画面の可視領域（`NSScreen.visibleFrame`）から求める。目標の大きさを、可視領域から余白を引いた大きさに収め、
/// 下限を下回らせない。週の行の高さは、マス目に使える高さを 6 で割った値（小数を切り捨て）である。
///
/// 幅は、マス目の幅（`targetGridWidth`）を保ったまま、右に日の欄（`dayPaneWidth`）、
/// さらに右に予定の詳細の列（`detailColumnWidth`）を、列の間隔（`columnSpacing`）を空けて足した値である。
/// 可視領域が狭いときに縮むのはマス目の幅で、日の欄と詳細の列の幅は変えない。
/// 余白を引いた可視領域の幅が 3 列の下限（`threeColumnMinimumWidth`）に届かないときは、詳細の列を出さず 2 列にする（`layout(visibleFrame:)`）。
enum MonthPopoverSizing {
    /// 月表示の列の構成。
    enum PaneLayout: Equatable {
        /// マス目と日の欄。詳細と表示するカレンダーの一覧は、日の欄でスケジュールと入れ替える。
        case twoColumn
        /// マス目、日の欄、詳細の列。日の欄は常にスケジュールを出し、詳細と一覧は詳細の列に出す。
        case threeColumn
    }

    /// マス目、日の欄、詳細の列の間隔。
    static let columnSpacing: CGFloat = Theme.Space.l
    /// 日の欄の幅。
    static let dayPaneWidth: CGFloat = 369
    /// 日の欄と、その左の間隔の幅の合計。
    static let dayPaneTotalWidth = dayPaneWidth + columnSpacing
    /// 予定の詳細の列の幅（3 列のとき）。
    static let detailColumnWidth: CGFloat = 349
    /// 詳細の列と、その左の間隔の幅の合計。
    static let detailColumnTotalWidth = detailColumnWidth + columnSpacing
    /// 画面に余裕があるときのマス目の幅（左右の余白を含む）。目標の幅である。
    static let targetGridWidth: CGFloat = 1120
    /// 画面が小さくてもマス目に残す幅（左右の余白を含む）。
    static let minimumGridWidth: CGFloat = 720

    /// 画面に余裕があるときの大きさ（3 列）。高さは、週の行が 164pt になり、1 マスに予定の行が 8 行入る値。
    static let targetSize = CGSize(width: targetGridWidth + dayPaneTotalWidth + detailColumnTotalWidth, height: 1100)
    /// 画面が小さくても下回らせない大きさ（2 列）。
    static let minimumSize = CGSize(width: minimumGridWidth + dayPaneTotalWidth, height: 520)
    /// 3 列で出せる幅の下限。マス目の下限に、日の欄と詳細の列を足した値。
    static let threeColumnMinimumWidth = minimumGridWidth + dayPaneTotalWidth + detailColumnTotalWidth
    /// 可視領域の端から空ける余白。左右と上下のそれぞれに取る。
    static let screenMargin: CGFloat = 24

    /// ポップオーバーの内容の外側の余白。
    static let contentPadding: CGFloat = Theme.Space.l
    /// 見出し、曜日の行、フッターの高さ。マス目に使える高さを決めるため、内容に依らず固定にする。
    static let headerHeight: CGFloat = 28
    static let weekdayRowHeight: CGFloat = 22
    static let footerHeight: CGFloat = 28
    /// 見出し、面、フッターの間隔。
    static let sectionSpacing: CGFloat = Theme.Space.s

    /// 見えている週の数。
    static let visibleWeekCount = WeekTimeline.visibleWeekCount

    /// 列の構成。余白を引いた可視領域の幅が 3 列の下限以上なら 3 列、それより狭ければ 2 列。
    static func layout(visibleFrame: CGRect) -> PaneLayout {
        visibleFrame.width - 2 * screenMargin >= threeColumnMinimumWidth ? .threeColumn : .twoColumn
    }

    /// 余白を引いた可視領域に収め、下限を下回らせない大きさ。
    static func size(visibleFrame: CGRect) -> CGSize {
        let availableWidth = visibleFrame.width - 2 * screenMargin
        let width = switch layout(visibleFrame: visibleFrame) {
        case .threeColumn: min(targetSize.width, availableWidth)
        case .twoColumn: max(minimumSize.width, availableWidth)
        }
        return CGSize(width: width, height: max(minimumSize.height, min(targetSize.height, visibleFrame.height - 2 * screenMargin)))
    }

    /// マス目を含む左の列の幅（余白を除く）。ポップオーバーの幅から、左右の余白、日の欄、詳細の列（3 列のとき）、列の間隔を引いた値。
    static func gridWidth(popoverWidth: CGFloat, layout: PaneLayout) -> CGFloat {
        let detail: CGFloat = layout == .threeColumn ? detailColumnTotalWidth : 0
        return popoverWidth - 2 * contentPadding - dayPaneTotalWidth - detail
    }

    /// 見出し、曜日の行、フッターと、それらの間隔を除いた、マス目に使える高さ。
    static func gridHeight(popoverHeight: CGFloat) -> CGFloat {
        let chrome = 2 * contentPadding + headerHeight + weekdayRowHeight + footerHeight + 2 * sectionSpacing
        return popoverHeight - chrome
    }

    /// 週の行の高さ。マス目に使える高さを見えている週の数で割り、小数を切り捨てる。
    static func rowHeight(popoverHeight: CGFloat) -> CGFloat {
        (gridHeight(popoverHeight: popoverHeight) / CGFloat(visibleWeekCount)).rounded(.down)
    }

    /// マス目、日の欄、詳細の面の高さ。曜日の行と 6 週分の行の高さで、3 つの面の上端と下端をそろえる。
    static func cardHeight(popoverHeight: CGFloat) -> CGFloat {
        weekdayRowHeight + rowHeight(popoverHeight: popoverHeight) * CGFloat(visibleWeekCount)
    }
}
