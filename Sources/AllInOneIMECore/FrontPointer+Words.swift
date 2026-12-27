import Foundation

extension FrontPointer {
    enum Tongue: Sendable { case english, chinese, japanese, korean, german, spanish, french, portuguese }

    struct Demonstrative: Sendable {
        let phrase: Phrase
        let pronoun: Bool
        let far: Bool
        let tongue: Tongue
    }

    static let documentPlaces: [Phrase] = phrases([
        "the above", "what he said", "what she said", "what they said", "what he wrote", "what she wrote", "what they wrote",
        "上述", "上文", "他说的", "她说的", "他们说的", "对方说的", "他发的", "她发的", "他们发的", "对方发的", "他写的", "她写的",
        "他们写的", "对方写的", "他說的", "她說的", "他們說的", "對方說的", "他發的", "她發的", "他們發的", "對方發的", "他寫的",
        "她寫的", "他們寫的", "對方寫的",
        "上記", "위 내용", "obige", "obigen", "obiges", "obigem", "obiger", "lo de arriba", "ci-dessus",
    ])

    static let locationWords: [Phrase] = phrases([
        "above", "上面", "上边", "上邊", "以上", "上の", "相手の", "위의", "위에", "oben", "das hier", "arriba", "au-dessus",
        "acima",
    ])

    static let whatIsThis: [Phrase] = phrases(["这是什么", "這是什麼"])

    static let allPlaces: [Phrase] = (documentPlaces + locationWords)
        .sorted { ($0.units.count, $0.units.joined().count) > ($1.units.count, $1.units.joined().count) }

    static let requestVerbs: [Phrase] = phrases([
        "总结", "概括", "翻译", "回复", "解释", "看看", "分析", "總結", "翻譯", "回覆", "解釋",
        "summarize", "summarise", "translate", "explain", "reply to", "answer", "answer to", "respond to",
        "要約", "翻訳", "説明", "返信", "요약", "번역", "설명", "답장", "resume", "traduce", "explica", "résume", "traduis",
        "explique", "übersetze", "erkläre", "fasse", "fass", "resuma", "traduza",
    ])
    static let firstVerbs: [Phrase] = phrases(["回"])
    static let workVerbs: [Phrase] = phrases([
        "check", "review", "fix", "rewrite", "proofread", "read", "检查", "檢查", "看看", "改", "读", "讀",
        "修改", "更改", "处理", "處理", "润色", "潤色", "查看", "阅读", "閱讀", "解读", "解讀",
    ])
    static let askingVerbs: [Phrase] = longestFirst(requestVerbs + workVerbs)
    static let softeners: [Phrase] = phrases(["一下", "下"])
    static let look = Phrase("看")
    static let softenedVerbs: [Phrase] = longestFirst(askingVerbs + firstVerbs + [look])
    static let helpers: [Phrase] = phrases([
        "帮我", "给我", "帮忙", "麻烦", "你", "能", "可以", "请", "帮我们", "幫我", "給我", "幫忙", "麻煩", "請", "幫我們",
    ])
    static let subjects: [Phrase] = phrases([
        "我", "我们", "咱们", "他", "她", "他们", "她们", "我們", "咱們", "他們", "她們", "帮你", "给你", "幫你", "給你",
    ])
    static let forWhom: Set<String> = ["帮", "幫", "给", "給", "替", "为", "為", "跟", "向"]
    static let beforeTheVerb: [Phrase] = longestFirst(phrases(["来", "來", "先", "再", "也", "去", "在", "正在", "一起"]) + helpers)
    static let locationFollowers: [Phrase] = phrases(["的", "说的", "說的", "写的", "寫的", "这", "這", "内容", "內容", ",", "，", "、"])
    static let nounLinks: [Phrase] = phrases(["的", "の", "의"])
    static let amounts: Set<String> = [
        "个", "個", "天", "月", "年", "时", "時", "岁", "歲", "%", "％", "周", "週", "次", "人",
        "元", "块", "塊", "分", "秒", "米", "斤", "度", "倍", "名", "位", "件", "本", "页", "頁",
    ]
    static let frontMeasures: Set<String> = ["条", "條", "个", "個", "段", "封", "句", "行", "篇", "则", "則"]
    static let keptBeforeDe: [Phrase] = phrases(["说的", "說的", "发的", "發的", "写的", "寫的"])
    static let separators: Set<String> = [",", "，", "、", ";", "；"]

    static let demonstratives: [Demonstrative] = {
        func list(_ words: [String], _ tongue: Tongue, pronoun: Bool = true, far: Bool = false) -> [Demonstrative] {
            phrases(words).map { Demonstrative(phrase: $0, pronoun: pronoun, far: far, tongue: tongue) }
        }
        let chinese =
            ["个", "些", "条", "段", "篇", "封", "页", "张", "句", "则"].map { "这" + $0 }
            + ["個", "些", "條", "段", "篇", "封", "頁", "張", "句", "則"].map { "這" + $0 }
        let all =
            list(["this", "these"], .english) + list(["that"], .english, far: true) + list(chinese, .chinese)
            + list(["これ"], .japanese) + list(["それ"], .japanese, far: true) + list(["この", "その"], .japanese, pronoun: false)
            + list(["이거", "이것", "이건", "이걸", "이게"], .korean) + list(["그거", "그것", "그건"], .korean, far: true)
            + list(["이"], .korean, pronoun: false)
            + list(["dies", "dieses", "diese", "diesen", "diesem", "dieser"], .german) + list(["das"], .german, far: true)
            + list(["esto"], .spanish) + list(["eso"], .spanish, far: true) + list(["este", "esta"], .spanish, pronoun: false)
            + list(["ceci", "ça"], .french) + list(["cela"], .french, far: true)
            + list(["ce", "cette", "cet"], .french, pronoun: false)
            + list(["isto"], .portuguese) + list(["isso"], .portuguese, far: true)
        return all.sorted { $0.phrase.units.joined().count > $1.phrase.units.joined().count }
    }()

    static let frontNouns: [Phrase] = phrases([
        "page", "pages", "message", "messages", "email", "emails", "mail", "mails", "thread", "threads", "chat", "chats",
        "conversation", "conversations", "article", "articles", "post", "posts", "tab", "tabs", "window", "windows",
        "screen", "screens", "file", "files", "document", "documents", "pdf", "pdfs", "text", "texts",
        "消息", "邮件", "网页", "页面", "文章", "对话", "聊天", "帖子", "文件", "窗口", "内容", "文字", "文本",
        "訊息", "郵件", "網頁", "頁面", "對話", "視窗", "內容",
        "ページ", "メッセージ", "メール", "記事", "会話", "内容", "ファイル", "画面", "テキスト", "文章",
        "글", "메시지", "페이지", "내용", "대화", "파일", "화면", "텍스트",
        "seite", "seiten", "nachricht", "nachrichten", "e-mail", "e-mails", "artikel", "datei", "dateien", "texte",
        "página", "páginas", "pagina", "mensaje", "mensajes", "correo", "correos", "artículo", "artículos", "articulo",
        "conversación", "conversaciones", "conversacion", "archivo", "archivos", "texto", "textos",
        "courriel", "courriels", "fichier", "fichiers", "texte", "textes",
        "mensagem", "mensagens", "artigo", "artigos", "conversa", "conversas", "arquivo", "arquivos",
    ])

    static let exceptions: [Phrase] = phrases([
        "this morning", "this afternoon", "this evening", "this week", "this weekend", "this month", "this year",
        "this quarter", "above all", "diese woche", "diesen monat", "dieses jahr", "cette semaine", "cette année",
        "ce soir", "cette nuit",
        "这个月", "这个星期", "这个礼拜", "这个周", "这个时候", "这个季度", "这些天", "这些年", "上面试",
        "這個月", "這個星期", "這個禮拜", "這個週", "這個時候", "這個季度", "這些天", "這些年", "上面試",
        "このまま", "この前", "このごろ", "この頃", "この間", "このあいだ", "この後", "このあと", "これから", "これまで",
        "それから", "それで", "それでは", "それと", "それに", "それぞれ", "その後", "そのまま", "それとも", "それなら", "そのうち",
    ])

    static let fillers: [Phrase] = phrases(["please", "pls", "for me", "bitte", "por favor", "s'il te plaît", "s'il vous plaît"])
    static let trailing: [Phrase] = phrases(
        ["的", "吧", "呗", "唄", "呢", "吗", "嗎", "啊", "呀", "了", "一下", "下", "to me"]
            + separable)
    static let separable = ["zusammen", "durch"]

    static let chineseFrames: [Phrase] = phrases([
        "怎么", "怎样", "如何", "什么", "啥", "说的", "讲的", "写的", "对吗", "对不对",
        "怎麼", "怎樣", "什麼", "說的", "講的", "寫的", "對嗎", "對不對",
    ])
    static let meaningAsked: [Phrase] = phrases([
        "was bedeutet", "was heißt", "was heisst", "qué significa", "que significa", "qué quiere decir", "que quiere decir",
        "que quer dizer", "que veut dire", "que signifie",
    ])
    static let chineseObjectMarks: Set<String> = ["把", "将", "將"]
    static let koreanVerbs = ["요약", "번역", "정리", "설명", "답장"]
    static let koreanQuestions = ["뭐", "무슨", "어떻게"]
    static let koreanAsks: Set<String> = [
        "해", "해줘", "해줘요", "해요", "해봐", "해봐요", "해라", "해주라", "해줄래", "해줄래요", "해주세요", "해주십시오",
        "해주시겠어요", "해주실래요", "하세요", "줘", "줘요", "주라", "줄래", "줄래요", "주세요", "주십시오", "주시겠어요", "주실래요",
        "봐", "봐요", "부탁해", "부탁해요", "부탁합니다", "부탁드려요", "부탁드립니다", "좀",
    ]
    static let japaneseParticles = ["を", "って", "は", "に"]
    static let japaneseLanguages = ["英語", "日本語", "中国語", "韓国語", "フランス語", "ドイツ語", "スペイン語", "ポルトガル語"]
    static let japaneseVerbs = [
        "要約", "翻訳", "英訳", "和訳", "訳", "説明", "まとめ", "返信", "返事", "解説", "校正", "添削",
        "確認", "直", "読ん", "教え",
    ].sorted { $0.count > $1.count }
    static let japaneseEndings: Set<String> = [
        "して", "してください", "して下さい", "してくれ", "してくれる", "してほしい", "して欲しい", "て", "てください", "て下さい",
        "で", "でください", "する", "しよう", "すればいい", "ください", "下さい", "何", "なに", "何ですか", "どういう意味",
        "どういう意味ですか", "どういうこと",
    ]

    static let into: [Phrase] = phrases(["into", "to", "翻译成", "翻譯成", "翻成", "译成", "譯成", "成"])
    static let intoForms: [(into: [Phrase], languages: [Phrase])] = [
        (into, languages),
        (
            phrases(["ins"]),
            phrases([
                "englische", "deutsche", "französische", "spanische", "portugiesische", "italienische",
                "japanische", "chinesische", "koreanische", "russische",
            ])
        ),
        (
            phrases(["auf"]),
            phrases([
                "englisch", "deutsch", "französisch", "spanisch", "portugiesisch", "italienisch",
                "japanisch", "chinesisch", "koreanisch", "russisch",
            ])
        ),
        (
            phrases(["al"]),
            phrases([
                "inglés", "ingles", "español", "espanol", "francés", "frances", "alemán", "aleman",
                "japonés", "japones", "chino", "coreano", "portugués", "portugues", "italiano", "ruso",
            ])
        ),
        (
            phrases(["para o", "para"]),
            phrases([
                "inglês", "ingles", "português", "portugues", "espanhol", "francês", "frances",
                "alemão", "alemao", "japonês", "japones", "chinês", "chines", "coreano",
                "italiano", "russo",
            ])
        ),
        (
            phrases(["en"]),
            phrases([
                "anglais", "français", "francais", "espagnol", "allemand", "japonais", "chinois", "coréen",
                "coreen", "portugais", "italien", "russe",
            ])
        ),
    ]
    static let japaneseIntoVerbs = ["翻訳", "訳", ""]
    static let japaneseLanguageVerbs = ["英訳", "和訳", "中訳"]
    static let koreanLanguages = [
        "영어", "한국어", "중국어", "일본어", "프랑스어", "독일어", "스페인어", "포르투갈어", "이탈리아어",
        "러시아어", "한글", "영문",
    ]
    static let koreanIntoEndings: Set<String> = [
        "해", "해줘", "해요", "해주세요", "줘", "주세요", "바꿔", "바꿔줘",
        "바꿔주세요",
    ]
    static let styleWords: [Phrase] = phrases(
        chineseStyles + [
            "改成", "换成", "語氣", "语气", "換成",
            "formal", "formally", "shorter", "longer", "short", "polite", "politely", "casual", "concise", "simpler", "simple",
            "friendlier", "friendly", "professional", "briefly", "brief",
            "丁寧", "敬語", "短く", "簡潔", "カジュアル", "フォーマル", "やさしく", "わかりやすく",
            "정중", "공손", "짧게", "간단", "존댓말", "반말", "격식", "자연스럽게",
            "formeller", "förmlicher", "förmlich", "kürzer", "höflicher", "höflich", "einfacher", "lockerer", "freundlicher",
            "corto", "educado", "sencillo", "formel", "court", "poli", "curto", "simples",
        ] + chineseStyles.flatMap { ["更" + $0, "更加" + $0, "用" + $0, "用更" + $0] } + chineseLanguages.map { "用" + $0 }
            + styled(["more", "less", "make it more", "make it less"], englishStyles)
            + styled(["make it", "keep it"], englishStyles + ["shorter", "longer", "short", "simpler", "simple", "friendlier", "brief"])
            + styled(["más", "menos", "mais"], ["formal", "corto", "curto", "educado", "sencillo", "simples", "casual"])
            + styled(["plus", "moins"], ["formel", "court", "poli", "simple"]))
    static let chineseStyles = [
        "正式", "委婉", "简短", "简洁", "简单", "礼貌", "客气", "口语", "随意", "通俗", "专业", "地道",
        "自然", "流畅", "簡短", "簡潔", "簡單", "禮貌", "客氣", "口語", "隨意", "專業", "道地", "流暢",
    ]
    static let englishStyles = ["formal", "polite", "casual", "concise", "professional", "friendly"]

    static func styled(_ leads: [String], _ words: [String]) -> [String] {
        leads.flatMap { lead in words.map { "\(lead) \($0)" } }
    }
    static let languages: [Phrase] = phrases(
        Language.allCases.flatMap { [$0.englishName.lowercased(), $0.displayName] } + [
            "english", "chinese", "simplified chinese", "traditional chinese", "japanese", "korean", "french", "german",
            "spanish", "portuguese", "brazilian portuguese", "italian", "russian", "arabic", "hindi", "vietnamese", "thai",
            "indonesian", "dutch", "turkish", "polish",
        ] + chineseLanguages)
    static let chineseLanguages = [
        "英文", "英语", "英語", "中文", "汉语", "漢語", "简体中文", "繁体中文", "繁體中文", "简体", "繁体", "繁體", "日语", "日語",
        "日文", "韩语", "韓語", "韩文", "韓文", "法语", "法語", "法文", "德语", "德語", "德文", "西班牙语", "西班牙語", "西语",
        "葡萄牙语", "葡萄牙語", "葡语", "意大利语", "義大利語", "俄语", "俄語", "阿拉伯语", "越南语", "泰语",
    ]

    static let allLanguages: [Phrase] = intoForms.flatMap(\.languages) + phrases(japaneseLanguages + koreanLanguages)

    static func phrases(_ words: [String]) -> [Phrase] {
        var seen: Set<String> = []
        return longestFirst(words.filter { seen.insert($0).inserted }.map(Phrase.init))
    }

    static func longestFirst(_ list: [Phrase]) -> [Phrase] {
        list.sorted { ($0.units.count, $0.units.joined().count) > ($1.units.count, $1.units.joined().count) }
    }
}
