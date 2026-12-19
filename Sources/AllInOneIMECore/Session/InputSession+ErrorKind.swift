import Foundation

/// The kind of an error a request failed with, for the public log and `@reportissue`'s trace: never a message a server
/// sent, and its type or code only as one a provider sends (`closedSet`) (moved out of InputSession.swift, which may
/// not grow).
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
        case let NoteError.notionRefused(code): return "notion refused \(closedSet(code))"
        case let NoteError.notionRefusedHTTP(status): return "notion refused HTTP \(status)"
        case let NoteError.notionTrouble(status): return "notion http \(status)"
        case let error as NoteError: return "note \(String(describing: error).prefix { $0 != "(" })"
        case let urlError as URLError: return "url \(urlError.code.rawValue)"
        default: return String(describing: type(of: error))
        }
    }

    /// A server's error type or code as it may go on to the diagnostics (the public log, `@reportissue`'s trace, the
    /// issue's draft and address): itself when it is one the providers send (`knownCodes`, exactly, case and all),
    /// else `other`, however short and whatever its characters: a server may echo what the user typed as its type or
    /// code (a project's name, a word). The errors keep the raw type for all else (the hosted service's refusals, the
    /// notices), but for a credential of the request in it: masked ("***", `CredentialMask`), so such a type is `other`
    /// here.
    static func closedSet(_ value: String) -> String {
        knownCodes.contains(value) ? value : "other"
    }

    /// The error types and codes each provider documents (0.7.9 quality plan, row 6), and the placeholders the clients
    /// write for an error that has none ("error", "Exception", "Error").
    static let knownCodes = Set<String>([
        // The Claude API's error types.
        "invalid_request_error", "authentication_error", "billing_error", "permission_error", "not_found_error",
        "request_too_large", "rate_limit_error", "api_error", "timeout_error", "overloaded_error",
        // OpenAI's error types and codes (an OpenAI-compatible service's mostly the same).
        "invalid_api_key", "insufficient_quota", "rate_limit_exceeded", "model_not_found", "context_length_exceeded",
        "server_error", "unsupported_parameter", "unsupported_value",
        // Gemini's statuses (google.rpc.Code).
        "CANCELLED", "UNKNOWN", "INVALID_ARGUMENT", "DEADLINE_EXCEEDED", "NOT_FOUND", "ALREADY_EXISTS", "PERMISSION_DENIED",
        "RESOURCE_EXHAUSTED", "FAILED_PRECONDITION", "ABORTED", "OUT_OF_RANGE", "UNIMPLEMENTED", "INTERNAL", "UNAVAILABLE",
        "DATA_LOSS", "UNAUTHENTICATED",
        // Bedrock's HTTP errors (x-amzn-ErrorType, __type), AWS's for the request's signature and credentials too.
        "AccessDeniedException", "ValidationException", "ThrottlingException", "ResourceNotFoundException",
        "ServiceQuotaExceededException", "ModelTimeoutException", "ModelErrorException", "ModelNotReadyException",
        "ModelStreamErrorException", "InternalServerException", "ServiceUnavailableException", "ConflictException",
        "ExpiredTokenException", "ExpiredToken", "UnrecognizedClientException", "InvalidSignatureException",
        "IncompleteSignatureException", "MissingAuthenticationTokenException",
        // Bedrock's ConverseStream exceptions, as its event stream names them.
        "internalServerException", "modelStreamErrorException", "validationException", "throttlingException",
        "serviceUnavailableException",
        // The hosted service's own, and its model's refusals (below) in an answer not read as one (`httpError`).
        "internal_error",
        // Notion's codes of a 400 or 409 (the 4xx a note's save reports as Notion's code: `NotionAPI.error`).
        "invalid_json", "invalid_request_url", "invalid_request", "invalid_grant", "validation_error", "missing_version",
        "conflict_error",
        // The clients' placeholders: an error object with no type, an exception or error frame with none.
        "error", "Exception", "Error",
    ]).union(HTTPProviders.hostedRefusals)
}
