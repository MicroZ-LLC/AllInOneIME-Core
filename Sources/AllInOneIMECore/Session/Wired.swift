@propertyWrapper
public struct Wired<Value> {
    private var value: Value
    private(set) var isWired: Bool

    public init(wrappedValue: Value) { (value, isWired) = (wrappedValue, false) }

    init(_ given: Value?, else absent: Value) { (value, isWired) = (given ?? absent, given != nil) }

    public var wrappedValue: Value {
        get { value }
        set { (value, isWired) = (newValue, true) }
    }
}

protocol WiredService {
    var isWired: Bool { get }
    var service: Any { get }
}

extension Wired: WiredService {
    var service: Any { value }
}

public protocol ServiceList {}

extension ServiceList {
    public var unwired: Set<String> {
        var names: Set<String> = []
        for child in Mirror(reflecting: self).children {
            guard let label = child.label?.drop(while: { $0 == "_" }), let member = child.value as? any WiredService else { continue }
            if let list = member.service as? any ServiceList {
                names.formUnion(list.unwired.map { "\(label).\($0)" })
            } else if !member.isWired {
                names.insert(String(label))
            }
        }
        return names
    }
}

extension SessionServices: ServiceList {}
extension SuggestionsServices: ServiceList {}
extension ClipboardHistoryServices: ServiceList {}
