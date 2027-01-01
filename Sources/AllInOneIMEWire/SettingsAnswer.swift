import AllInOneIMECore

public struct SettingsAnswer: Equatable, Sendable {
    public var revision: UInt64
    public var document: SettingsDocument?
    public var problem: SettingsProblem?
    public var message: String?

    public init(revision: UInt64, document: SettingsDocument? = nil, problem: SettingsProblem? = nil, message: String? = nil) {
        self.revision = revision
        self.document = document
        self.problem = problem
        self.message = message
    }
}
