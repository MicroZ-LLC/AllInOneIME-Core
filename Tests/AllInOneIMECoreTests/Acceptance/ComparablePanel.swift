import Foundation
@testable import AllInOneIMECore
import AllInOneIMETestSupport

extension PanelModel {
    var comparable: PanelModel {
        var panel = ProcessWideNames.leftOut(of: self)
        panel.detail = detail?.replacingOccurrences(of: #"(?<![\d.])\d+\.\ds\b"#, with: "<seconds>s", options: .regularExpression)
        return panel
    }
}

extension FakeHost {
    var comparablePanel: PanelModel? { panel?.comparable }
}
