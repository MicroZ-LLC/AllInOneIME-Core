import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct ReportDraftScreenshotAcceptanceTests {
    static func lastLine(_ model: PanelModel?) -> String {
        guard let model else { return "" }
        return model.footer + "\n" + (model.note ?? "")
    }

    private func order(_ rig: ReportDraftRig) -> (copy: Int?, open: Int?) {
        let copy = rig.host.outputs.firstIndex { if case .platform(.reportPicture(.copy)) = $0 { true } else { false } }
        let open = rig.host.outputs.firstIndex { if case let .open(page) = $0 { page.hasPrefix(IssueReport.newIssueAddress) } else { false } }
        return (copy, open)
    }

    @Test func s5_withNoPanelBeforeTheCommandTheFrontWindowGoesOnTheClipboardBeforeThePageOpens() async throws {
        try await withInterfaceLanguage("en") {
            let rig = ReportDraftRig(screenshot: .window)
            rig.type("ab")
            rig.press(FakeHost.escape)
            rig.report("the panel flickers")
            rig.settle()
            #expect(!rig.pictureSteps.contains { if case .copy = $0 { true } else { false } }, "a picture taken before ⏎")
            rig.open()
            let (copy, open) = order(rig)
            #expect(copy != nil && open != nil && copy! < open!, "the picture isn't put on the clipboard before the page opens")
            #expect(rig.pictureSteps.last == .copy(panel: false), "not the front window: \(rig.pictureSteps)")
        }
    }

    @Test func s5_theMenusReportTakesTheFrontWindow() async throws {
        try await withInterfaceLanguage("en") {
            let rig = ReportDraftRig(screenshot: .window)
            _ = rig.host.session.apply(rig.composer.reportIssue())
            rig.settle()
            rig.open()
            #expect(rig.pictureSteps.last == .copy(panel: false), "\(rig.pictureSteps)")
            let (copy, open) = order(rig)
            #expect(copy != nil && open != nil && copy! < open!)
        }
    }

    @Test func s5_thePanelsLastLineSaysTheScreenshotWasCopied() async throws {
        try await withInterfaceLanguage("en") {
            for screenshot in [ReportScreenshot.panel, .window] {
                let rig = ReportDraftRig(screenshot: screenshot)
                rig.report("the panel flickers")
                rig.settle()
                #expect(!Self.lastLine(rig.host.panel).contains("Screenshot copied"), "the screenshot's line on the row that takes none")
                rig.chooseGitHub()
                let line = Self.lastLine(rig.host.panel)
                #if os(macOS)
                #expect(line.contains("Screenshot copied: press ⌘V on the GitHub page"), "\(screenshot): \(line)")
                #else
                #expect(line.contains("Screenshot copied") && line.contains("V on the GitHub page"), "\(screenshot): \(line)")
                #endif
                #expect(line.localizedCaseInsensitiveContains("clipboard"), "it doesn't say it replaces the clipboard: \(line)")
            }
        }
    }

    @Test func s5_theScreenshotLineInChinese() async throws {
        try await withInterfaceLanguage("zh") {
            let rig = ReportDraftRig(screenshot: .window, uiLanguage: "zh")
            rig.report("候选框一直在闪")
            rig.settle()
            rig.chooseGitHub()
            let line = Self.lastLine(rig.host.panel)
            #expect(line.contains("截图已复制") && line.contains("GitHub") && line.contains("V"), "\(line)")
            #expect(line.contains("剪贴板"), "it doesn't say it replaces the clipboard: \(line)")
        }
    }

    @Test func s5_withoutScreenRecordingTheLineSaysNoScreenshotAndNothingAsksForIt() async throws {
        try await withInterfaceLanguage("en") {
            let rig = ReportDraftRig(screenshot: .notAllowed)
            rig.report("the panel flickers")
            rig.settle()
            rig.chooseGitHub()
            let line = Self.lastLine(rig.host.panel)
            #expect(!line.contains("Screenshot copied"), "\(line)")
            #expect(line.localizedCaseInsensitiveContains("screenshot") && line.localizedCaseInsensitiveContains("screen recording"),
                    "the line doesn't say the screenshot is skipped for screen recording: \(line)")
            rig.open()
            #expect(rig.issuePages.count == 1, "the page didn't open without a screenshot")
            #expect(rig.host.opened == rig.issuePages && rig.host.settingsOpened.isEmpty, "something else was opened: \(rig.host.opened)")
            #expect(!rig.pictureSteps.contains(.copy(panel: true)), "a panel picture that was never kept")
        }
    }
}
