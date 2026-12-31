import Foundation

extension ICloudSync {
    struct JargonSides {
        let value: AIConfig.JSONValue?
        let record: Entry?
        let theirs: Entry?
        let versions: [JargonVersion]
        let mac: String
        let now: Date
        let changedAt: Date?

        var isUnchangedHere: Bool { record != nil && value == record?.value }

        func hasSeen(_ upload: Stamp) -> Bool {
            record?.includes(upload) == true || versions.contains { $0.stamp.by == upload.by && $0.stamp.modified >= upload.modified }
        }

        func newStamp(at date: Date) -> Stamp {
            let earlier = [theirs?.stamp, record?.agreedStamp].compactMap { $0?.modified.addingTimeInterval(0.001) }
            return Stamp(modified: ([date] + earlier).max() ?? date, by: mac)
        }

        var ownChange: Entry { Entry(value: value, stamp: newStamp(at: min(changedAt ?? now, now)), base: baseForOlderVersions) }

        private var baseForOlderVersions: Stamp? {
            guard let record, record.stamp.by != mac, record.mayBeJoinedAgain else { return nil }
            return record.agreedStamp
        }

        func uploadsIncluded(merging: Bool) -> [String: Date] {
            let seen = [record?.uploadsSeen, theirs.flatMap { merging || !$0.stamp.isJoining ? $0.uploadsSeen : nil }].compactMap { $0 }
            return (seen + versions.map { [$0.stamp.by: $0.stamp.modified] }).reduce(into: [:]) { $0.merge($1, uniquingKeysWith: max) }
        }
    }

    static func planJargon(_ sides: JargonSides, online: Bool, into plan: inout Plan) {
        let key = jargonKey
        guard online else {
            plan.entries[key] = sides.record
            return
        }
        guard let value = sides.value, let theirs = sides.theirs, theirs.value != nil else { return }
        if value == theirs.value {
            if !sides.isUnchangedHere { plan.setJargon(record: theirs) }
        } else if theirs.stamp == sides.record?.agreedStamp {
            if !sides.isUnchangedHere { plan.setJargon(record: sides.ownChange, outgoing: sides.ownChange) }
        } else if theirs.stamp.isJoining, sides.record != nil {
            return
        } else if sides.hasSeen(theirs.stamp) {
            let mine =
                sides.record.flatMap { sides.isUnchangedHere && !$0.stamp.isJoining && $0.stamp > theirs.stamp ? $0 : nil }
                ?? sides.ownChange
            plan.setJargon(record: mine, outgoing: mine)
        } else if let record = sides.record, sides.isUnchangedHere, theirs.contains(record.asUploaded) {
            plan.setJargon(record: theirs, incoming: theirs, kept: record)
        } else {
            plan.setJargon(merges: theirs, kept: sides.record)
        }
    }
}

extension ICloudSync.Plan {
    mutating func setJargon(
        record: ICloudSync.Entry? = nil, incoming: ICloudSync.Entry? = nil, outgoing: ICloudSync.Entry? = nil,
        merges: ICloudSync.Entry? = nil, kept: ICloudSync.Entry? = nil
    ) {
        let key = ICloudSync.jargonKey
        (entries[key], self.incoming[key], self.outgoing[key]) = (record, incoming, outgoing)
        (self.merges[key], self.kept[key]) = (merges, kept)
        provisional.remove(key)
    }

    mutating func markJargonUpload(_ sides: ICloudSync.JargonSides) {
        let key = ICloudSync.jargonKey
        guard let upload = outgoing[key], !upload.stamp.isJoining, upload.stamp != sides.record?.stamp else { return }
        let seen = sides.uploadsIncluded(merging: merges[key] != nil)
        let uploads = seen.isEmpty ? [upload.stamp.by: upload.stamp.modified] : seen
        outgoing[key]?.olderUploads = uploads
        entries[key]?.olderUploads = uploads
    }
}
