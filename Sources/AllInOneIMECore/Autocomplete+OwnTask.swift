import Foundation

extension Autocomplete {
    static func speaksOfItsOwnTask(_ line: String) -> Bool {
        ownTask?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    static func thinksAloudInATag(_ raw: String, before: String) -> Bool {
        guard !raw.contains(opening), !before.contains("<") else { return false }
        let text = raw.drop { $0.isWhitespace }
        guard text.first == "<", !tags.contains(where: text.hasPrefix) else { return false }
        return text.dropFirst().first?.isLetter == true
    }

    private static let ownTask = try? NSRegularExpression(pattern: "(?i)" + (english + chinese).joined(separator: "|"))

    private static let english = [
        #"\bas an? (?:AI|language model)\b"#,
        #"\bcontinuations?\b"#,
        #"\b(?:continue|complete|finish|follow) (?:this|the|your) (?:text|sentence|message|phrase|word)\b"#,
        #"\b(?:next|following|missing) (?:words?|part of the (?:text|sentence))\b"#,
        #"\bthe user (?:is|was|seems|appears|wants|may|might|could|would|probably|likely)\b[^.!?]{0,30}\b(?:typ|writ|say|ask|repl|continu|mean|describ)"#,
        #"\bwhat (?:the user|you)\b[^.!?]{0,20}\b(?:about to|wants? to|going to|trying to) (?:write|type|say)\b"#,
        #"\b(?:enough|more|further|sufficient|without|no) (?:\w+ )?(?:context|information|text)\b[^.!?]{0,40}\b(?:complet|continu|finish|suggest|predict|guess)"#,
        #"(?:\bnot|n['’]t) enough context\b"#,
        #"\bbased on the (?:context|conversation|text|previous|preceding)\b"#,
        #"\bthe (?:provided |given |typed )?(?:text|sentence|message|context|conversation)\b[^.!?]{0,20}\b(?:is|seems|looks) (?:already )?(?:complete|finished|incomplete|unfinished|empty|unclear|too short|cut off)\b"#,
        #"\bthe (?:text|sentence|message|conversation|context)\b[^.!?]{0,20}\b(?:ends? (?:abruptly|here)|stops|breaks off|gives no|(?:doesn['’]t|does not) (?:say|tell|mention|give|specify))\b"#,
        #"\bhow (?:the|this|your) (?:text|sentence|message) (?:goes on|continues|should go on|should continue)\b"#,
        #"\b(?:can['’]?t|cannot|couldn['’]?t|unable to|no way to) (?:tell|know|say|see|determine|infer|work out|find out)\b[^.!?]{0,60}\bfrom (?:the|this|your|what is) (?:given )?(?:text|context|conversation|chat|written)\b"#,
        #"\bI (?:won['’]t|can['’]?t|cannot|shouldn['’]t|should not|will not) (?:guess|complete it|invent|make (?:it|one|that) up|predict)\b"#,
    ]

    private static let chinese = [
        "(?<!继)续写|(?<!繼)續寫|补全|補全|(?:接着|接著|往下|继续|繼續)写(?:这|這)|接下去(?:写|寫|的)",
        "用户(?:似乎|可能|想|正在|在写|要|的意思|没)|用戶(?:似乎|可能|想|正在|在寫|要|的意思|沒)|使用者(?:似乎|可能|想|正在|要)",
        "作为(?:一个|一名|一款)? ?AI|作為(?:一個|一名|一款)? ?AI",
        "(?:根据|從|从|根據)(?:上下文|前文|上文|前面的(?:内容|文字|內容))",
        "(?:上下文|前文|上文|文本|文中|光标前?的?|游標前?的?|这段文字|這段文字|这段话|這段話|这句话|這句話|句子|内容|內容)[^。！？]{0,12}"
            + "(?:无法(?:判断|确定|继续)|不足|不够|不夠|没有(?:给出|提供|提到|说|这个)|沒有(?:給出|提供|提到|說)|不完整|不明确|不明確|已经写完|已經寫完|太少|中断|中斷|猜不)",
        "(?:无法|不能|没法|没办法|看不出|看不懂|猜不出|不知道(?:该怎么|后面|接下来)|無法|沒法|沒辦法|猜不出|不好)[^。！？]{0,10}"
            + "(?:上下文|前文|上文|文本|这段文字|這段文字|这句话|這句話|这段话|這段話|接下去|接着写|接著寫|下一个词|下一個詞|后面(?:的内容|是什么)|後面(?:的內容|是什麼))",
        "(?:信息|資訊|内容|內容|文字)(?:不够|不足|太少|不夠)[^。！？]{0,8}(?:不能|无法|没法|無法|沒法|猜)",
        "(?:更多|足够|足夠)的?(?:上下文|内容|信息|文字|內容|資訊)[^。！？]{0,10}(?:继续|繼續|才能|接着|接著|来)",
        "接下来的词|接下來的詞|不(?:替你)?(?:猜|编|編)(?:了|造)?[。，]?$|留空",
    ]
}
