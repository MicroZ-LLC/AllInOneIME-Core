import Foundation

public enum KeyState: Equatable, Sendable {
    case loading
    case saved(ending: String?)
    case shell(String)
    case missing

    public init(_ source: APIKeys.Source?, ending: String?) {
        switch source {
        case .keychain?: self = .saved(ending: ending)
        case let .environment(name)?: self = .shell(name)
        case .none?: self = .missing
        case nil: self = .loading
        }
    }

    public var isSet: Bool {
        switch self {
        case .saved, .shell: return true
        case .loading, .missing: return false
        }
    }

    public func text(missing: String) -> String {
        switch self {
        case .loading: return ""
        case let .saved(ending): return "✓ " + tr("已保存", "Saved") + (ending.map { tr(" · 结尾 \($0)", " · ends in \($0)") } ?? "")
        case let .shell(name): return "✓ " + tr("来自 $\(name)", "From $\(name)")
        case .missing: return missing
        }
    }
}
