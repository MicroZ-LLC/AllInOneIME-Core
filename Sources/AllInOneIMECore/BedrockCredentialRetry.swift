import Foundation

extension BedrockError {
    public var isExpiredCredentials: Bool {
        let type: String?, message: String, status: Int?
        switch self {
        case let .http(s, t, m): (status, type, message) = (s, t, m)
        case let .stream(t, m): (status, type, message) = (nil, t, m)
        case .invalidRegion, .invalidResponse, .modelNotInRegion: return false
        }
        let lower = message.lowercased()
        let saysExpired =
            lower.contains("expired") && (lower.contains("token") || lower.contains("credential") || lower.contains("security"))
        switch type {
        case "ExpiredTokenException", "ExpiredToken", "UnrecognizedClientException": return true
        case "InvalidSignatureException": return saysExpired
        default: return status == 403 && saysExpired
        }
    }
}

extension ChatClient {
    func bedrockStream(
        _ body: ConverseRequest, config: Config,
        loadCredentials: @escaping CredentialLoader
    ) -> AsyncThrowingStream<BedrockStreamEvent, Error> {
        let bedrock = self.bedrock
        return taskStream { continuation in
            var resolved = try await loadCredentials(config.awsProfile)
            var retried = false
            while true {
                var answered = false
                let region = config.bedrockRegion(profileRegion: resolved.region)
                let modelId = config.bedrockModelId(in: region)
                do {
                    let stream = bedrock.converseStream(
                        body, modelId: modelId, region: region, credentials: resolved.credentials,
                        timeout: config.timeoutSeconds, masking: false)
                    for try await event in stream {
                        answered = true
                        continuation.yield(event)
                    }
                    return
                } catch let error as BedrockError where error.isExpiredCredentials && !answered && !retried {
                    retried = true
                    try Task.checkCancellation()
                    if let refresh = resolved.refresh {
                        resolved = try await refresh()
                    } else {
                        resolved = try await loadCredentials(config.awsProfile)
                    }
                    try Task.checkCancellation()
                } catch let error as BedrockError where error.isInvalidModel {
                    throw BedrockError.modelNotInRegion(model: modelId, region: region)
                } catch {
                    throw CredentialMask(resolved.credentials.accessKeyId, resolved.credentials.sessionToken).hiding(error)
                }
            }
        }
    }
}

extension Converter {
    func credentialsReady(for fast: FastRoute) async throws -> CredentialLoader {
        guard !fast.slow, fast.config.provider == .bedrock else { return loadCredentials }
        let (load, profile) = (loadCredentials, fast.config.awsProfile)
        let ready = Locked(initialState: Optional(try await load(profile)))
        return { asked in
            let kept =
                asked == profile
                ? ready.withLock { held in
                    defer { held = nil }
                    return held
                } : nil
            if let kept { return kept }
            return try await load(asked)
        }
    }
}
