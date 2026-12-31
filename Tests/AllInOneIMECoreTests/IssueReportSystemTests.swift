import Foundation
import Testing
@testable import AllInOneIMECore

struct IssueReportSystemTests {
    enum System: String, CaseIterable, Sendable {
        case macOS, Windows

        var platform: Platform {
            var platform = Platform.current
            platform.terms = self == .macOS ? .mac : .windows
            return platform
        }
    }

    static func onSystem<T>(_ system: System, _ body: (IssueReport) throws -> T) rethrows -> T {
        try Platform.$override.withValue(system.platform) {
            try body(IssueReport(title: "Crash on start", diagnostics: IssueReport.Diagnostics(
                appVersion: "0.7.9", macOS: "27.2", architecture: "arm64", interfaceLanguage: "en", inputLanguages: ["en", "zh"],
                languagePacks: ["zh-pinyin 1.0.0"], provider: "bedrock", model: nil, actionKey: "enter", customCommands: 2, plugins: 1,
                extensions: 5)))
        }
    }

    static func body(_ url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "body" }?.value
    }

    @Test(arguments: System.allCases)
    func theSystemLineStartsWithTheSystemOfThePlatformsTerms(system: System) {
        let lines = Self.onSystem(system) { $0.lines }
        #expect(lines.filter { $0.contains("27.2") } == ["\(system.rawValue): 27.2 (arm64)"])
    }

    @Test(arguments: System.allCases, System.allCases)
    func aReportNamesItsOwnSystemAndNotTheOther(system: System, named: System) throws {
        let (lines, url) = Self.onSystem(system) { ($0.lines, $0.url) }
        #expect(lines.contains { $0.contains(named.rawValue) } == (named == system))
        let body = try #require(Self.body(url))
        #expect(body.contains(named.rawValue) == (named == system))
    }
}
