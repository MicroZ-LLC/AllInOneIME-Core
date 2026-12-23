import Testing
@testable import AllInOneIMECore

struct KeptResultPlaceTests {
    static let slack = "com.tinyspeck.slackmacgap"
    static let chatA = FieldPlace(window: "Ann (DM) - Team - Slack", label: "Message Ann")
    static let chatB = FieldPlace(window: "general (Channel) - Team - Slack", label: "Message #general")

    @Test func theOneFieldSlackUsesForEveryChatShowsTheResultOnlyInItsChat() throws {
        let rig = KRRig(KRWorld(language: "en"), app: Self.slack)
        try rig.ask(ticket: FieldTicket(element: 1, place: Self.chatA))
        rig.leaveAndComeBack()
        rig.openList(FieldTicket(element: 1, place: Self.chatB))
        #expect(rig.resultRow == nil, "\(rig.texts)")
        rig.closeList()
        rig.openList(FieldTicket(element: 1, place: Self.chatA))
        #expect(rig.resultRow != nil, "\(rig.texts)")
    }

    @Test func aPlaceThatDiffersInOnePartOrIsNotToldIsAnotherPlace() {
        let here = FieldTicket(element: 1, place: Self.chatA)
        for place in [FieldPlace(window: Self.chatA.window, label: Self.chatB.label), FieldPlace(window: Self.chatB.window, label: Self.chatA.label), nil] {
            #expect(!FieldTicket(element: 1, place: place).isSameField(as: here, sameSession: true), "\(String(describing: place))")
        }
        #expect(here.isSameField(as: here, sameSession: false))
    }

    @Test(arguments: ["com.tencent.xinWeChat", "com.electron.lark", "com.apple.MobileSMS", "net.whatsapp.WhatsApp", "com.tencent.qq",
                      "com.alibaba.DingTalkMac", "com.tencent.WeWorkMac", "us.zoom.xos", "com.google.Chrome", "com.apple.Safari"])
    func aChatAppNotKnownToNameItsChatIsNotTrusted(_ app: String) {
        #expect(!FieldPlace.tellsConversationsApart(Self.chatA, app: app))
        #expect(!FieldPlace.tellsConversationsApart(nil, app: app))
    }

    @Test func slackIsTrustedOnlyWithBothTexts() {
        #expect(FieldPlace.tellsConversationsApart(Self.chatA, app: Self.slack))
        #expect(!FieldPlace.tellsConversationsApart(FieldPlace(window: "Slack", label: ""), app: Self.slack))
        #expect(!FieldPlace.tellsConversationsApart(FieldPlace(window: nil, label: "Message Ann"), app: Self.slack))
        #expect(!FieldPlace.tellsConversationsApart(nil, app: Self.slack))
        #expect(FieldPlace.tellsConversationsApart(nil, app: "com.apple.Notes"))
    }
}
