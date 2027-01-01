import Foundation

public struct SettingsFiles: Sendable {
    var open: @Sendable (URL) -> String?
    var rimeFolder: URL?

    public init(rimeFolder: URL? = nil, open: @escaping @Sendable (URL) -> String?) {
        (self.rimeFolder, self.open) = (rimeFolder, open)
    }
}

extension SettingsSchema {
    mutating func advanced() -> [Field] {
        var fields: [Field] = []
        var config = Field(
            id: "configFile", kind: .info, label: tr("配置文件", "Config file"), value: .string(shown(path: store.configURL.path)))
        if files != nil { config.help = tr("改完立即生效，不用重启。", "Changes apply right away, with no restart.") }
        opens(&config, store.configURL)
        add(config, to: &fields)
        if let folder = files?.rimeFolder {
            let help = tr("学到的词和你自己的 Rime 设置", "Learned words and your own Rime settings")
            var rime = Field(id: "rimeFolder", kind: .button, label: tr("Rime 用户目录", "Rime user folder"), help: help)
            opens(&rime, folder, making: { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) })
            add(rime, to: &fields)
        }
        return fields
    }

    var defaultJargonFile: String {
        platform == .windows ? #"%APPDATA%\AllInOneIME\jargon.txt"# : "~/.config/allinoneime/jargon.txt"
    }

    private mutating func opens(_ field: inout Field, _ file: URL, making: @escaping @Sendable () throws -> Void = {}) {
        guard let files else { return }
        field.actions = [SettingsAction.open]
        handle(field.id) { _ in
            try making()
            return files.open(file)
        }
    }

    private mutating func handle(_ id: String, _ act: @escaping @Sendable (String) throws -> String?) {
        handlers[id] = { action in
            let problem: String?
            do { problem = try act(action.name) } catch { problem = error.localizedDescription }
            return problem.map { .failure(SettingsProblem(.failed, field: id, message: $0)) } ?? .success(SettingsActionOutcome())
        }
    }

    mutating func jargonFile(_ fields: inout [Field], placeholder: String) {
        let store = store
        let help = tr(
            "@improve 用的词表，用默认提示词或提示词要黑话时会发给 AI：文本文件，每行一个词，可以加解释。",
            "Your terms for @improve, sent to the AI with its default prompt or one that asks for jargon: a text file, one term per line, optionally with its meaning."
        )
        var jargon = text("jargonFile", tr("黑话库", "Jargon list"), triggered(help), value: config.jargonFile, placeholder: placeholder)
        jargon.picker = .file
        let url = config.jargonURL
        if let files {
            let exists = FileManager.default.fileExists(atPath: url.path)
            let count = exists ? JargonLibrary.load(from: url).count : 0
            jargon.status = exists ? tr("\(count) 个词", "\(count) terms") : tr("未设置", "Not set")
            jargon.actions = [exists ? SettingsAction.open : SettingsAction.new]
            handle(jargon.id) { _ in
                if !FileManager.default.fileExists(atPath: url.path) {
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Data(JargonLibrary.template.utf8).write(to: url, options: .withoutOverwriting)
                    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
                }
                return files.open(url)
            }
        }
        add(jargon, to: &fields) { value in
            let path = value.string?.trimmingCharacters(in: .whitespaces) ?? ""
            store.config.jargonFile = path.isEmpty ? nil : path
        }
    }
}

extension SettingsService {
    public var files: SettingsFiles? {
        get { hooks.withLock { $0.files } }
        set { hooks.withLock { $0.files = newValue } }
    }
}
