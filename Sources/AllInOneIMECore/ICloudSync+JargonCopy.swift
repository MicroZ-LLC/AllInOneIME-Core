import Foundation

extension ICloudSync {
    struct JargonVersion: Equatable, Sendable {
        let upload: Entry
        let text: Data

        var stamp: Stamp { upload.stamp }

        init(_ entry: Entry, text: Data) {
            upload = entry.asUploaded
            self.text = text
        }
    }

    struct JargonCopy: Equatable, Sendable {
        static let fileName = "jargon-base.json"
        static let format = 1.0
        static let keptVersions = 64
        static let keptBytes = 4 * JargonLibrary.maxFileBytes

        private(set) var versions: [JargonVersion]

        init(versions: [JargonVersion]) {
            var bytes = 0
            self.versions = Array(
                versions.prefix(Self.keptVersions).enumerated().prefix { index, version in
                    bytes += version.text.count
                    return index == 0 || bytes <= Self.keptBytes
                }.map(\.element))
        }

        init?(data: Data) {
            guard case let .object(fields)? = AIConfig.JSONValue.read(data, limit: OutsideJSON.maximumDepth),
                fields["format"] == .number(Self.format), case let .array(items)? = fields["versions"]
            else { return nil }
            let read = items.compactMap(JargonVersion.init(json:))
            guard read.count == items.count else { return nil }
            versions = read
        }

        func data() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(
                AIConfig.JSONValue.object(["format": .number(Self.format), "versions": .array(versions.map(\.json))]))
        }

        func versions(upTo record: Entry?) -> [JargonVersion] {
            guard let record else { return [] }
            return Array(versions.drop { $0.stamp != record.agreedStamp || ICloudSync.fileValue($0.text) != record.value })
        }
    }
}

extension ICloudSync.JargonVersion {
    init?(json: AIConfig.JSONValue) {
        guard case let .object(fields) = json, let entry = ICloudSync.Entry(json: json), entry.value == fields["value"],
            case let .string(encoded)? = fields["text"], let text = Data(base64Encoded: encoded),
            ICloudSync.fileValue(text) == entry.value
        else { return nil }
        self.init(entry, text: text)
    }

    var json: AIConfig.JSONValue {
        guard case var .object(fields) = upload.json else { return .null }
        fields["text"] = .string(text.base64EncodedString())
        return .object(fields)
    }
}

extension ICloudSync.Entry {
    var agreedStamp: ICloudSync.Stamp { stamp.isJoining ? base ?? stamp : stamp }

    var uploadsSeen: [String: Date] {
        [stamp, base].compactMap { $0 }.reduce(into: olderUploads ?? [:]) { $0.merge([$1.by: $1.modified], uniquingKeysWith: max) }
    }

    var asUploaded: ICloudSync.Entry {
        var entry = self
        (entry.stamp, entry.base) = (agreedStamp, stamp.isJoining ? nil : base)
        return entry
    }

    func includes(_ upload: ICloudSync.Stamp) -> Bool {
        uploadsSeen[upload.by].map { $0 >= upload.modified } ?? false
    }

    func contains(_ upload: ICloudSync.Entry) -> Bool {
        guard upload.isFromAnOlderVersion, !upload.stamp.isJoining else { return includes(upload.stamp) }
        return names(upload.stamp) || isLaterChange(after: upload)
    }

    private func names(_ upload: ICloudSync.Stamp) -> Bool {
        stamp == upload || base == upload || olderUploads?[upload.by] == upload.modified
    }

    private func isLaterChange(after upload: ICloudSync.Entry) -> Bool {
        guard isFromAnOlderVersion, stamp.by == upload.stamp.by, stamp.modified > upload.stamp.modified, let base else { return false }
        return base == upload.base && base.by != stamp.by && !base.isJoining
    }

    var isFromAnOlderVersion: Bool { olderUploads == nil }

    var mayBeJoinedAgain: Bool { isFromAnOlderVersion && (stamp.isJoining || base == nil) }

    var joinedUpload: ICloudSync.Stamp? {
        if isFromAnOlderVersion { return mayBeJoinedAgain ? agreedStamp : nil }
        return stamp.isJoining ? nil : base
    }
}
