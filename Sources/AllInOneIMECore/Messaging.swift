import Foundation

public struct Recipient: Hashable, Codable, Sendable {
    public var name: String
    public var handle: String

    public init(name: String, handle: String) {
        self.name = name
        self.handle = handle
    }

    public var displayName: String { name.isEmpty ? handle : name }
}

public protocol MessageSender: Sendable {
    func send(_ text: String, to recipient: Recipient) async throws
}

public enum MessageSendError: Error, Equatable, Sendable {
    case notPermitted
    case appMissing
    case failed(code: Int)

    public static func from(osascriptError message: String) -> MessageSendError {
        let code = errorCode(in: message) ?? 0
        return code == -1743 ? .notPermitted : .failed(code: code)
    }

    static func errorCode(in message: String) -> Int? {
        guard let open = message.lastIndex(of: "("), let close = message[open...].firstIndex(of: ")") else { return nil }
        return Int(message[message.index(after: open)..<close])
    }
}

public struct Contact: Equatable, Sendable {
    public var name: String
    public var otherNames: [String]
    public var handles: [String]
    let pinyin: String
    let initials: String

    public init(name: String, otherNames: [String] = [], handles: [String]) {
        self.name = name
        self.otherNames = otherNames.filter { !$0.isEmpty }
        self.handles = handles
        (pinyin, initials) = Self.pinyin(of: name)
    }

    static func pinyin(of name: String) -> (String, String) {
        guard name.containsHan,
            let latin = name.applyingTransform(.mandarinToLatin, reverse: false)?
                .applyingTransform(.stripDiacritics, reverse: false)?.lowercased()
        else { return ("", "") }
        let syllables = latin.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return (syllables.joined(), String(syllables.compactMap(\.first)))
    }

    public static func displayName(given: String, family: String, nickname: String = "", organization: String = "") -> String {
        let given = given.trimmingCharacters(in: .whitespaces), family = family.trimmingCharacters(in: .whitespaces)
        if !given.isEmpty || !family.isEmpty {
            if (given + family).containsHan { return family + given }
            return [given, family].filter { !$0.isEmpty }.joined(separator: " ")
        }
        return nickname.isEmpty ? organization : nickname
    }
}

public enum RecipientSearch {
    public static let limit = 8
    public static let recentLimit = 8

    public static func results(_ query: String, contacts: [Contact], recent: [String], limit: Int = limit) -> [Recipient] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        func recentRank(_ handle: String) -> Int { recent.firstIndex { sameHandle($0, handle) } ?? Int.max }
        if q.isEmpty {
            return recent.prefix(limit).map { handle in
                for contact in contacts {
                    if let known = contact.handles.first(where: { sameHandle($0, handle) }) {
                        return Recipient(name: contact.name, handle: known)
                    }
                }
                return Recipient(name: "", handle: handle)
            }
        }
        var found: [(recent: Int, rank: Int, order: Int, recipient: Recipient)] = []
        for (index, contact) in contacts.enumerated() {
            let byName = nameRank(q, contact)
            for (h, handle) in contact.handles.enumerated() {
                guard let rank = [byName, handleRank(q, handle)].compactMap({ $0 }).min() else { continue }
                found.append((recentRank(handle), rank, index * 100 + h, Recipient(name: contact.name, handle: handle)))
            }
        }
        var out = found.sorted { ($0.recent, $0.rank, $0.order) < ($1.recent, $1.rank, $1.order) }.map(\.recipient)
        var seen = Set<String>()
        out = out.filter { seen.insert($0.handle).inserted }
        if let typed = typedHandle(query), !out.contains(where: { sameHandle($0.handle, typed) }) {
            return Array(out.prefix(limit - 1)) + [Recipient(name: "", handle: typed)]
        }
        return Array(out.prefix(limit))
    }

    static func nameRank(_ q: String, _ contact: Contact) -> Int? {
        let name = contact.name.lowercased()
        if name.isEmpty { return nil }
        if name == q { return 0 }
        if name.hasPrefix(q) { return 1 }
        if !contact.pinyin.isEmpty, contact.pinyin.hasPrefix(q) || contact.initials.hasPrefix(q) { return 2 }
        let words = name.split(separator: " ").map(String.init) + contact.otherNames.map { $0.lowercased() }
        if words.contains(where: { $0.hasPrefix(q) }) { return 3 }
        if name.contains(q) || contact.otherNames.contains(where: { $0.lowercased().contains(q) })
            || q.count >= 2 && contact.pinyin.contains(q)
        {
            return 4
        }
        return nil
    }

    static func handleRank(_ q: String, _ handle: String) -> Int? {
        let handle = handle.lowercased()
        if handle.contains("@") {
            if handle.hasPrefix(q) { return 3 }
            return q.count >= 2 && handle.contains(q) ? 5 : nil
        }
        guard looksLikePhone(q) else { return nil }
        let typed = digits(q), number = digits(handle)
        guard typed.count >= 2 else { return nil }
        if number.hasPrefix(typed) { return 3 }
        return number.contains(typed) ? 5 : nil
    }

    static func looksLikePhone(_ text: String) -> Bool {
        !text.isEmpty && text.allSatisfy { $0.isASCII && ($0.isNumber || "+-() .".contains($0)) } && text.contains(where: \.isNumber)
    }

    static func digits(_ text: String) -> String { String(text.filter { $0.isASCII && $0.isNumber }) }

    public static func typedHandle(_ query: String) -> String? {
        let text = query.trimmingCharacters(in: .whitespaces)
        if !text.contains(" "), let at = text.firstIndex(of: "@"), at != text.startIndex,
            text[text.index(after: at)...].contains("."), !text.hasSuffix("."), text.filter({ $0 == "@" }).count == 1
        {
            return text
        }
        if looksLikePhone(text), digits(text).count >= 5 { return text }
        return nil
    }

    public static func sameHandle(_ a: String, _ b: String) -> Bool {
        if a.contains("@") || b.contains("@") { return a.lowercased() == b.lowercased() }
        let x = digits(a), y = digits(b)
        guard !x.isEmpty, !y.isEmpty else { return a == b }
        if x == y { return true }
        return min(x.count, y.count) >= 7 && (x.hasSuffix(y) || y.hasSuffix(x))
    }

    public static func remember(_ handle: String, in recent: [String]) -> [String] {
        Array(([handle] + recent.filter { !sameHandle($0, handle) }).prefix(recentLimit))
    }
}

extension CommandPipeline {
    public static func unchanged(_ text: String) -> AsyncThrowingStream<ConversionUpdate, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(
                ConversionUpdate(
                    result: ConversionResult(versions: [CandidateLine(text)]), rawText: text,
                    isFinal: true, elapsed: 0, firstTokenLatency: nil, fromCache: false))
            continuation.finish()
        }
    }
}
