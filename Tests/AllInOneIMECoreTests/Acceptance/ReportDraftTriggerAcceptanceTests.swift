import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct ReportDraftTriggerAcceptanceTests {
    private func expectStarted(_ rig: ReportDraftRig, sentence: String, _ comment: Comment) throws {
        let issue = try #require(rig.composer.pendingIssue, "no report started: \(comment)")
        #expect(issue.sentence == sentence, "\(comment)")
        #expect(rig.composer.activeCommand?.kind == .report, "\(comment)")
        #expect(rig.host.panel != nil, "the draft isn't shown in the panel: \(comment)")
        #expect(rig.host.noticeAlone == nil, "a notice instead of the draft: \(rig.host.noticeAlone ?? "")")
    }

    @Test func s1_aSentenceAfterTheCommandStartsTheDraftFromIt() async throws {
        try await withInterfaceLanguage("en") {
            let rig = ReportDraftRig()
            rig.report("the candidate panel flickers")
            try expectStarted(rig, sentence: "the candidate panel flickers", "@reportissue with a sentence")
            rig.settle()
            #expect(rig.requestTexts.count == 1 && rig.requestTexts.first?.contains("the candidate panel flickers") == true,
                    "the AI wasn't asked with the sentence: \(rig.requestTexts)")
            rig.open()
            #expect(rig.issuePages.count == 1, "⏎ on GitHub's row didn't open the new-issue page: \(rig.host.opened)")
        }
    }

    @Test func s1_theSentenceCanBeInAnyLanguage() async throws {
        try await withInterfaceLanguage("en") {
            for sentence in ["候选框一直在闪", "Le panneau clignote", "候補が消える"] {
                let rig = ReportDraftRig()
                rig.report(sentence)
                try expectStarted(rig, sentence: sentence, "sentence \(sentence)")
                rig.settle()
                #expect(rig.requestTexts.first?.contains(sentence) == true, "\(sentence) didn't reach the AI: \(rig.requestTexts)")
            }
        }
    }

    @Test func s1_theCommandAloneStartsTheDraftWithNoSentence() async throws {
        try await withInterfaceLanguage("en") {
            let rig = ReportDraftRig()
            rig.report()
            try expectStarted(rig, sentence: "", "@reportissue alone")
            rig.settle()
            #expect(rig.requests.count == 1, "the AI wasn't asked to draft a report with no sentence")
            rig.open()
            #expect(rig.issuePages.count == 1, "⏎ on GitHub's row didn't open the new-issue page: \(rig.host.opened)")
        }
    }

    @Test func s1_theMenuItemStartsTheSameFlowWithAnEmptySentence() async throws {
        try await withInterfaceLanguage("en") {
            let typed = ReportDraftRig()
            typed.host.type("@reportissue ")
            typed.press(FakeHost.enter)
            typed.settle()
            let menu = ReportDraftRig()
            let outputs = menu.host.session.apply(menu.composer.reportIssue())
            #expect(outputs.contains { if case .panel(let model) = $0 { model != nil } else { false } },
                    "the menu's report shows no panel: \(outputs)")
            let issue = try #require(menu.composer.pendingIssue, "the menu item started no report")
            #expect(issue.sentence.isEmpty && menu.composer.activeCommand?.kind == .report)
            menu.settle()
            #expect(menu.requests.count == 1, "the menu's report didn't ask the AI as the command does")
            let system = { (rig: ReportDraftRig) -> String? in
                guard let body = rig.requests.first?.httpBody,
                      let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
                return json["system"] as? String ?? (json["system"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()
            }
            #expect(system(menu) != nil && system(menu) == system(typed), "the menu's request isn't the command's")
            #expect(menu.composer.pendingIssue?.title == typed.composer.pendingIssue?.title, "a different draft")
            menu.open()
            #expect(menu.issuePages.count == 1, "⏎ on GitHub's row didn't open the menu's report: \(menu.host.opened)")
        }
    }
}
