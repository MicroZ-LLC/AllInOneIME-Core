import Foundation

extension FrontPointer {
    struct Request {
        let original: [Character]
        let units: [Unit]
        private(set) var dropped: [Int] = []
        private(set) var blocked: Set<Int> = []
        private(set) var closedBySeparable = false
        private(set) var endedSoftened = false
        private(set) var beyondBare = false

        init?(_ text: String, final: Bool) {
            let lower = Array(text.lowercased())
            original = lower.count == text.count ? Array(text) : lower
            guard !Self.isContent(lower) else { return nil }
            var all = FrontPointer.units(lower)
            if !final, let last = lower.last(where: { !$0.isWhitespace }), last.isLetter || last.isNumber, !isUnspaced(last),
                all.last?.kind == .word
            {
                all[all.count - 1].open = true
            }
            var kept: [Unit] = [], index = 0
            while index < all.count {
                if let filler = fillers.first(where: { match($0, at: index, in: all) }) {
                    dropped += all[index..<index + filler.units.count].flatMap(\.range)
                    index += filler.units.count
                } else {
                    kept.append(all[index])
                    index += 1
                }
            }
            while let last = kept.last {
                if (documentPlaces + keptBeforeDe).contains(where: { match($0, at: kept.count - $0.units.count, in: kept) }) { break }
                let count: Int? =
                    last.kind == .mark
                    ? 1
                    : trailing.first { match($0, at: kept.count - $0.units.count, in: kept) }?.units.count
                guard let count else { break }
                if count == 1, separable.contains(last.text) { closedBySeparable = true }
                endedSoftened = softeners.contains { $0.units.count == count && match($0, at: kept.count - count, in: kept) }
                dropped += kept.suffix(count).flatMap(\.range)
                kept.removeLast(count)
            }
            units = kept
            let words = units.filter { $0.kind == .word }.count, characters = units.filter { $0.kind == .unspaced }.count
            guard words <= namedLimit.words, characters <= namedLimit.characters else { return nil }
            beyondBare = words > bareLimit.words || characters > bareLimit.characters
            for start in units.indices {
                for phrase in exceptions where match(phrase, at: start, in: units) { blocked.formUnion(start..<start + phrase.units.count) }
            }
        }

        static func isContent(_ characters: [Character]) -> Bool {
            for (index, character) in characters.enumerated() {
                if ":：\"“”„「」『』«»‹›".contains(character) || character.isNewline { return true }
                guard "'‘’".contains(character) else { continue }
                let inWord = index > 0 && characters[index - 1].isLetter && index + 1 < characters.count && characters[index + 1].isLetter
                if !inWord { return true }
            }
            return String(characters).split(whereSeparator: \.isWhitespace).contains { isAddress($0) }
        }

        static func isAddress(_ token: Substring) -> Bool {
            if token.hasPrefix("www.") { return true }
            if let at = token.firstIndex(of: "@"), at > token.startIndex,
                let dot = token[at...].firstIndex(of: "."), token.index(after: dot) < token.endIndex, token.index(after: at) < dot
            {
                return true
            }
            let host = token.prefix { $0 != "/" }
            guard let dot = host.lastIndex(of: "."), dot > host.startIndex else { return false }
            let name = host[..<dot]
            return webDomains.contains(String(host[host.index(after: dot)...]))
                && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "-.".contains($0)) }
        }

        static let webDomains: Set<String> = [
            "com", "org", "net", "io", "dev", "app", "ai", "co", "cn", "jp", "kr", "de", "fr",
            "es", "br", "uk", "edu", "gov", "me", "tv",
        ]

        func pointers(converts: Bool) -> [Range<Int>] {
            if converts { return converted().map { [$0.pointer] } ?? [] }
            var found: [Range<Int>] = [], start = 0
            while start < units.count {
                if let range = pointer(at: start) {
                    found.append(range)
                    start = range.upperBound
                } else {
                    start += 1
                }
            }
            return found
        }

        private func pointer(at start: Int) -> Range<Int>? {
            for place in documentPlaces + whatIsThis where match(place, at: start, in: units) && free(start, place) {
                return start..<start + place.units.count
            }
            for place in locationWords where match(place, at: start, in: units) && free(start, place) {
                if locates(start, start + place.units.count) { return start..<start + place.units.count }
            }
            for word in demonstratives where match(word.phrase, at: start, in: units) && free(start, word.phrase) {
                let end = start + word.phrase.units.count
                if let noun = frontNouns.first(where: { match($0, at: end, in: units, open: true) }) {
                    return start..<end + noun.units.count
                }
                guard word.pronoun, !beyondBare else { continue }
                if !word.far && end == units.count && endsAsRequest(start) || inFrame(word, start, end) { return start..<end }
            }
            return nil
        }

        func converted() -> (pointer: Range<Int>, end: Int)? {
            let start = units.first.map { chineseObjectMarks.contains($0.text) } == true ? 1 : 0
            guard let pointer = convertedPointer(at: start) else { return nil }
            var end = pointer.upperBound
            if let joiner = joiners.first(where: { match($0, at: end, in: units) }) { end += joiner.units.count }
            if end < units.count, units[end].text == "を", goesInto(at: end + 1) { end += 1 }
            guard end == units.count || goesInto(at: end) || separators.contains(units[end].text) && instructs(at: end + 1)
            else { return nil }
            return (pointer, end)
        }

        private func convertedPointer(at start: Int) -> Range<Int>? {
            if let place = allPlaces.first(where: { match($0, at: start, in: units) && free(start, $0) }) {
                return start..<start + place.units.count
            }
            for word in demonstratives where match(word.phrase, at: start, in: units) && free(start, word.phrase) {
                let end = start + word.phrase.units.count
                if let noun = frontNouns.first(where: { match($0, at: end, in: units, open: true) }) {
                    return start..<end + noun.units.count
                }
                if word.pronoun, !word.far, !beyondBare { return start..<end }
            }
            return nil
        }

        func locates(_ start: Int, _ end: Int) -> Bool {
            if nextToAmount(start, end) { return false }
            let noun = { (index: Int) in frontNouns.contains { match($0, at: index, in: self.units, open: true) } }
            if start == 0,
                end == units.count || noun(end) || locationFollowers.contains(where: { match($0, at: end, in: units) })
                    || closesSoftened(start, end)
            {
                return true
            }
            if noun(end) || nounLinks.contains(where: { match($0, at: end, in: units) && noun(end + $0.units.count) }) { return true }
            let nounBefore = { (index: Int) in frontNouns.contains { match($0, at: index - $0.units.count, in: self.units) } }
            if nounBefore(start) || start > 1 && units[start - 1].text == "de" && nounBefore(start - 1) { return true }
            let verbEnd = verbEnd(before: start, me: false)
            if verbEnd > 0, chineseObjectMarks.contains(units[verbEnd - 1].text) { return true }
            return verbStart(requestVerbs, endingAt: verbEnd).map { !saysWhoDoesIt(before: $0) } ?? false
        }

        private func nextToAmount(_ start: Int, _ end: Int) -> Bool {
            if units[start].text == "以", start > 0 {
                let before = units[start - 1]
                if before.text.contains(where: \.isNumber) || amounts.contains(before.text) { return true }
                if before.kind == .word, start > 1, units[start - 2].text.contains(where: \.isNumber) { return true }
            }
            guard end < units.count, let first = units[end].text.first, first.isNumber, !isUnspaced(first) else { return false }
            if end + 1 < units.count, frontMeasures.contains(units[end + 1].text) { return false }
            return !(end + 1...end + 2).contains { index in frontNouns.contains { match($0, at: index, in: units, open: true) } }
        }

        private func endsAsRequest(_ start: Int) -> Bool {
            guard start > 0 else { return true }
            let end = verbEnd(before: start, me: true)
            let softened = softeners.contains { match($0, at: end, in: units) }
            if let verb = verbStart(askingVerbs + (softened ? [look] : []), endingAt: end) { return !saysWhoDoesIt(before: verb) }
            return japaneseVerb(before: start)
        }

        private func verbEnd(before index: Int, me: Bool) -> Int {
            if let softener = softeners.first(where: { match($0, at: index - $0.units.count, in: units) }) {
                return index - softener.units.count
            }
            return me && index > 0 && units[index - 1].text == "me" ? index - 1 : index
        }

        private func closesSoftened(_ start: Int, _ end: Int) -> Bool {
            guard start == 0, endedSoftened, let verb = verbStart(softenedVerbs, endingAt: units.count) else { return false }
            return verb == end || helpers.contains { match($0, at: end, in: units) && end + $0.units.count == verb }
        }

        private func verbStart(_ verbs: [Phrase], endingAt end: Int) -> Int? {
            if let verb = verbs.first(where: { match($0, at: end - $0.units.count, in: units) }) { return end - verb.units.count }
            return firstVerbs.contains { end == $0.units.count && match($0, at: 0, in: units) } ? 0 : nil
        }

        private func saysWhoDoesIt(before index: Int) -> Bool {
            var end = index
            while end > 0 {
                if let subject = subjects.first(where: { match($0, at: end - $0.units.count, in: units) }) {
                    let before = end - subject.units.count
                    if before == 0 || !forWhom.contains(units[before - 1].text) { return true }
                }
                guard let between = beforeTheVerb.first(where: { match($0, at: end - $0.units.count, in: units) }) else { return false }
                end -= between.units.count
            }
            return false
        }

        private func japaneseVerb(before start: Int) -> Bool {
            var before = units[..<start].map(\.text).joined()
            if let last = before.last, "、,，".contains(last) { before.removeLast() }
            return japaneseVerbs.contains { verb in japaneseEndings.contains { before.hasSuffix(verb + $0) } }
        }

        private func free(_ start: Int, _ phrase: Phrase) -> Bool {
            !(start..<start + phrase.units.count).contains { blocked.contains($0) }
        }

        private func inFrame(_ word: Demonstrative, _ start: Int, _ end: Int) -> Bool {
            let meaning = meaningAsked.contains { match($0, at: start - $0.units.count, in: units) }
            switch word.tongue {
            case .english:
                return englishFrame(start, end)
            case .french:
                return meaning || match(FrontPointer.veutDire, at: end, in: units)
            case .chinese:
                if start > 0 && chineseObjectMarks.contains(units[start - 1].text) || closesSoftened(start, end) { return true }
                let next = end < units.count && units[end].text == "是" ? end + 1 : end
                return chineseFrames.contains { match($0, at: next, in: units) }
            case .japanese:
                return japaneseRequest(after: end)
            case .korean:
                return koreanRequest(after: end)
            case .german:
                return meaning || closedBySeparable && end == units.count
            case .spanish, .portuguese:
                return meaning
            }
        }

        private func englishFrame(_ start: Int, _ end: Int) -> Bool {
            let before = { (offset: Int) in start >= offset ? self.units[start - offset].text : "" }
            if before(2) == "what", ["does", "do"].contains(before(1)) {
                return end < units.count && !units[end].open && ["mean", "say"].contains(units[end].text)
            }
            return end == units.count && (before(2) == "what" && ["is", "are"].contains(before(1)) || before(1) == "what's")
        }

        private func koreanRequest(after end: Int) -> Bool {
            let bit = end < units.count && units[end].text == "좀"
            let next = bit ? end + 1 : end
            guard next < units.count, units[next].kind == .word else { return false }
            let word = units[next].text
            if !bit, koreanQuestions.contains(where: { word.hasPrefix($0) }) { return true }
            guard let verb = koreanVerbs.first(where: { word.hasPrefix($0) }) else { return false }
            let ending = String(word.dropFirst(verb.count))
            return (ending.isEmpty || koreanAsks.contains(ending))
                && units[(next + 1)...].allSatisfy { $0.kind == .word && koreanAsks.contains($0.text) }
        }

        private func japaneseRequest(after end: Int) -> Bool {
            var rest = units[end...].map(\.text).joined()
            if let particle = japaneseParticles.first(where: { rest.hasPrefix($0) }) { rest.removeFirst(particle.count) }
            if rest.hasPrefix("ちょっと") { rest.removeFirst("ちょっと".count) }
            if let language = japaneseLanguages.first(where: { rest.hasPrefix($0 + "に") }) { rest.removeFirst(language.count + 1) }
            if japaneseEndings.contains(rest) { return true }
            if rest.hasPrefix("どう") { rest.removeFirst(2) }
            if let verb = japaneseVerbs.first(where: { rest.hasPrefix($0) }) { rest.removeFirst(verb.count) }
            return japaneseEndings.contains(rest)
        }

        private func goesInto(at index: Int) -> Bool {
            let named = intoForms.contains { form in
                form.into.contains { verb in
                    let next = index + verb.units.count
                    return match(verb, at: index, in: units)
                        && form.languages.contains { match($0, at: next, in: units) && next + $0.units.count == units.count }
                }
            }
            return named || japaneseInto(at: index) || koreanInto(at: index)
        }

        private func japaneseInto(at index: Int) -> Bool {
            let rest = units[index...].map(\.text).joined()
            let starts = japaneseLanguageVerbs + japaneseLanguages.flatMap { language in japaneseIntoVerbs.map { language + "に" + $0 } }
            return starts.contains { start in
                rest.hasPrefix(start) && (rest.count == start.count || japaneseEndings.contains(String(rest.dropFirst(start.count))))
            }
        }

        private func koreanInto(at index: Int) -> Bool {
            guard index < units.count, units[index].kind == .word, !units[index].open else { return false }
            let word = units[index].text
            guard koreanLanguages.contains(where: { word == $0 + "로" || word == $0 + "으로" }) else { return false }
            return units[(index + 1)...].allSatisfy {
                $0.kind == .word && !$0.open && ($0.text.hasPrefix("번역") || koreanIntoEndings.contains($0.text))
            }
        }

        private func instructs(at index: Int) -> Bool {
            guard index < units.count else { return false }
            let into = intoForms.contains { form in
                form.into.contains { verb in
                    match(verb, at: index, in: units) && form.languages.contains { match($0, at: index + verb.units.count, in: units) }
                }
            }
            return into || (allLanguages + requestVerbs + workVerbs + styleWords).contains { match($0, at: index, in: units) }
        }

        func joined(_ range: Range<Int>) -> Range<Int> {
            let lower =
                range.lowerBound > 0 && chineseObjectMarks.contains(units[range.lowerBound - 1].text)
                ? range.lowerBound - 1 : range.lowerBound
            let joiner = joiners.first { match($0, at: range.upperBound, in: units) }
            return lower..<range.upperBound + (joiner?.units.count ?? 0)
        }
    }

    static let bareLimit = (words: 6, characters: 15)
    static let namedLimit = (words: 12, characters: 30)

    static let veutDire = Phrase("veut dire")
    static let joiners: [Phrase] = phrases(["说的", "說的", "发的", "發的", "的"])

    static func match(_ phrase: Phrase, at start: Int, in units: [Unit], open: Bool = false) -> Bool {
        guard start >= 0, start + phrase.units.count <= units.count else { return false }
        for (offset, text) in phrase.units.enumerated() {
            let unit = units[start + offset]
            if phrase.ending != .exact, offset == phrase.units.count - 1 {
                guard unit.kind == .word, unit.text.hasPrefix(text), !unit.open || open else { return false }
                let after = String(unit.text.dropFirst(text.count))
                guard phrase.ending == .prefix || after.isEmpty || koreanParticles.contains(after) else { return false }
            } else {
                guard unit.text == text, !unit.open else { return false }
            }
        }
        return true
    }
}
