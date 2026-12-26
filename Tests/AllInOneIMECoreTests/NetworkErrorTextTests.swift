import AllInOneIMETestSupport
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import AllInOneIMECore

struct NetworkErrorTextTests {
    struct Failure: Sendable, CustomTestStringConvertible {
        let code: URLError.Code
        let english: String
        let simplifiedChinese: String

        var testDescription: String { "\(english) (\(code.rawValue))" }

        var asTheSystemTellsIt: [URLError] {
            [URLError(code), URLError(code, userInfo: [NSLocalizedDescriptionKey: NetworkErrorTextTests.systemsOwnWords])]
        }
    }

    enum Device: String, CaseIterable, Sendable {
        case mac = "this Mac"
        case pc = "this PC"

        var platform: Platform {
            var platform = Platform.current
            platform.terms = self == .mac ? .mac : .windows
            return platform
        }

        var refusal: String { "Not sent over http:// to the internet (only to \(rawValue) or the local network): %@" }
    }

    static let systemsOwnWords = "Il sistema lo dice nella propria lingua."

    static let failures = [
        Failure(code: .timedOut, english: "The request timed out", simplifiedChinese: "请求超时"),
        Failure(code: .notConnectedToInternet, english: "No network connection", simplifiedChinese: "网络连接失败"),
        Failure(code: .networkConnectionLost, english: "The connection was lost before the answer finished: try again",
                simplifiedChinese: "连接中断，结果没有收完：请再试一次"),
        Failure(code: .cannotFindHost, english: "Can't reach the AI service", simplifiedChinese: "无法连接 AI 服务"),
        Failure(code: .cannotConnectToHost, english: "Can't reach the AI service", simplifiedChinese: "无法连接 AI 服务"),
        Failure(code: .dnsLookupFailed, english: "Can't reach the AI service", simplifiedChinese: "无法连接 AI 服务"),
    ]

    static let address = "http://relay.example.com/v1"

    static func described(_ error: any Error, in language: String) -> String {
        UIText.$scopedLanguage.withValue(language) { UIText.describe(error) }
    }

    static func translation(of english: String, in language: String) -> String? {
        CatalogLookupForTests.serve([english], in: [language])
        return CatalogLookupForTests.tables[language]?[english]
    }

    static func refusal(on device: Device, in language: String) -> String {
        Platform.$override.withValue(device.platform) { described(ProviderError.insecureBaseURL(address), in: language) }
    }

    @Test(arguments: failures)
    func aFailedRequestIsDescribedInEnglishAndInSimplifiedChinese(failure: Failure) {
        for error in failure.asTheSystemTellsIt {
            #expect(Self.described(error, in: "en") == failure.english)
            #expect(Self.described(error, in: "zh-Hans") == failure.simplifiedChinese)
        }
    }

    @Test(arguments: ["en", "zh-Hans", "fr"], failures)
    func theChineseDescriptionIsChineseInEveryInterfaceLanguage(language: String, failure: Failure) {
        for error in failure.asTheSystemTellsIt {
            #expect(UIText.$scopedLanguage.withValue(language) { UIText.chineseDescription(error) } == failure.simplifiedChinese)
        }
    }

    @Test(arguments: StringCatalogCheck.languages, failures)
    func aFailedRequestIsDescribedInTheInterfacesOwnLanguage(language: String, failure: Failure) {
        let translation = Self.translation(of: failure.english, in: language)
        for error in failure.asTheSystemTellsIt {
            let shown = Self.described(error, in: language)
            #expect(shown == translation)
            #expect(shown != failure.english)
        }
    }

    #if canImport(FoundationNetworking)
    static let unnamed = [
        URLError(.unknown), URLError(.unknown, userInfo: [NSLocalizedDescriptionKey: "SSL peer certificate or SSH remote key was not OK"]),
    ]

    @Test(arguments: unnamed)
    func anErrorWithoutANameIsIntroducedAsANetworkError(error: URLError) {
        #expect(Self.described(error, in: "en") == "Network error: " + error.localizedDescription)
        #expect(Self.described(error, in: "zh-Hans") == "网络连接失败：" + error.localizedDescription)
    }

    @Test(arguments: StringCatalogCheck.languages, unnamed)
    func anErrorWithoutANameIsIntroducedInTheInterfacesOwnLanguage(language: String, error: URLError) {
        let introduced = Self.translation(of: "Network error: %@", in: language)
        #expect(Self.described(error, in: language) == introduced.flatMap { InterfaceText.fill($0, [error.localizedDescription]) })
    }
    #endif

    @Test(arguments: Device.allCases)
    func theRefusalToSendOverPlainHTTPNamesTheDevice(device: Device) {
        #expect(Self.refusal(on: device, in: "en") == InterfaceText.fill(device.refusal, [Self.address]))
    }

    @Test(arguments: StringCatalogCheck.languages, Device.allCases)
    func theRefusalToSendOverPlainHTTPNamesTheDeviceInTheInterfacesOwnLanguage(language: String, device: Device) {
        let translation = Self.translation(of: device.refusal, in: language)
        #expect(Self.refusal(on: device, in: language) == translation.flatMap { InterfaceText.fill($0, [Self.address]) })
    }

    @Test(arguments: InterfaceLanguage.builtIn + StringCatalogCheck.languages)
    func onAPCTheRefusalToSendOverPlainHTTPNeverSpeaksOfAMac(language: String) {
        #expect(!Self.refusal(on: .pc, in: language).contains("Mac"))
    }
}
