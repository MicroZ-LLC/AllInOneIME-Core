import Foundation

extension InputSession {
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

    static func closedSet(_ value: String) -> String {
        knownCodes.contains(value) ? value : "other"
    }

    static let knownCodes = Set<String>([
        "invalid_request_error", "authentication_error", "billing_error", "permission_error", "not_found_error",
        "request_too_large", "rate_limit_error", "api_error", "timeout_error", "overloaded_error",
        "invalid_api_key", "insufficient_quota", "rate_limit_exceeded", "model_not_found", "context_length_exceeded",
        "server_error", "unsupported_parameter", "unsupported_value",
        "CANCELLED", "UNKNOWN", "INVALID_ARGUMENT", "DEADLINE_EXCEEDED", "NOT_FOUND", "ALREADY_EXISTS", "PERMISSION_DENIED",
        "RESOURCE_EXHAUSTED", "FAILED_PRECONDITION", "ABORTED", "OUT_OF_RANGE", "UNIMPLEMENTED", "INTERNAL", "UNAVAILABLE",
        "DATA_LOSS", "UNAUTHENTICATED",
        "AccessDeniedException", "ValidationException", "ThrottlingException", "ResourceNotFoundException",
        "ServiceQuotaExceededException", "ModelTimeoutException", "ModelErrorException", "ModelNotReadyException",
        "ModelStreamErrorException", "InternalServerException", "ServiceUnavailableException", "ConflictException",
        "ExpiredTokenException", "ExpiredToken", "UnrecognizedClientException", "InvalidSignatureException",
        "IncompleteSignatureException", "MissingAuthenticationTokenException",
        "internalServerException", "modelStreamErrorException", "validationException", "throttlingException",
        "serviceUnavailableException",
        "internal_error",
        "invalid_json", "invalid_request_url", "invalid_request", "invalid_grant", "validation_error", "missing_version",
        "conflict_error",
        "error", "Exception", "Error",
    ]).union(HTTPProviders.hostedRefusals)
}
