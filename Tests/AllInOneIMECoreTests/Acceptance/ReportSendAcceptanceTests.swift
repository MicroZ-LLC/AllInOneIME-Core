import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct ReportSendAcceptanceTests {
    private typealias Preview = ReportDraftPreviewAcceptanceTests

    private func written(_ sentence: String = "the panel flickers", answer: ReportDraftAnswer = .draft(ReportDraftRig.draft),
                         screenshot: ReportScreenshot = .window, uiLanguage: String = "en",
                         service: ReportDraftService = ReportDraftService()) -> ReportDraftRig {
        let rig = ReportDraftRig(answer: answer, screenshot: screenshot, uiLanguage: uiLanguage, service: service)
        rig.report(sentence)
        rig.settle()
        return rig
    }

    private func copies(_ rig: ReportDraftRig) -> [ReportPicture] {
        rig.pictureSteps.filter { if case .copy = $0 { true } else { false } }
    }

    private func expectNothingElse(_ rig: ReportDraftRig, document: String, _ comment: Comment) {
        #expect(rig.host.opened.isEmpty, "something was opened (\(comment)): \(rig.host.opened)")
        #expect(rig.host.copied.isEmpty, "something was put on the clipboard (\(comment)): \(rig.host.copied)")
        #expect(copies(rig).isEmpty, "a screenshot was put on the clipboard (\(comment))")
        #expect(rig.host.document == document && rig.host.typedOut.isEmpty, "something was typed (\(comment)): \(rig.host.document)")
    }

    private func errorText(_ rig: ReportDraftRig) -> String? {
        if case let .error(text) = rig.host.panel?.status { text } else { nil }
    }

    private func waitAWhile(_ rig: ReportDraftRig) {
        rig.host.settle(timeout: 0.3) { false }
    }

    private func waitForTheFirstMessage(_ rig: ReportDraftRig) -> Bool {
        rig.host.settle { rig.service.messages.count == 1 }
    }

    @Test func returnSendsTheWholeReportOnceAndDoesNothingElse() async throws {
        try await withInterfaceLanguage("en") {
            let problem = "hang 5 min ago: $s11AllInOneIME15InputControllerC6handleyyF"
            let rig = ReportDraftRig(problems: [problem], screenshot: .window)
            rig.type("ab")
            rig.press(FakeHost.escape)
            rig.report("候选框一直在闪")
            rig.settle()
            let issue = try #require(rig.composer.pendingIssue)
            let document = rig.host.document, pictures = rig.pictureSteps
            #expect(rig.host.panel?.highlighted == 0, "the first row isn't chosen")
            rig.send()
            #expect(rig.service.messages.count == 1, "sent \(rig.service.messages.count) times")
            let message = try #require(rig.service.messages.first)
            #expect(message.title == "Candidates disappear after picking one")
            #expect(message.body.contains("The candidate panel closed after a candidate was picked."), "the draft: \(message.body)")
            #expect(message.body.contains("候选框一直在闪"), "the reporter's words: \(message.body)")
            #expect(issue.lines.allSatisfy { message.body.contains($0) }, "the diagnostics: \(message.body)")
            #expect(!issue.facts.isEmpty && issue.facts.allSatisfy { message.body.contains($0) }, "the facts: \(message.body)")
            #expect(message.body.contains(ReportDraftRig.app) && message.body.contains(problem), "\(message.body)")
            #expect(!issue.trace.isEmpty && issue.trace.allSatisfy { message.body.contains($0) }, "the trace: \(message.body)")
            #expect(rig.requests.count == 1, "the AI was asked again")
            #expect(rig.pictureSteps == pictures, "a picture was taken by ⏎: \(rig.pictureSteps)")
            expectNothingElse(rig, document: document, "⏎")
        }
    }

    @Test func theTemplateIsSentTheSameWay() async throws {
        try await withInterfaceLanguage("en") {
            let rig = written(answer: .httpError(500))
            let document = rig.host.document
            rig.send()
            #expect(rig.service.messages.count == 1)
            let message = try #require(rig.service.messages.first)
            #expect(message.title == "the panel flickers" && message.body.contains("the panel flickers"), "\(message)")
            #expect(message.body.contains("What happened"), "\(message.body)")
            expectNothingElse(rig, document: document, "the template")
        }
    }

    @Test func nothingIsSentBeforeReturnAndThePanelSaysWhatWillBe() async throws {
        try await withInterfaceLanguage("en") {
            let rig = ReportDraftRig(screenshot: .window)
            rig.report("the panel flickers")
            #expect(Preview.saysNothingSent(ReportDraftRig.texts(rig.host.panel)), "\(ReportDraftRig.texts(rig.host.panel))")
            rig.settle()
            waitAWhile(rig)
            #expect(rig.service.messages.isEmpty, "sent before ⏎: \(rig.service.messages)")
            let texts = ReportDraftRig.texts(rig.host.panel)
            #expect(Preview.saysWhatReturnSends(texts), "\(texts)")
            let issue = try #require(rig.composer.pendingIssue)
            for line in issue.lines + issue.facts {
                #expect(texts.contains { $0.contains(line) }, "the panel doesn't list \(line): \(texts)")
            }
            #expect(rig.host.panel?.rows.count == 2, "\(rig.host.panel?.rows.map(\.text) ?? [])")
        }
    }

    @Test func gitHubIsTheLastRowAndSendsNothingToUs() async {
        await withInterfaceLanguage("en") {
            let rig = written()
            #expect(rig.host.panel?.rows.last?.text == "Post it publicly on GitHub")
            rig.host.press(FakeHost.down)
            #expect(rig.host.panel?.highlighted == 1 && rig.host.opened.isEmpty && copies(rig).isEmpty, "↓ alone did something")
            rig.host.press(FakeHost.enter)
            waitAWhile(rig)
            #expect(rig.issuePages.count == 1 && copies(rig).count == 1, "\(rig.host.opened), \(rig.pictureSteps)")
            #expect(rig.service.messages.isEmpty, "\(rig.service.messages)")
        }
    }

    @Test func goingBackUpFromGitHubsRowSendsToUs() async {
        await withInterfaceLanguage("en") {
            let rig = written()
            let document = rig.host.document
            rig.host.press(FakeHost.down)
            rig.host.press(FakeHost.up)
            rig.send()
            #expect(rig.service.messages.count == 1)
            expectNothingElse(rig, document: document, "↓ ↑ ⏎")
        }
    }

    @Test func aSecondReturnWhileSendingDoesNotSendTwice() async {
        await withInterfaceLanguage("en") {
            let service = ReportDraftService(held: true)
            defer { service.answer() }
            let rig = written(service: service)
            let document = rig.host.document
            rig.host.press(FakeHost.enter)
            #expect(waitForTheFirstMessage(rig), "⏎ sent nothing")
            #expect(Preview.says(ReportDraftRig.texts(rig.host.panel), ["sending"]), "\(ReportDraftRig.texts(rig.host.panel))")
            #expect(rig.host.noticeAlone == nil, "thanked before it was sent")
            rig.host.press(FakeHost.enter)
            rig.host.press(FakeHost.enter)
            waitAWhile(rig)
            #expect(service.messages.count == 1, "sent \(service.messages.count) times")
            service.answer()
            #expect(rig.settle(), "the sending never ended")
            waitAWhile(rig)
            #expect(service.messages.count == 1, "sent \(service.messages.count) times")
            expectNothingElse(rig, document: document, "⏎ three times")
        }
    }

    @Test func onceSentThePanelClosesAndAShortNoticeThanks() async throws {
        try await withInterfaceLanguage("en") {
            let rig = written()
            rig.send()
            #expect(rig.service.messages.count == 1)
            #expect(rig.host.panel == nil && rig.composer.pendingIssue == nil, "the report is still shown")
            let notice = try #require(rig.host.noticeAlone, "no notice after sending")
            #expect(notice.localizedCaseInsensitiveContains("thank") && notice.count <= 60 && !notice.contains("\n"), "\(notice)")
        }
    }

    @Test func aFailureKeepsTheReportAndOffersThreeWays() async throws {
        try await withInterfaceLanguage("en") {
            let rig = written(service: ReportDraftService(refusals: 1))
            let issue = try #require(rig.composer.pendingIssue)
            let document = rig.host.document
            rig.send()
            #expect(rig.composer.pendingIssue == issue, "the report is gone")
            let error = try #require(errorText(rig), "no error: \(ReportDraftRig.texts(rig.host.panel))")
            #expect(error.localizedCaseInsensitiveContains("sent") && (error.contains("n't") || error.contains("not")), "\(error)")
            let rows = rig.host.panel?.rows ?? []
            #expect(rows.count == 3 && rig.host.panel?.highlighted == 0, "\(rows.map(\.text))")
            #expect(rows.first?.text.contains(issue.title) == true, "\(rows.map(\.text))")
            #expect(rows.dropFirst().first?.text.localizedCaseInsensitiveContains("copy") == true, "\(rows.map(\.text))")
            #expect(rows.last?.text.contains("GitHub") == true, "\(rows.map(\.text))")
            expectNothingElse(rig, document: document, "a failure")
            rig.send()
            #expect(rig.service.messages.count == 2 && rig.service.messages.first == rig.service.messages.last, "not the same report again")
            #expect(rig.host.panel == nil && rig.host.noticeAlone?.localizedCaseInsensitiveContains("thank") == true)
            expectNothingElse(rig, document: document, "sent again")
        }
    }

    @Test func aReportThatWasNotSentCanBeCopied() async throws {
        try await withInterfaceLanguage("en") {
            let rig = written(service: ReportDraftService(refusals: 1))
            let document = rig.host.document
            rig.send()
            let message = try #require(rig.service.messages.first)
            rig.host.press(FakeHost.down)
            rig.host.press(FakeHost.enter)
            waitAWhile(rig)
            let copied = try #require(rig.host.copied.first, "nothing was copied")
            #expect(rig.host.copied.count == 1 && copied.contains(message.title) && copied.contains(message.body), "\(copied)")
            #expect(rig.service.messages.count == 1 && rig.host.opened.isEmpty && copies(rig).isEmpty && rig.host.document == document)
        }
    }

    @Test func aReportThatWasNotSentCanGoOnGitHub() async {
        await withInterfaceLanguage("en") {
            let rig = written(service: ReportDraftService(refusals: 1))
            rig.send()
            rig.open()
            #expect(rig.issuePages.count == 1 && rig.openedIssue?.title == "Candidates disappear after picking one", "\(rig.host.opened)")
            #expect(rig.service.messages.count == 1 && copies(rig).count == 1)
        }
    }

    @Test func escBeforeReturnSendsAndOpensNothingOnAnyRow() async {
        await withInterfaceLanguage("en") {
            for downs in 0...1 {
                let rig = written()
                let document = rig.host.document
                for _ in 0..<downs { rig.host.press(FakeHost.down) }
                rig.host.press(FakeHost.escape)
                waitAWhile(rig)
                #expect(rig.service.messages.isEmpty, "Esc on row \(downs) sent the report")
                expectNothingElse(rig, document: document, "Esc on row \(downs)")
            }
        }
    }

    @Test func nothingIsSentDuringSecureInput() async {
        await withInterfaceLanguage("en") {
            for told in ["the field", "the system"] {
                let rig = written()
                let document = rig.host.document
                if told == "the field" { rig.host.secure = true } else { rig.host.session.services.secureInputActive = { true } }
                rig.host.press(FakeHost.enter)
                waitAWhile(rig)
                #expect(rig.service.messages.isEmpty, "sent during secure input told by \(told)")
                expectNothingElse(rig, document: document, "secure input told by \(told)")
            }
        }
    }

    @Test func theInterfaceInChinese() async {
        await withInterfaceLanguage("zh") {
            let rig = ReportDraftRig(uiLanguage: "zh", service: ReportDraftService(refusals: 1))
            rig.report("候选框一直在闪")
            #expect(Preview.says(ReportDraftRig.texts(rig.host.panel), ["之前", "不会", "发给我们", Platform.current.terms.enter]),
                    "while written: \(ReportDraftRig.texts(rig.host.panel))")
            rig.settle()
            let texts = ReportDraftRig.texts(rig.host.panel)
            #expect(Preview.says(texts, ["发给我们", "不公开", "截图"]), "written: \(texts)")
            let gitHub = rig.host.panel?.rows.last?.text ?? ""
            #expect(gitHub.contains("GitHub") && gitHub.contains("公开"), "\(gitHub)")
            rig.host.press(FakeHost.enter)
            #expect(Preview.says(ReportDraftRig.texts(rig.host.panel), ["正在发送"]), "\(ReportDraftRig.texts(rig.host.panel))")
            rig.settle()
            #expect(errorText(rig)?.contains("没有发出去") == true, "\(ReportDraftRig.texts(rig.host.panel))")
            #expect(rig.host.panel?.rows.dropFirst().first?.text.contains("复制") == true)
            rig.send()
            #expect(rig.host.noticeAlone?.contains("谢谢") == true, "\(rig.host.noticeAlone ?? "no notice")")
        }
    }
}
