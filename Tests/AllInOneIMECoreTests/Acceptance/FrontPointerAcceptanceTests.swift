import Testing
@testable import AllInOneIMECore

@Suite
struct FrontPointerAcceptanceTests {
    typealias Cases = [(language: String, texts: [String])]

    static func expectPoints(_ cases: Cases, final: Bool = true, converts: Bool = false,
                             sourceLocation: SourceLocation = #_sourceLocation) {
        for (language, texts) in cases {
            for text in texts {
                #expect(FrontPointer.points(at: text, final: final, converts: converts),
                        "\(language): \(text.debugDescription) doesn't point", sourceLocation: sourceLocation)
            }
        }
    }

    static func expectNotPoints(_ cases: Cases, final: Bool = true, converts: Bool = false,
                                sourceLocation: SourceLocation = #_sourceLocation) {
        for (language, texts) in cases {
            for text in texts {
                #expect(!FrontPointer.points(at: text, final: final, converts: converts),
                        "\(language): \(text.debugDescription) points", sourceLocation: sourceLocation)
            }
        }
    }

    static let pointing: Cases = [
        ("spec", ["这个", "上面", "他说的", "this", "above", "this page", "这个怎么回", "总结这个", "这个怎么回，委婉一点",
                  "summarize this", "what does this page say about revenue", "这封邮件"]),
        ("en", ["Summarize these", "How should I reply to this?", "Explain this.", "what does this mean",
                "what does this page say", "translate the above", "reply to that message", "summarize that page",
                "is what he said true"]),
        ("zh-Hans", ["上面说的是什么意思", "他说的对吗", "总结他说的", "翻译这段", "这是什么", "回复这封邮件"]),
        ("zh-Hant", ["總結這個", "這個怎麼回", "上面說的是什麼意思", "總結他說的", "翻譯這段", "回覆這封郵件"]),
        ("ja", ["これ", "これを要約して", "この内容を翻訳して", "上記を要約して", "これにどう返信する？", "このメールに返信して"]),
        ("ko", ["이거", "이거 요약해줘", "이것을 번역해 주세요", "이 메시지에 답장해줘", "위의 내용을 요약해줘"]),
        ("de", ["Übersetze dies", "Fasse das hier zusammen", "Übersetze diese Nachricht", "Was bedeutet dieser Text?",
                "Fasse den Text oben zusammen"]),
        ("es", ["Resume esto", "Traduce este mensaje", "¿Qué significa eso?", "Resume lo de arriba", "Resume este texto"]),
        ("fr", ["Résume ceci", "Résume ça", "Traduis ce message", "Que veut dire cela ?", "Résume le texte ci-dessus",
                "Résume cet article"]),
        ("pt-BR", ["Resuma isto", "Traduza esta mensagem", "O que significa isso?", "Resuma o texto acima", "Resuma este texto"]),
    ]

    @Test func point09_pointsInEveryShippedLanguageAndEnglish() {
        Self.expectPoints(Self.pointing)
    }

    @Test func point09_thisAndItsLikePointAsTheLastWord() {
        Self.expectPoints([
            ("en", ["translate this", "summarize these"]), ("es", ["Traduce esto"]), ("pt-BR", ["Traduza isto"]),
            ("fr", ["Traduis ceci", "Traduis ça"]), ("de", ["Übersetze dies", "Übersetze dieses"]),
            ("zh-Hans", ["翻译这个"]), ("ja", ["翻訳して、これ"]), ("ko", ["번역해줘 이거"]),
        ])
    }

    @Test func point09_sameLettersInsideOtherWordsDoNotPoint() {
        Self.expectNotPoints([
            ("spec", ["thistle", "今天天气怎么样"]),
            ("en", ["a thistle in the garden", "the theses were long", "aboveboard deal", "what's the weather today",
                    "translate hello world"]),
            ("zh-Hans", ["帮我写一封邮件"]),
            ("ko", ["위험한 곳이야"]),
            ("de", ["Diesel ist teuer", "obendrein kam er zu spät"]),
            ("es", ["Estoy cansado", "el resto del día", "un queso y un peso"]),
            ("fr", ["une recette de cuisine", "la cassette est vieille", "une cigarette"]),
            ("pt-BR", ["já tinha visto", "uma história longa", "o compromisso"]),
        ])
    }

    @Test func point09_contentNeverPoints() {
        Self.expectNotPoints([
            ("spec", ["improve this sentence: I has a apple"]),
            ("en", ["summarize this: the meeting moved to noon", "summarize this\nthe meeting moved to noon",
                    "what does \"this\" mean", "summarize this https://example.com/a", "summarize this for bob@example.com"]),
            ("zh-Hans", ["翻译这个：你好世界", "总结这个\n会议改到中午", "这个“好”是什么意思", "总结这个 https://example.com/a",
                         "把这个发给 bob@example.com"]),
            ("ja", ["これを翻訳して：こんにちは"]),
            ("es", ["Traduce esto: buenos días"]),
            ("fr", ["Traduis ceci : bonjour"]),
            ("de", ["Übersetze dies: guten Morgen"]),
        ])
    }

    @Test func point09_bareDemonstrativeLengthLimit() throws {
        let six = "quickly and very carefully summarize this"
        let seven = "quickly but also very carefully summarize this"
        let fifteen = "你现在立刻帮我好好总结一下这个"
        let sixteen = "请你现在立刻帮我好好总结一下这个"
        try #require(six.split(separator: " ").count == 6 && seven.split(separator: " ").count == 7)
        try #require(fifteen.count == 15 && sixteen.count == 16)
        #expect(FrontPointer.points(at: six), "6 words")
        #expect(!FrontPointer.points(at: seven), "7 words")
        #expect(FrontPointer.points(at: fifteen), "15 characters")
        #expect(!FrontPointer.points(at: sixteen), "16 characters")
        Self.expectNotPoints([
            ("spec", ["what do you think about this"]),
            ("en", ["quickly but also very carefully and thoroughly summarize this"]),
            ("zh-Hans", ["我想请你现在立刻帮我好好总结一下这个"]),
        ])
    }

    @Test func point09_demonstrativeOutOfPointingPositionDoesNotPoint() {
        Self.expectNotPoints([
            ("spec", ["please improve this sentence", "I know that"]),
            ("en", ["this is a great idea", "I like this idea a lot", "this weekend we go hiking"]),
            ("zh-Hans", ["这个周末我们去哪里玩", "这个月的账单在哪里"]),
            ("zh-Hant", ["這個週末我們去哪裡玩", "這個月的帳單在哪裡"]),
            ("ja", ["これから行きます", "この前の会議はどうだった"]),
            ("ko", ["이거 정말 맛있다"]),
            ("de", ["Dies ist ein guter Plan", "Ich weiß das"]),
            ("es", ["Esto es un buen plan", "Yo sé eso"]),
            ("fr", ["Ceci est un bon plan", "Je sais cela"]),
            ("pt-BR", ["Isto é um bom plano", "Eu sei isso"]),
        ])
    }

    @Test func point09_translateAndImproveIntoALanguage() {
        Self.expectPoints([
            ("spec", ["this page into Japanese", "上面的，翻成日语"]),
            ("en", ["this into Japanese", "this into French"]),
            ("zh-Hans", ["这个翻成日语", "这个翻译成英文"]),
        ], converts: true)
        Self.expectNotPoints([("en", ["turn this into a poem"])], converts: true)
    }

    @Test func point09_aPointerThatEndsTheTextCountsAfterANonLetterOrAtTheActionKey() {
        Self.expectNotPoints([
            ("spec", ["esto", "summarize this", "estoy cansado"]),
            ("en", ["translate this"]), ("es", ["Resume esto"]), ("fr", ["Résume ceci"]),
        ], final: false)
        Self.expectPoints([
            ("en", ["How should I reply to this?", "Explain this."]),
            ("es", ["¿Qué significa esto?"]),
        ], final: false)
        Self.expectPoints([("spec", ["esto", "summarize this"]), ("en", ["translate this"]), ("es", ["Resume esto"])])
        Self.expectPoints([("zh-Hans", ["总结这个", "这个怎么回"]), ("ja", ["これを要約して"])], final: false)
    }

    @Test func revision4_frontNounOrPlacePointerTwelveWordsThirtyCharacters() throws {
        let words: [(text: String, count: Int, points: Bool)] = [
            ("what does this page say about revenue", 7, true),
            ("what do you think i should say about this page", 10, true),
            ("tell me in a few words what this page says about revenue", 12, true),
            ("tell me in a few short words what this page says about revenue", 13, false),
            ("now sum up in a few words what the message above says", 12, true),
            ("now sum up in a few short words what the message above says", 13, false),
        ]
        let characters: [(text: String, count: Int, points: Bool)] = [
            ("我想知道你觉得我明天早上应该怎么回复这封邮件", 22, true),
            ("我想知道你觉得我明天早上见到老板之前应该怎么认真回复这封邮件", 30, true),
            ("我想知道你觉得我明天早上见到老板之前应该怎么认真地回复这封邮件", 31, false),
            ("你再看看上面写的东西到底是什么意思我觉得我们明天应该好好讨论", 30, true),
            ("你仔细看看上面写的东西到底是什么意思我觉得我们明天应该好好讨论", 31, false),
        ]
        for (text, count, points) in words {
            try #require(text.split(separator: " ").count == count, "premise: \(text)")
            #expect(FrontPointer.points(at: text) == points, "\(count) words: \(text.debugDescription)")
        }
        for (text, count, points) in characters {
            try #require(text.count == count, "premise: \(text)")
            #expect(FrontPointer.points(at: text) == points, "\(count) characters: \(text.debugDescription)")
        }
    }

    @Test func revision4_theFrontNounRaisesTheLimitOfTheSameRequest() {
        #expect(!FrontPointer.points(at: "what do you think i should say about this"))
        #expect(FrontPointer.points(at: "what do you think i should say about this page"))
        #expect(!FrontPointer.points(at: "我想知道你觉得我明天早上应该怎么回复这个"))
        #expect(FrontPointer.points(at: "我想知道你觉得我明天早上应该怎么回复这封邮件"))
    }

    @Test func revision5_translateAndImprovePointOnlyByTheConvertsRule() {
        Self.expectPoints([
            ("spec", ["这个", "this page into Japanese", "上面的，翻成日语", "把这个翻成日语"]),
            ("zh-Hans", ["上面的", "将这个翻成英文", "把这个译成日语", "这个，正式一点", "把上面的翻成英文", "他说的",
                         "把他说的翻成日语"]),
            ("zh-Hant", ["這個", "把這個翻成日語"]),
            ("en", ["this", "this page", "this into Japanese", "this to Japanese", "this, more formal"]),
        ], converts: true)
        Self.expectNotPoints([
            ("spec", ["这个怎么卖", "我很喜欢这个", "I love this", "This page is under construction", "what does this mean",
                      "这是什么"]),
            ("zh-Hans", ["这个是什么意思", "我觉得这个不错", "这个怎么回"]),
            ("en", ["summarize this", "turn this into a poem", "how much is this"]),
        ], converts: true)
    }

    @Test func revision5_framesStillPointForOtherCommands() {
        Self.expectPoints([("spec", ["这个怎么卖", "what does this mean", "这是什么"])])
    }

    @Test func revision5_locationWordsPointWhereTheyStandForWhatIsAbove() {
        Self.expectPoints([
            ("spec", ["总结上面", "summarize the message above"]),
            ("zh-Hans", ["总结以上内容", "回复上边的消息"]),
            ("ja", ["上の内容を要約して"]),
        ])
    }

    @Test func revision5_locationWordsAsAPlaceInASentenceDoNotPoint() {
        let cases: Cases = [
            ("spec", ["书在桌子上面", "the temperature is above 30 degrees", "需要三个月以上"]),
            ("zh-Hans", ["钥匙在抽屉上面", "温度在30度以上", "我要三个以上", "等了两个小时以上"]),
            ("en", ["the cat sleeps above the door"]),
            ("ja", ["机の上のペンを取って"]),
            ("ko", ["책상 위에 펜이 있어"]),
            ("de", ["Die Katze schläft oben auf dem Schrank", "Das hier ist mein Haus"]),
            ("es", ["El gato duerme arriba del armario"]),
            ("fr", ["Le chat dort au-dessus de la porte"]),
            ("pt-BR", ["O gato dorme acima da porta"]),
        ]
        Self.expectNotPoints(cases)
        Self.expectNotPoints(cases, converts: true)
    }

    @Test func revision5_documentOnlyPlacesPointAnywhere() {
        Self.expectPoints([
            ("zh-Hans", ["上述方案不可行", "上文提到的方案不行"]),
            ("en", ["the above makes no sense"]),
            ("ja", ["上記の件は了解です"]),
            ("fr", ["Tout le texte ci-dessus est faux"]),
        ])
    }

    @Test func revision5_heSaidAndItsKinPointWhereverTheyStand() {
        let cases: Cases = [
            ("spec", ["他说的", "总结他说的"]),
            ("zh-Hans", ["她发的", "他们写的", "对方说的", "翻译她发的", "总结一下他们说的吧", "他说的我不太同意",
                         "我觉得对方写的有道理", "她发的是什么意思"]),
            ("zh-Hant", ["他說的", "總結對方發的", "她寫的對嗎", "他們說的是什麼意思"]),
        ]
        Self.expectPoints(cases)
        Self.expectPoints(cases, final: false)
        Self.expectPoints([("zh-Hans", ["他说的", "对方发的", "把她说的翻成英文"]), ("zh-Hant", ["對方說的"])], converts: true)
    }

    @Test func revision5_koreanOneSyllableFrontNounsMatchWholeOrBeforeAParticle() {
        Self.expectPoints([("ko", ["이 글 요약해줘", "이 글을 요약해줘"])])
        Self.expectNotPoints([("ko", ["이 글씨체 정말 예쁘다", "이 글로벌 기업에 지원했어"])])
    }

    @Test func point25_aBareDemonstrativePointsAloneAfterARequestVerbOrInAFrame() {
        Self.expectPoints([
            ("spec", ["总结一下这个", "explain this to me", "what is this", "what's this", "这是什么", "this", "这个"]),
            ("en", ["check this", "review this", "fix this", "rewrite this", "proofread this", "read this", "read me this"]),
            ("zh-Hans", ["检查这个", "看看这个", "改一下这个", "读一下这个", "翻译一下这个"]),
        ])
        Self.expectNotPoints([
            ("spec", ["I love this", "我很喜欢这个", "I need this", "what do you think about this"]),
            ("en", ["I want this", "we all agree on this"]),
            ("zh-Hans", ["我想要这个", "我们都同意这个"]),
            ("es", ["Me encanta esto"]),
            ("pt-BR", ["Eu adoro isto"]),
        ])
    }

    @Test func point26_afterTheSeparatorOnlyAnInstructionCounts() {
        Self.expectPoints([
            ("spec", ["这个，正式一点"]),
            ("zh-Hans", ["这个，翻成日语"]),
            ("en", ["this, more formal"]),
        ], converts: true)
        Self.expectNotPoints([
            ("spec", ["这个，我觉得不行"]),
            ("zh-Hans", ["这个，他明天来"]),
            ("en", ["this, I disagree"]),
        ], converts: true)
    }
}
