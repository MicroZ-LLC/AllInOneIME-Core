import Foundation
import Testing
@testable import AllInOneIMECore
import AllInOneIMETestSupport

struct OwnerDecisions075QuestionTests {
    static let questionsBefore = [
        "红烧肉怎么做", "你吃饭了吗", "how do I undo a commit", "pizza or pasta?", "Is it done", "多少钱",
    ]

    static let questionsNamed = [
        "what's the capital of Peru", "how's it going", "who's coming tonight", "where’s the station",
        "Did you see my email", "was it fun", "were they there", "will it rain tomorrow", "would you mind",
        "whose bag is this", "isn't it ready", "don't you like it",
        "几点开会", "你要几个", "星期几", "这是什么", "哪个好", "你在哪里", "为什么不行", "怎么了", "你呢", "一共多少",
    ]

    static let questionMarks = [
        "ok?", "好？", "really?", "thank you for the gift?", "过几天再说？", "what a lovely day?", "没什么?", "明天下午3点开会？",
    ]

    static let both = ["没什么事吗"]

    static let statementsBefore = ["这家店的菜很好吃", "thank you for the gift", "show me how", "明天下午3点开会"]

    static let statementsNamed = [
        "过几天再说", "我几乎忘了", "没什么", "哪怕下雨也去", "没什么大不了的", "我什么都不想吃", "什么也没说", "怎么都行",
        "他不怎么喝酒", "好几个人来了", "这几天很忙", "十几个", "多少有点累", "或多或少", "哪里哪里", "what a lovely day",
    ]

    @Test func questionsAsBeforeStayQuestions() {
        for text in Self.questionsBefore {
            #expect(OneAt.isQuestion(text), "\(text)")
        }
    }

    @Test func questionWordsUsedAsQuestionsAreQuestions() {
        for text in Self.questionsNamed {
            #expect(OneAt.isQuestion(text), "\(text)")
        }
    }

    @Test func aQuestionMarkAtTheEndIsAlwaysAQuestion() {
        for text in Self.questionMarks {
            #expect(OneAt.isQuestion(text), "\(text)")
        }
    }

    @Test func anIndefiniteWordWithARealQuestionWordIsAQuestion() {
        for text in Self.both {
            #expect(OneAt.isQuestion(text), "\(text)")
        }
    }

    @Test func statementsAsBeforeStayStatements() {
        for text in Self.statementsBefore {
            #expect(!OneAt.isQuestion(text), "\(text)")
        }
    }

    @Test func questionWordsUsedIndefinitelyAreNoQuestion() {
        for text in Self.statementsNamed {
            #expect(!OneAt.isQuestion(text), "\(text)")
        }
    }
}
