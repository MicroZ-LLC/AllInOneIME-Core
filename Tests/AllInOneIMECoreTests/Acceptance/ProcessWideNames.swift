import Foundation
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum ProcessWideNames {
    static let before = ["note": "Save a note to ", "agent": "Hand it to "]

    static func leftOut(of row: PanelModel.Row) -> PanelModel.Row {
        guard let words = before[row.text], row.comment.hasPrefix(words) else { return row }
        var row = row
        row.comment = words
        return row
    }

    static func leftOut(of panel: PanelModel) -> PanelModel {
        var panel = panel
        panel.rows = panel.rows.map { leftOut(of: $0) }
        panel.folded = panel.folded.map { leftOut(of: $0) }
        return panel
    }
}
