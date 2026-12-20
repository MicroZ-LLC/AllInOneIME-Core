import Foundation

extension ICloudSync {
    static func beforeKey(_ key: String) -> String { key + "#before" }

    static let keptUploadCount = 4

    static func uploadKey(_ key: String, _ rank: Int) -> String { key + "#up\(rank)" }

    static func keptUploads(of key: String, in known: [String: Entry]) -> [Entry] {
        (1...keptUploadCount).compactMap { known[uploadKey(key, $0)] }
    }

    static func dropBookkeeping(of key: String, from known: inout [String: Entry]) {
        known[beforeKey(key)] = nil
        for rank in 1...keptUploadCount { known[uploadKey(key, rank)] = nil }
    }

    static func commonCopy(of uploads: [Entry], before: Entry, theirs: Entry) -> Entry {
        let seen = theirs.seen ?? [:]
        return uploads.first { (seen[$0.stamp.by] ?? .distantPast) >= $0.stamp.modified } ?? before
    }

    static func lineage(_ key: String, _ entry: Entry?) -> [String: Date]? {
        guard listItemKey(key) != nil, let entry else { return nil }
        let own = entry.stamp.isJoining ? entry.base ?? entry.stamp : entry.stamp
        return seen([[own.by: own.modified], entry.seen ?? [:]])
    }

    static func seen(_ lines: [[String: Date]?]) -> [String: Date]? {
        let all = lines.compactMap { $0 }
        return all.isEmpty ? nil : all.reduce(into: [:]) { $0.merge($1, uniquingKeysWith: max) }
    }

    static func overwritten(_ sent: Entry, by theirs: Entry?, mac: String) -> Bool {
        let uploader = sent.stamp.by
        guard let theirs, theirs.stamp != sent.stamp, theirs.stamp.by != mac, theirs.stamp.by != uploader,
              let seen = theirs.seen else { return false }
        return (seen[uploader] ?? .distantPast) < sent.stamp.modified
    }

    static func settleUploads(known: inout [String: Entry], waited: inout [String: Entry], remote: [String: Entry]?,
                              normal: (String) -> Bool, synced: (String) -> Bool, mac: String) {
        for (marker, before) in known where marker.hasSuffix("#before") {
            let key = String(marker.dropLast("#before".count))
            guard listItemKey(key) != nil else { continue }
            guard let sent = known[key] else { dropBookkeeping(of: key, from: &known); continue }
            guard let remote, synced(key) else { continue }
            guard normal(key) else { dropBookkeeping(of: key, from: &known); continue }
            guard let theirs = remote[key], theirs.stamp.by != mac, theirs.stamp.by != sent.stamp.by,
                  theirs.stamp != sent.stamp else { continue }
            let uploads = keptUploads(of: key, in: known)
            dropBookkeeping(of: key, from: &known)
            guard overwritten(sent, by: theirs, mac: mac) else { continue }
            waited[key] = waited[key] ?? sent
            known[key] = commonCopy(of: uploads, before: before, theirs: theirs)
        }
    }

    static func noteUploads(_ plan: inout Plan, known: [String: Entry]) {
        for (key, sent) in plan.outgoing where listItemKey(key) != nil {
            let record = known[key].flatMap { $0.stamp.isJoining ? nil : $0 }
            guard let before = known[beforeKey(key)] ?? record else { continue }
            plan.entries[beforeKey(key)] = before
            let kept = keptUploads(of: key, in: known)
            let uploads = kept.first?.stamp == sent.stamp ? kept : [sent] + kept
            for (index, upload) in uploads.prefix(keptUploadCount).enumerated() {
                plan.entries[uploadKey(key, index + 1)] = upload
            }
        }
    }
}
