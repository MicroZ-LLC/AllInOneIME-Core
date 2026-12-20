import Foundation
@testable import AllInOneIMECore

enum LiveDataRule {
    static let added = " " + Prompt.liveDataRule + " " + Prompt.draftsRule

    static func strip(_ text: String) -> String { text.replacingOccurrences(of: added, with: "") }
    static func strip(_ data: Data) -> Data { Data(strip(String(decoding: data, as: UTF8.self)).utf8) }
}
