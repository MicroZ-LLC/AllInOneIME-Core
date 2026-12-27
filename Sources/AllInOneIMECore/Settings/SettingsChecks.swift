import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension SettingsStore {
    public static func testConnection(_ config: Config, loadCredentials: @escaping Converter.CredentialLoader) async -> TestStatus {
        let converter = Converter(loadConfig: { config }, loadCredentials: loadCredentials)
        let sample =
            switch config.inputLanguages.first ?? .english {
            case .chinese: "我今天有点不舒服"
            case .english: "i dont feel so good today"
            case .french: "je me sens pas tres bien aujourdhui"
            case .korean: "오늘 몸이 좀 안 좋아요"
            case .hindi: "आज मेरी तबीयत ठीक नहीं है"
            }
        do {
            var final = ConversionResult.empty
            var elapsed: TimeInterval = 0
            for try await update in converter.convert(sample) where update.isFinal {
                final = update.result
                elapsed = update.elapsed
            }
            let versions = AICommand.round(question: sample, written: final.versions.first?.text ?? "", complete: true).versions
                .map(AICommand.labelled)
            guard let first = versions.first?.text else {
                let none = tr("没有返回结果", "no result")
                guard config.provider != .bedrock else { throw BedrockError.invalidResponse(none) }
                throw ProviderError.invalidResponse(config.provider, none)
            }
            let shown = Set([sample, first].map(\.wordingKey))
            let rewrite =
                versions.dropFirst().first { !shown.contains($0.text.wordingKey) }
                .map { "\n" + ($0.label.isEmpty ? "" : $0.label + tr("：", ": ")) + $0.text } ?? ""
            let unstreamed =
                config.provider == .openai && converter.client.bedrock.streaming.skips(config.settings(for: .openai))
                ? "\n" + tr("（没有用流式：这个服务对流式请求没有回答）", "(without streaming: this service didn't answer a streamed request)") : ""
            return .passed(String(format: tr("%.1f 秒：%@%@", "%.1f s: %@%@"), elapsed, first, rewrite) + unstreamed)
        } catch {
            return .failed(UIText.describe(error))
        }
    }

    public static func resolveNotion(link: String, kept: NotionTarget?, session: URLSession) async throws -> NotionTarget {
        let link = link.trimmingCharacters(in: .whitespacesAndNewlines)
        let id: String
        if link.isEmpty {
            guard let kept else { throw NoteError.notionNotSetUp }
            id = kept.id
        } else {
            guard let found = NotionLink.id(from: link) else { throw NoteError.notNotionLink }
            id = found
        }
        let token = await Task.detached { NotionAPI.loadToken() }.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !token.isEmpty else { throw NoteError.notionNotSetUp }
        return try await NotionAPI.resolve(id, token: token, session: session)
    }

    public func useNotion(_ target: NotionTarget) {
        config.notes.notion = target
        config.notes.destination = .notion
        save()
    }
}
