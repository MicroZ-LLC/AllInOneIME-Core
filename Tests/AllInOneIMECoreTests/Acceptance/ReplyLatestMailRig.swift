import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

enum ReplyLatestMailRig {
    typealias Rig = ReplyOwnLastRig

    static let title = "Review - alex@example.com - Example Mail"
    static let ann = "Ann Lee <ann@example.com>\nto me\nShall we meet on Thursday?"
    static let own = "Alex Example <alex@example.com>\nto Ann\n" + Rig.body

    enum Way: String, CaseIterable, Sendable { case window, page }

    struct Asked {
        let prompt: PromptText
        let noticed: Bool
        let way: Way

        var before: String { ("\n" + prompt.text).components(separatedBy: "\n<\(way.rawValue)>\n")[0] }
        var userLine: String? { before.components(separatedBy: "\n").first { $0.hasPrefix("The user is: ") } }
    }

    static func mail(_ thread: String?, title: String = title, box: String? = "★ [field: Message Body]   ← you are here",
                     after: [String] = []) -> PageContext {
        var page = PageContext(url: "https://mail.example.com/mail/u/0/#inbox/1", title: title, field: "[field: Message Body]")
        guard let thread else { return page }
        let above = thread.components(separatedBy: "\n"), typed = box?.components(separatedBy: "\n") ?? []
        page.thread = (above + typed + after).joined(separator: "\n")
        page.threadBox = above.count..<above.count + typed.count
        return page
    }

    static func ask(_ page: PageContext, _ way: Way, names: String = "") throws -> Asked {
        switch way {
        case .page:
            return Asked(prompt: Prompt.replyMessageWithLayers(PromptText("<intent></intent>"), page: page.with(yourName: names)),
                         noticed: false, way: way)
        case .window:
            return try ask(FrontContext(app: "Google Chrome", source: .page(page)), names: names)
        }
    }

    static func ask(_ context: FrontContext, names: String = "") throws -> Asked {
        let screen = ScreenshotFollowUpTests(), composer = screen.composer(readsWindow: true)
        let asks = screen.startReply(composer) + composer.handleKeyDown(enterKey).effects
        let id = try #require(asks.compactMap { if case let .readFrontContext(id) = $0 { id } else { nil } }.first)
        var front = context
        front.yourName = names
        _ = composer.frontContextRead(front, id: id)
        let effects = composer.handleKeyDown(enterKey).effects
        let input = try #require(screen.input(effects), "nothing was sent")
        return Asked(prompt: PromptText(input, escapedLayers: composer.escapedLayers(for: input)),
                     noticed: screen.noticed(effects, by: composer), way: .window)
    }

    static func plain(_ page: PageContext, _ way: Way, names: String = "") -> String {
        let line = names.isEmpty ? nil : YourNameAcceptanceTests.line(names, asReply: true)
        switch way {
        case .page:
            return (["<intent></intent>", line].compactMap { $0 } + ["<page>", page.layersWithRanges(separator: "\n").text, "</page>"])
                .joined(separator: "\n")
        case .window:
            let text = [page.title, page.url, page.thread ?? page.visible ?? ""].joined(separator: "\n")
            return ([line].compactMap { $0 } + ["<window>", MessageDaysAcceptanceTests.escaped(text), "</window>"]).joined(separator: "\n")
        }
    }

    static func rule(_ way: Way) throws -> String { try Rig.rule().replacingOccurrences(of: "<page>", with: "<\(way.rawValue)>") }

    static func limit(_ asked: Asked, setting: Int) -> Int? {
        Rig.request(asked.prompt.text, .other, setting: setting).inferenceConfig.maxTokens
    }
}
