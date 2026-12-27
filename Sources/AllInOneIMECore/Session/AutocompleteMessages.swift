import Foundation

struct AutocompleteMessages {
    let words: InterfaceWords

    init(language: String) { words = InterfaceWords(language: language) }

    func stopped(in app: String) -> String {
        words.tr(
            "续写在「\(app)」里没用上，已在这个 App 里停下（可以在设置 →「更多设置」→「隐私」→「学到的内容…」里撤销）",
            "Autocomplete wasn't used in \(app), so it stopped there (Settings → More Settings → Privacy → Learned… can undo it)")
    }

    func unavailable(_ reason: String) -> String {
        words.tr("续写需要本机的 Apple Intelligence：\(reason)", "Autocomplete needs Apple Intelligence on this Mac: \(reason)")
    }

    func noAnswer(from provider: String, _ reason: String) -> String {
        words.tr("续写没拿到 \(provider) 的回应：\(reason)", "Autocomplete got no answer from \(provider): \(reason)")
    }
}
