import Foundation

public protocol ScriptEngine: Sendable {
    func makeContext() -> (any ScriptEngineContext)?
}

public protocol ScriptEngineContext: AnyObject {
    var exception: (any ScriptValue)? { get }
    @discardableResult func evaluate(_ source: String) -> (any ScriptValue)?
    func checkSyntax(_ source: String) -> Bool
    func global(_ name: String) -> (any ScriptValue)?
    func setGlobal(_ name: String, _ value: Any)
    func function(_ body: @escaping ([any ScriptValue]) -> Any?) -> any ScriptValue
    func limitTime(to seconds: Double) -> Bool
}

public protocol ScriptValue: AnyObject {
    var isUndefined: Bool { get }
    var isObject: Bool { get }
    var isString: Bool { get }
    var isNumber: Bool { get }
    var boolValue: Bool { get }
    var numberValue: Double? { get }
    func toString() -> String?
    func toArray() -> [Any]?
    func toDictionary() -> [String: Any]?
    func property(_ name: String) -> (any ScriptValue)?
    func call(_ arguments: [Any]) -> (any ScriptValue)?
}

public struct UnsupportedScriptEngine: ScriptEngine {
    public init() {}
    public func makeContext() -> (any ScriptEngineContext)? { nil }
}
