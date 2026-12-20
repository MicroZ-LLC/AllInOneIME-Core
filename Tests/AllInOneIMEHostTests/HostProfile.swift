import Foundation
import AllInOneIMECore

enum HostProfile: String, CaseIterable, Sendable, Comparable {
    case nstextview, chromium, electron, tellsnothing, webkit, qt, terminal

    static func < (a: HostProfile, b: HostProfile) -> Bool {
        allCases.firstIndex(of: a) ?? 0 < allCases.firstIndex(of: b) ?? 0
    }

    var app: String { self == .terminal ? "com.mitchellh.ghostty" : "com.example.host.\(rawValue)" }

    var terminal: Bool { self == .terminal }

    var field: FieldInfo { FieldInfo(app: app, terminal: terminal) }

    var chromiumLike: Bool { self == .chromium || self == .electron }

    var tellsNothing: Bool { self == .tellsnothing || self == .terminal }

    var tellsLength: Bool { self == .nstextview }
    var tellsRanges: Bool { !tellsNothing }
    var substringReach: Int? {
        switch self {
        case .nstextview, .webkit: nil
        case .chromium, .electron: 100
        case .qt: 1024
        case .tellsnothing, .terminal: 0
        }
    }

    var substringClips: Bool { self == .qt }

    var staleRanges: Bool { chromiumLike }
    var copyDelay: TimeInterval? {
        switch self {
        case .chromium: 0.012
        case .electron: 0.130
        case .nstextview, .tellsnothing, .webkit, .qt, .terminal: nil
        }
    }

    var clickCommitsMarkedText: Bool { chromiumLike || self == .qt }
    var blurDropsComposition: Bool { chromiumLike || self == .webkit }
    var actsOnTakenKeys: Bool { self == .terminal }
    var tellsPasswordField: Bool { !tellsNothing }
}
