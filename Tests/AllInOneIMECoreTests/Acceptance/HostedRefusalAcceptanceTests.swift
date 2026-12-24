import Foundation
import Testing
@testable import AllInOneIMECore

@Suite struct HostedRefusalAcceptanceTests {
    static let refusalTypes = ["OpenAIcontent_filter", "OpenAIBlocked", "GeminiBlocked"]

    static func body(_ type: String) -> String {
        #"{"error":{"type":""# + type + #"","message":"The model request failed"}}"#
    }

    static let english = "The AI declined this request"
    static let chinese = "AI 拒绝了这个请求"

    static func said(_ error: Error) -> (english: String, chinese: String) {
        let english = UIText.$scopedLanguage.withValue("en") { UIText.describe(error) }
        let chinese = UIText.$scopedLanguage.withValue("zh-Hans") { UIText.describe(error) }
        return (english, chinese)
    }

    static func expectDeclined(_ error: Error, sourceLocation: SourceLocation = #_sourceLocation) {
        let (english, chinese) = said(error)
        #expect(english == Self.english, "English: \(english)", sourceLocation: sourceLocation)
        #expect(chinese == Self.chinese, "Chinese: \(chinese)", sourceLocation: sourceLocation)
        #expect(!english.localizedCaseInsensitiveContains("sign in"), "\(english)", sourceLocation: sourceLocation)
        #expect(!chinese.contains("登录"), "\(chinese)", sourceLocation: sourceLocation)
    }

    @Test(arguments: refusalTypes)
    func blockedAs502SaysDeclined(type: String) {
        let error = HTTPProviders.httpError(provider: .hosted, status: 502, body: Array(Self.body(type).utf8))
        Self.expectDeclined(error)
    }

    @Test func otherHosted502StaysAnHTTPError() {
        let error = HTTPProviders.httpError(provider: .hosted, status: 502, body: Array(Self.body("ThrottlingException").utf8))
        #expect(error == .http(provider: .hosted, status: 502, type: "ThrottlingException", message: "The model request failed"),
                "\(error)")
    }

    @Test(arguments: refusalTypes)
    func blockedMidStreamSaysDeclined(type: String) throws {
        var thrown: Error?
        do {
            _ = try HTTPProviders.events(fromData: Self.body(type), provider: .hosted)
        } catch {
            thrown = error
        }
        let error = try #require(thrown, "no error for \(type)")
        Self.expectDeclined(error)
    }
}
