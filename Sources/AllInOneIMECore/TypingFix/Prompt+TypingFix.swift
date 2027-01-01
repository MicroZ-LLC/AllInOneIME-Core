import Foundation

extension Autocomplete {
    static let maxTokensWithFixes = 96
}

extension Prompt {
    static let typingFixNote =
        "\n\n" + typingFixRules + "\n\nExamples:\n"
        + typingFixExamples.map { "<before>\($0.text)</before>\n\($0.answer)" }.joined(separator: "\n")

    private static let typingFixRules = """
        Before you suggest words, check two things, in this order.

        1. Is there a slip of typing in the text before the caret?
        - A slip is a wrong homophone or near-homophone picked from the pinyin candidates (油箱 for 邮箱), or swapped, \
        missing or doubled letters.
        - Only what is certainly a slip, where you are sure what was meant. A wrong fix is far worse than a missed \
        slip.
        - Never change names, brands, jargon, slang, playful spellings, code, dialect, style, grammar, punctuation, \
        spacing, capital letters, traditional characters, numbers, or a word still being typed at the end.
        If so, write <fix>wrong→right</fix> first, one for each slip, two at most; "wrong" is copied exactly and is \
        only the word with the slip.

        2. Would the user's very next word be one of these values? Then the device fills it in, and your own words \
        there would be a guess. This wins over every rule above: it is the usual case when the text ends in "is", \
        "是", "about", "大概", "一共", "每人", "地址：" or the like and the value follows from the text.
        - mail (the user's own email address), link (a link they are about to paste)
        - arithmetic ending in =, for a number that follows from numbers in the text: 480/3=
        - money with both currencies' codes: 300 USD to CNY (to CNY when no target is said)
        - a measure whose other unit is asked: 5 miles
        - a time elsewhere, asked in the user's own time: 3pm PST
        - a day counted from today: in 3 days
        - a start and an end whose length is asked: 9:30-11:15
        - Any wording counts, also a loose, spoken or misspelled one; read the text as if its slips were fixed.
        - Copy the numbers from the text, in digits. Never work the value out.
        - Write a time with am or pm as soon as the text says which half of the day it is (早上八点到晚上九点 is 8am-9pm).
        - Money only when the text asks for another currency; a tip, a discount or a share of it is arithmetic.
        - Not when the text only mentions such a thing and goes on with other words, or it is someone else's address.
        If so, write <value>…</value> and no \(Autocomplete.opening). If not, write the continuation as usual.
        """

    private static let typingFixExamples = [
        (text: "文件传我油箱就好，地址是", answer: "<fix>油箱→邮箱</fix><value>mail</value>"),
        (text: "You can reach me at", answer: "<value>mail</value>"),
        (text: "老板的邮箱是", answer: "\(Autocomplete.opening)\(Autocomplete.closing)"),
        (text: "那篇文章的链接在这儿：", answer: "<value>link</value>"),
        (text: "水费 210，五个人平分，一人出", answer: "<value>210/5=</value>"),
        (text: "Rent went up 6% from 2100, so now it's", answer: "<value>2100*1.06=</value>"),
        (text: "这双鞋 95 欧元，折下来大概", answer: "<value>95 EUR to CNY</value>"),
        (text: "The trail is 12 km, or about", answer: "<value>12 km</value>"),
        (text: "他们那边纽约下午两点开始，我们这儿就是", answer: "<value>2pm EST</value>"),
        (text: "试用期还有 20 天，到期那天是", answer: "<value>in 20 days</value>"),
        (text: "早上七点半出发，十一点到，路上花了", answer: "<value>7:30am-11am</value>"),
        (text: "昨天花了 300 美元，有点", answer: "\(Autocomplete.opening)心疼。\(Autocomplete.closing)"),
        (
            text: "Lets meet tommorow and",
            answer: "<fix>tommorow→tomorrow</fix>\(Autocomplete.opening) go over the plan.\(Autocomplete.closing)"
        ),
        (text: "The haircut was $40 and I'm adding 20%, so all in it's", answer: "<value>40*1.2=</value>"),
    ]
}
