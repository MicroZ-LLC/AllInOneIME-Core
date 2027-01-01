import Foundation

public struct SpeechModel: Sendable {
    struct File: Sendable {
        var name: String
        var bytes: Int64
        var sha256: String
        var source: String?
        var runs = false
    }

    static let revision = "b98bf4381df3b400b929dcaff0dc83b6dafe221b"
    static let source = "https://huggingface.co/ggml-org/Qwen3-ASR-0.6B-GGUF/resolve/\(revision)/"
    static let listener = File(
        name: "mmproj-Qwen3-ASR-0.6B-Q8_0.gguf", bytes: 214_392_544,
        sha256: "3b5e371a03e7d14bc1b5a66f38ff3c5eec3a99b3f96deb72b3814da9adafb16d")
    static let writer = File(
        name: "Qwen3-ASR-0.6B-Q8_0.gguf", bytes: 804_749_536,
        sha256: "05c9e10cecb37f6fc0cac0e786195dba82f12c15021f0b8a09473dbf3b6f090d")

    static let engine = File(
        name: "AllInOneIMESpeech", bytes: 12_328_192,
        sha256: "cd62baf22f0c99a3c00e15279b15b84941e5b8923e1d68c24ba38579dd9d237e",
        source: "https://github.com/MicroZ-LLC/AllInOneIME-languages/releases/download/speech-engine-1/", runs: true)

    let folder: URL
    let files: [File]
    let source: String
    let allowsLocalHTTP: Bool

    public init() {
        self.init(
            folder: CorePaths.dataDir.appendingPathComponent("speech/qwen3-asr-0.6b", isDirectory: true),
            files: [Self.engine, Self.listener, Self.writer], source: Self.source, allowsLocalHTTP: false)
    }

    init(folder: URL, files: [File], source: String, allowsLocalHTTP: Bool) {
        (self.folder, self.files, self.source, self.allowsLocalHTTP) = (folder, files, source, allowsLocalHTTP)
    }

    public var writerPath: String { folder.appendingPathComponent(Self.writer.name).path }
    public var listenerPath: String { folder.appendingPathComponent(Self.listener.name).path }
    public var enginePath: String { folder.appendingPathComponent(Self.engine.name).path }
    public var isInstalled: Bool { files.allSatisfy(isInstalled) }

    private func isInstalled(_ file: File) -> Bool {
        let path = folder.appendingPathComponent(file.name).path
        let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber
        return size?.int64Value == file.bytes
    }

    public func checkedEngine() throws -> URL {
        guard let engine = files.first(where: \.runs) else { throw LanguagePackError.hashMismatch }
        let place = folder.appendingPathComponent(engine.name)
        guard try PluginLibrary.sha256(Data(contentsOf: place)) == engine.sha256 else { throw LanguagePackError.hashMismatch }
        return place
    }

    public func remove() throws {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.removeItem(at: folder)
    }

    public func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let total = Double(files.reduce(0) { $0 + $1.bytes })
        var before = 0.0
        for file in files {
            let (start, share) = (before / total, Double(file.bytes) / total)
            if !isInstalled(file) { try await download(file) { progress(start + $0 * share) } }
            before += Double(file.bytes)
        }
        progress(1)
    }

    private func download(_ file: File, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let url = URL(string: (file.source ?? source) + file.name) else { throw LanguagePackError.unreachable(source) }
        let part = folder.appendingPathComponent(file.name + ".part")
        defer { try? FileManager.default.removeItem(at: part) }
        let hash = try await Download.run(
            url, to: part, expectedSize: file.bytes, configuration: LanguagePackLibrary.makeConfiguration(),
            allowsLocalHTTP: allowsLocalHTTP, progress: progress)
        guard hash == file.sha256 else { throw LanguagePackError.hashMismatch }
        if file.runs { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: part.path) }
        let place = folder.appendingPathComponent(file.name)
        if FileManager.default.fileExists(atPath: place.path) { try FileManager.default.removeItem(at: place) }
        try FileManager.default.moveItem(at: part, to: place)
    }
}
