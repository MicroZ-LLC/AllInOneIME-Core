struct AgentBoxLine {
    private struct Image {
        let lettersBefore: Int
        let picture: String
    }

    static let bullets: Set<Character> = ["-", "*", "•", "◦", "▪"]

    private let number: Substring?
    private let words: [Substring]
    private let images: [Image]

    static func lines(of text: String) -> [AgentBoxLine] {
        text.split(whereSeparator: \.isNewline).map(AgentBoxLine.init).filter { !$0.words.isEmpty || !$0.images.isEmpty }
    }

    private init(_ text: Substring) {
        let pictures = text.filter(AgentBoxContent.isShownAsImage).map { AgentField.visible(String($0)) }
        let shown = AgentField.visible(String(text.map { AgentBoxContent.isShownAsImage($0) ? AgentBoxContent.image : $0 }))
        let line = shown.drop(while: \.isWhitespace)
        let digits = line.prefix(while: \.isNumber)
        let mark = digits.isEmpty ? line.prefix { Self.bullets.contains($0) } : line.dropFirst(digits.count).prefix { ".)".contains($0) }
        let rest = line.dropFirst(digits.count + mark.count)
        let isListed = mark.count == 1 && rest.first?.isWhitespace == true && !rest.allSatisfy(\.isWhitespace)
        let content = isListed ? rest : line
        number = isListed && !digits.isEmpty ? digits : nil
        words = content.split { $0.isWhitespace || $0 == AgentBoxContent.image }
        images = zip(Self.lettersBeforeImages(in: content), pictures).map { Image(lettersBefore: $0, picture: $1) }
    }

    private static func lettersBeforeImages(in content: Substring) -> [Int] {
        var letters = 0
        return content.reduce(into: []) { places, character in
            if character == AgentBoxContent.image { places.append(letters) } else if !character.isWhitespace { letters += 1 }
        }
    }

    func shows(_ written: AgentBoxLine) -> Bool {
        words == written.words && (number == nil || written.number == nil || number == written.number)
            && images.count == written.images.count
            && zip(images, written.images).allSatisfy { seen, own in
                seen.lettersBefore == own.lettersBefore && (seen.picture == String(AgentBoxContent.image) || seen.picture == own.picture)
            }
    }
}
