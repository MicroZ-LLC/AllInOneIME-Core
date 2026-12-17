import Foundation

/// The kind of an error a request failed with, for the public log and `@reportissue`'s trace: never a message a server
/// sent, and its type or code only as a short code (`closedSet`) (moved out of InputSession.swift, which may not grow).
extension InputSession {
    /// An error's kind without any server-provided text (safe for the public log).
    public func errorKind(_ error: Error) -> String { services.errorKind(error) ?? Self.errorKind(error) }

    public static func errorKind(_ error: Error) -> String {
        switch error {
        case let BedrockError.http(status, type, _): return "http \(status) \(type.map(closedSet) ?? "-")"
        case let BedrockError.stream(type, _): return "stream \(closedSet(type))"
        case BedrockError.invalidResponse: return "invalid response"
        case BedrockError.invalidRegion: return "invalid region"
        case let ProviderError.http(provider, status, type, _):
            return "\(provider.rawValue) http \(status) \(type.map(closedSet) ?? "-")"
        case let ProviderError.stream(provider, type, _): return "\(provider.rawValue) stream \(closedSet(type))"
        case let ProviderError.missingKey(provider): return "\(provider.rawValue) no key"
        case let ProviderError.refused(provider): return "\(provider.rawValue) refused"
        case ProviderError.signedOut: return "hosted signed out"
        case ProviderError.quotaExhausted: return "hosted quota exhausted"
        case let NoteError.notionRefused(code):  // "HTTP 400" is ours, for an answer with no code (`NotionAPI.error`)
            return "notion refused \(code.hasPrefix("HTTP ") && Int(code.dropFirst(5)) != nil ? code : closedSet(code))"
        case let NoteError.notionTrouble(status): return "notion http \(status)"
        case let error as NoteError: return "note \(String(describing: error).prefix { $0 != "(" })"
        case let urlError as URLError: return "url \(urlError.code.rawValue)"
        default: return String(describing: type(of: error))
        }
    }

    /// A server's error type or code as it may go on to the diagnostics (the public log, `@reportissue`'s trace, the
    /// issue's draft and address): itself when it is a short code (`^[A-Za-z0-9_.:-]{1,40}$`), else `other`; never cut
    /// short (a cut type still carries the server's words). The errors keep the raw type for all else (the hosted
    /// service's refusals, the notices), but for a credential of the request in it: masked ("***", `CredentialMask`), so
    /// such a type is `other` here. Known gap, accepted (0.7.9 quality plan, row 6): one word the server echoes
    /// that fits the set (a name, "hello") passes; an allow-list of each provider's codes would close it.
    static func closedSet(_ value: String) -> String {
        // Its bytes, not its characters: a letter with a combining mark is no ASCII letter.
        let bytes = value.utf8
        let short = (1...40).contains(bytes.count) && bytes.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
                 UInt8(ascii: "_"), UInt8(ascii: "."), UInt8(ascii: ":"), UInt8(ascii: "-"): true
            default: false
            }
        }
        return short ? value : "other"
    }
}
