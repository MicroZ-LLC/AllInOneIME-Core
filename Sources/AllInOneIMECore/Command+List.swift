import Foundation

extension InstalledPlugin {
    public var hasSuggestions: Bool { !manifest.completions.isEmpty }

    public func hidesFromCommandList(_ hidden: [String]) -> Bool { hasSuggestions && hidden.contains(name) }
}

extension ScriptCommand {
    public var hasSuggestions: Bool {
        if case .success? = completion { return true }
        return false
    }

    public func hidesFromCommandList(_ hidden: [String]) -> Bool { hasSuggestions && hidden.contains(id) }
}

extension Config {
    public func showsInCommandList(_ id: String) -> Bool { !hiddenFromCommandList.contains(id) }

    public mutating func setShownInCommandList(_ id: String, _ shown: Bool) {
        hiddenFromCommandList.removeAll { $0 == id }
        if !shown { hiddenFromCommandList.append(id) }
    }
}
