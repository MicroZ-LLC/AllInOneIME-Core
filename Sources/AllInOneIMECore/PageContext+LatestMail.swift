import Foundation

extension PageContext {
    func latestMail() -> (isYours: Bool?, yourName: String) {
        let unknown: (Bool?, String) = (nil, yourName), titleParts = title.components(separatedBy: " - ")
        guard titleParts.count > 2, let thread else { return unknown }
        let account = titleParts[titleParts.count - 2].lowercased()
        let lines = thread.components(separatedBy: "\n").prefix(threadBox?.lowerBound ?? .max)
        for index in lines.indices.dropFirst().reversed() where lines[index].hasPrefix("to ") {
            guard let sender = lines[index - 1].wholeMatch(of: #/([^<>:]+) <([^<>\s@]+@[^<>\s@]+)>(?: .*)?/#) else { continue }
            let (name, address) = (String(sender.1), String(sender.2))
            if address.lowercased() == account {
                let known = Prompt.names(yourName)
                return (true, (known + [name, address].filter { !known.contains($0) }).joined(separator: ", "))
            }
            let others = account.contains("@") && lines[index].dropFirst(3).components(separatedBy: ", ").contains("me")
            return (others ? false : nil, yourName)
        }
        return unknown
    }
}
