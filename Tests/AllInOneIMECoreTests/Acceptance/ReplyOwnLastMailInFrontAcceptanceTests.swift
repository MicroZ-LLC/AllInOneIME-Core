import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

@Suite(.serialized)
struct ReplyOwnLastMailInFrontAcceptanceTests {
    typealias Rig = ReplyOwnLastRig
    typealias Names = YourNameAcceptanceTests

    @Test func theMailInFrontAsShippedAsksWhoWroteTheLatestMessage() async throws {
        #expect(Features.frontContext, "the premise: as shipped, the page in front is read")
        let taking = Names.Taking(request: AskRowsRig.Request("reply", "这个怎么回", pinyin: "zhegezenmehui"),
                                  context: FrontContext(app: "Google Chrome", source: .page(Rig.mail)),
                                  chip: "Page: Review - alex@example.com - Example Mail · this thread",
                                  app: FrontContextOffAcceptanceTests.chrome)
        let sent = try #require(await Names.send(taking, config: Names.config(Rig.names)), "nothing was sent")
        #expect(sent.prompt.contains(Rig.body), "the premise: the mail went: \(sent.prompt)")
        #expect(Rig.times(Rig.asks, in: sent.prompt) == 1, "nothing asks who wrote it: \(sent.prompt)")
    }
}
