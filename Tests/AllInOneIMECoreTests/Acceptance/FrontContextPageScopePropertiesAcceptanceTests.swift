import CoreGraphics
import Foundation
import Testing
@testable import AllInOneIMECore

struct FrontContextPageScopePropertiesAcceptanceTests {
    typealias Rig = PageScopeRig

    static let conversations = PageScopeShapes.all.filter { $0.last != nil }
    static let withPanes = PageScopeShapes.all.filter { !$0.never.isEmpty }

    @Test(arguments: conversations)
    func everyConversationSendsItsLastMessage(_ shape: PageShape) throws {
        let last = try #require(shape.last)
        let page = shape.page()
        for (command, sent) in Rig.commands(page) {
            #expect(sent.contains(last), "\(shape.name), \(command): the last message isn't sent: \(sent)")
            if !command.hasPrefix("@ this") {
                let thread = PageContextAcceptanceTests.tagBody("thread", in: sent) ?? ""
                #expect(thread.contains(last), "\(shape.name), \(command): the last message isn't in <thread>: \(sent)")
            }
        }
        let context = Rig.context(page)
        #expect(context.scoped && context.visible == nil, "\(shape.name): not scoped: \(context.visible ?? "")")
    }

    @Test(arguments: withPanes)
    func noSidebarInboxNavigationBannerDetailsOrPageBehindIsEverSent(_ shape: PageShape) {
        for (command, sent) in Rig.commands(shape.page()) {
            for word in shape.never {
                #expect(!sent.contains(word), "\(shape.name), \(command): \"\(word)\" is sent: \(sent)")
            }
        }
    }

    @Test func theShapesCoverBothProperties() {
        #expect(Self.conversations.count >= 40, "\(Self.conversations.count) conversations")
        #expect(Self.withPanes.count >= 80, "\(Self.withPanes.count) pages with panes")
        let names = Set(PageScopeShapes.all.map(\.name))
        #expect(names.count == PageScopeShapes.all.count, "two shapes share a name")
        for kind in Rig.Bar.allCases {
            #expect(Self.conversations.contains { $0.name.contains(kind.rawValue) }, "no conversation with \(kind.rawValue)")
        }
        for kind in Rig.Line.allCases {
            #expect(Self.conversations.contains { $0.name.contains(kind.rawValue) }, "no conversation with \(kind.rawValue)")
        }
    }
}
