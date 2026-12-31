import Foundation

extension Autocomplete {
    static let maxTokensWithFixes = 96
}

extension Prompt {
    static let typingFixRules = """


        Two things come before that form when they apply:

        1. A slip of typing in the text before the caret: write <fix>wrong→right</fix> first, one for each slip, two at \
        most. "wrong" is copied exactly from the text and is only the word with the slip.
        - A slip is a wrong homophone or near-homophone picked from the pinyin candidates (油箱 for 邮箱), or swapped, \
        missing or doubled letters.
        - Only what is certainly a slip, where you are sure what was meant. A wrong fix is far worse than a missed slip.
        - Never change names, brands, jargon, slang, playful spellings, code, dialect, style, grammar, punctuation, \
        spacing, capital letters, traditional characters, numbers, or a word still being typed at the end.

        2. The text stops exactly where a value comes next that the device can fill in: write <value>…</value> in place of \
        \(Autocomplete.opening), with one of
        - mail (the user's own email address), link (a link they are about to paste)
        - arithmetic ending in =, for a number that follows from numbers in the text: 480/3=
        - money with both currencies' codes: 300 USD to CNY (to CNY when no target is said)
        - a measure whose other unit is asked: 5 miles
        - a time elsewhere, asked in the user's own time: 3pm PST
        - a day counted from today: in 3 days
        - a start and an end whose length is asked: 9:30-11:15
        Never work the value out. When the text only mentions such a thing, isn't about the user's own address, or you \
        aren't sure, write the continuation as usual.
        """
}
