import Foundation
import Testing
@testable import AllInOneIMECore

@Suite("Hosted routes: what a list may hold")
struct HostedRoutesListAcceptanceTests {
    static let main = HostedRoutesRig.main, japan = HostedRoutesRig.japan, third = HostedRoutesRig.third
    static let host = "jp.allinoneime.com"

    static let badEntries = [
        "http://\(host)", "ftp://\(host)", host, "https://u@\(host)", "https://u:p@\(host)", "https://@\(host)", "https://\(host):443",
        "https://\(host):8443", "https://\(host):", "https://\(host)?", "https://\(host)?a=1", "https://\(host)/?a=1", "https://\(host)#",
        "https://\(host)#f", "https://\(host)/chat", "https://\(host)//", "https://\(host)/%2f", " https://\(host)", "https://\(host) ", "",
    ]

    static let badHosts = [
        "evilallinoneime.com", "allinoneime.com", "\(host).evil.com", "\(host).", ".allinoneime.com", "a..allinoneime.com",
        "evil.com%2f.allinoneime.com", "evil%2eallinoneime.com", "evil.com/.allinoneime.com", "evil.com\\.allinoneime.com",
        "abcdefghijklmnopqrstuvwxyz012345.lambda-url.us-west-2.on.aws", "127.0.0.1", "a_b.allinoneime.com", "日本.allinoneime.com",
    ]

    static func routes(_ entries: [Any], schema: Any = 1) throws -> HostedRoutes? {
        HostedRoutes(json: try JSONSerialization.data(withJSONObject: ["schema": schema, "routes": entries]))
    }

    @Test func theBuiltInListHasBothEntriesWithTodaysFirst() {
        #expect(HostedRoutes.builtIn.origins == [Self.main, Self.japan])
    }

    @Test func theOrderOfTheFileIsKept() throws {
        #expect(try Self.routes([Self.japan, Self.main])?.origins == [Self.japan, Self.main])
        #expect(try Self.routes([Self.main, Self.japan])?.origins == [Self.main, Self.japan])
    }

    @Test func unknownKeysOfAnyTypeAreIgnored() {
        let json = #"{"note":"x","n":1,"on":true,"none":null,"list":[1,{"a":[]}],"schema":1,"routes":["\#(Self.japan)"],"more":{"routes":2}}"#
        #expect(HostedRoutes(json: Data(json.utf8))?.origins == [Self.japan])
    }

    @Test(arguments: badEntries)
    func anEntryThatIsMoreOrLessThanAnOriginIsDropped(entry: String) throws {
        #expect(try Self.routes([entry, Self.third])?.origins == [Self.third])
        #expect(try Self.routes([entry]) == nil)
    }

    @Test(arguments: badHosts)
    func anEntryOnAnotherHostIsDropped(host: String) throws {
        #expect(try Self.routes(["https://" + host, Self.japan])?.origins == [Self.japan])
        #expect(try Self.routes(["https://" + host]) == nil)
    }

    @Test func entriesAreWrittenOneWay() throws {
        let mainInCapitals = "https://" + (try #require(HostedService.host)).uppercased()
        #expect(try Self.routes([Self.japan + "/"])?.origins == [Self.japan])
        #expect(try Self.routes(["HTTPS://JP.AllInOneIME.com"])?.origins == [Self.japan])
        #expect(try Self.routes([mainInCapitals, "https://a.b.allinoneime.com"])?.origins == [Self.main, "https://a.b.allinoneime.com"])
    }

    @Test func duplicatesAreDroppedAndTheLimitCountsWhatIsLeft() throws {
        #expect(try Self.routes([Self.japan, Self.japan + "/", "https://JP.ALLINONEIME.COM", Self.main])?.origins == [Self.japan, Self.main])
        let many = ["http://bad", Self.japan, Self.japan, Self.main, Self.third, "https://l.allinoneime.com"]
        #expect(try Self.routes(many)?.origins == [Self.japan, Self.main, Self.third])
    }

    @Test func entriesThatAreNotTextAreDropped() throws {
        #expect(try Self.routes([1, NSNull(), [String: String](), [Self.third], true, Self.japan])?.origins == [Self.japan])
    }

    @Test(arguments: ["", "{", "[]", "\"x\"", "{\"schema\":1}", "{\"schema\":1,\"routes\":\"https://jp.allinoneime.com\"}", "{\"schema\":1,\"routes\":[]}",
                      "{\"schema\":1,\"routes\":null}"])
    func whatIsNoListIsRefused(json: String) {
        #expect(HostedRoutes(json: Data(json.utf8)) == nil)
    }

    @Test func textThatIsNotUTF8IsRefused() throws {
        #expect(HostedRoutes(json: Data([0xFF, 0xFE, 0xFF]) + (try HostedRoutesPublisher.json([Self.japan]))) == nil)
    }

    @Test(arguments: ["0", "2", "\"1\"", "true", "null", "[1]"])
    func onlySchemaOneIsRead(schema: String) {
        #expect(HostedRoutes(json: Data(#"{"schema":\#(schema),"routes":["\#(Self.japan)"]}"#.utf8)) == nil)
        #expect(HostedRoutes(json: Data(#"{"routes":["\#(Self.japan)"]}"#.utf8)) == nil)
    }

    @Test func sixteenKiBIsTheMost() throws {
        let list = try HostedRoutesPublisher.json([Self.japan])
        func padded(to size: Int) -> Data { list + Data(repeating: UInt8(ascii: " "), count: size - list.count) }
        #expect(HostedRoutes(json: padded(to: 16384))?.origins == [Self.japan])
        #expect(HostedRoutes(json: padded(to: 16385)) == nil)
    }

    @Test func listsCompareByTheirOriginsInOrder() throws {
        let one = try #require(try Self.routes([Self.japan, Self.main]))
        let same = try #require(try Self.routes(["https://JP.allinoneime.com/", Self.main]))
        let turned = try #require(try Self.routes([Self.main, Self.japan]))
        #expect(one == same)
        #expect(one != turned)
        let sendable: @Sendable () -> [String] = { one.origins }
        #expect(sendable() == [Self.japan, Self.main])
    }
}
