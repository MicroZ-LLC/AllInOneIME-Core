import Foundation

extension Autocomplete {
    static func isARemark(_ line: String, in raw: String) -> Bool { !opens(raw) && speaksOfItsOwnTask(line) }

    static func speaksOfItsOwnTask(_ line: String) -> Bool {
        ownTask?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    static func thinksAloudInATag(_ raw: String, before: String) -> Bool {
        guard !opens(raw), !before.contains("<") else { return false }
        let text = raw.drop { $0.isWhitespace }
        guard text.first == "<", !tags.contains(where: { text.hasPrefix($0) && !conversationTags.contains($0) }) else { return false }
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
        #"\bthe (?:text|sentence|message|conversation|context|draft|\w+ fragment)\b[^.!?]{0,20}\b(?:ends? (?:abruptly|here)|stops|breaks off|gives no|(?:doesn['’]t|does not) (?:say|tell|mention|give|specify))\b"#,
        #"\bhow (?:the|this|your) (?:text|sentence|message) (?:goes on|continues|should go on|should continue)\b"#,
        #"\b(?:can['’]?t|cannot|couldn['’]?t|unable to|no way to) (?:tell|know|say|see|determine|infer|work out|find out)\b[^.!?]{0,60}\bfrom (?:the|this|your|what is) (?:given )?(?:text|context|conversation|chat|written)\b"#,
        #"\bI (?:won['’]t|can['’]?t|cannot|shouldn['’]t|should not|will not) (?:guess|complete it|continue this|invent|make (?:it|one|that) up|predict)\b"#,
        #"\bthe (?:caret|cursor) is\b|\b(?:before|after|behind|at) the (?:caret|cursor)\b"#,
        #"\bI(?:['’](?:ll|m)| will| should| am)? return(?:ing)? (?:nothing|an? empty|empty)\b|\bnothing (?:to continue|follows)\b"#,
        #"\bonly the user\b|\b(?:the )?user['’]s (?:sentence|text|message|draft)\b|\bthe user (?:is about to|would have to|has to|needs to)\b"#,
        #"\b(?:inferred|guessed|known|determined|deduced|missing) from the (?:\w+ )?(?:text|context|conversation|draft|fragment)\b"#,
        #"\b(?:nothing|no \w+) (?:is )?(?:mentioned |given )?in the (?:text|context|conversation|draft)\b|\bnext token\b"#,
    ]

    private static let chinese = [
        "(?<!继)续写|(?<!繼)續寫|补全|補全|(?:接着|接著|往下|继续|繼續)写(?:这|這)|接下去(?:写|寫|的)",
        "用户(?:似乎|可能|想|正在|在写|要|的意思|没)|用戶(?:似乎|可能|想|正在|在寫|要|的意思|沒)|使用者(?:似乎|可能|想|正在|要)",
        "用户(?:正要|正打算|正准备|接下来|的句子|自己才?知道)|用戶(?:正要|正打算|正準備|接下來|的句子|自己才?知道)|(?:只有|需要)(?:用户|用戶|使用者)",
        "作为(?:一个|一名|一款)? ?(?:AI|(?:大型?)?语言模型)|作為(?:一個|一名|一款)? ?(?:AI|(?:大型?)?語言模型)",
        "光标(?:位于|停在|处于)|游標(?:位於|停在|處於)|返回空(?:白|内容|內容)?[。]?$|可能的(?:接续|接續|续文|續文)",
        "(?:无法|不能|没法|無法|沒法)从[^。！？]{0,12}(?:得知|看出|推断|推测|判断)|(?:無法|不能|沒法)從[^。！？]{0,12}(?:得知|看出|推斷|推測|判斷)",
        "不确定(?:接下来|后面|下面)(?:要|该|会)?(?:写|接|是)|不確定(?:接下來|後面|下面)(?:要|該|會)?(?:寫|接|是)|(?:凭空|憑空)(?:推测|推測|猜)",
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
