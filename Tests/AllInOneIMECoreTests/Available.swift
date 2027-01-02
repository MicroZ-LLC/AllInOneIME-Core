import Foundation
@testable import AllInOneIMECore

enum Available {
    static let javaScript = Platform.current.scripts.makeContext() != nil
    static let systemDates = !(Platform.current.dates is RulesOnlyDateDetector)
    static let chineseSystemDates: Bool = {
        #if canImport(Darwin)
        let text = "明天"
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        return systemDates && detector?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))?.date != nil
        #else
        return systemDates
        #endif
    }()
    static let messagesApp = FileManager.default.fileExists(atPath: "/System/Applications/Messages.app")
    static let permissionsApply: Bool = {
        #if os(Windows)
        return true
        #else
        return geteuid() != 0
        #endif
    }()
    static let packArchives: Bool = {
        #if os(Linux)
        return false
        #else
        return true
        #endif
    }()
}
