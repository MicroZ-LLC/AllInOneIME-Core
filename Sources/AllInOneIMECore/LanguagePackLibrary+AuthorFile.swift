import Foundation

extension LanguagePackIndex {
    public struct AuthorFile: Decodable, Equatable, Sendable {
        public var id: String
        public var url: String
        public var maxSize: Int64
        public var minAppVersion: String?
    }
}

extension LanguagePackLibrary {
    public func offersAuthorFile(of pack: LanguagePack) async throws -> Bool {
        authorFile(of: pack, in: try await fetchIndex()) != nil
    }

    func authorFile(of pack: LanguagePack, in index: LanguagePackIndex) -> LanguagePackIndex.AuthorFile? {
        guard pack == .chineseSentences else { return nil }
        return index.authorFiles.first {
            $0.id == pack.id && ($0.minAppVersion.map { SemVer.compare(appVersion, $0) >= 0 } ?? true)
        }
    }

    func prepare(
        _ file: LanguagePackIndex.AuthorFile, pack: LanguagePack, now: Date = Date(),
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> PreparedLanguagePack {
        guard let url = URL(string: file.url), signedIndex.isAllowed(url), file.maxSize > 0, file.maxSize <= Self.maxInstalledBytes
        else { throw LanguagePackError.invalidEntry(file.url) }
        let work = store.directory.appendingPathComponent(".\(pack.id).tmp-\(UUID().uuidString)", isDirectory: true)
        do {
            let folder = work.appendingPathComponent("data", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let model = folder.appendingPathComponent(SentenceModel.fileName)
            let sha256 = try await Download.run(
                url, to: model, size: .upTo(file.maxSize), configuration: configuration, allowsLocalHTTP: allowsLocalHTTP,
                progress: progress)
            try Self.stopIfCancelled()
            try await GrammarFile.check(model)
            try Self.stopIfCancelled()
            return try prepared(file, sha256: sha256, version: Self.version(of: now), pack: pack, work: work, folder: folder)
        } catch {
            try? FileManager.default.removeItem(at: work)
            throw error
        }
    }

    private func prepared(
        _ file: LanguagePackIndex.AuthorFile, sha256: String, version: String, pack: LanguagePack, work: URL, folder: URL
    ) throws -> PreparedLanguagePack {
        let manifest = LanguagePackManifest(id: pack.id, version: version, upstream: file.url)
        try JSONEncoder().encode(manifest).write(to: folder.appendingPathComponent("pack.json"))
        try SentenceModel.attribution.write(
            to: folder.appendingPathComponent(SentenceModel.attributionFileName), atomically: true, encoding: .utf8)
        try LanguagePackStore.validate(folder, pack: pack)
        let size = LanguagePackStore.sizeOfFolder(folder)
        let entry = LanguagePackIndex.Entry(id: pack.id, version: version, url: file.url, sha256: sha256, size: size)
        let record = LanguagePackRecord(id: pack.id, version: version, source: .library, sha256: sha256)
        return PreparedLanguagePack(entry: entry, work: work, folder: folder, record: record, unpackedSize: size)
    }

    private static func version(of day: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return "\(parts.year ?? 0).\(parts.month ?? 0).\(parts.day ?? 0)"
    }
}

extension SentenceModel {
    public static let sourcePage = URL(string: "https://github.com/amzxyz/rime-wanxiang-data")!
    static let attributionFileName = "ATTRIBUTION.txt"
    static let attribution = """
        \(fileName)
        Author: amzxyz (Wanxiang Pinyin, 万象拼音)
        Source: \(sourcePage.absoluteString)
        License: Creative Commons Attribution 4.0 International (CC BY 4.0), https://creativecommons.org/licenses/by/4.0/
        Unmodified, downloaded from the author's release, provided as is, without warranties.
        The author says it is trained on text from Wikipedia and the internet.

        """
}
