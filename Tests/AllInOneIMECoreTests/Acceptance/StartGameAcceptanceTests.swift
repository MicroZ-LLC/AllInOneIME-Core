import Foundation
import Testing
import AllInOneIMECore

struct StartGameAcceptanceTests {
    typealias Level = StartGame.Level
    typealias Way = StartGame.Way

    static let address = "221B Baker Street, London"
    static let sentence = "i want know if you is free tomorrow"
    static let better = "I'd like to know if you're free tomorrow."

    static func game(typesPinyin: Bool = true) -> StartGame {
        StartGame(address: address, sentence: sentence, typesPinyin: typesPinyin)
    }

    static func game(at level: Level) -> StartGame {
        var game = Self.game(typesPinyin: level != .emoji)
        if level == .improve { game.aiIsReady() }
        for _ in game.levels where game.level != level { game.skip() }
        return game
    }

    static func rightText(_ level: Level) -> String {
        switch level {
        case .sum: StartGame.sumAnswer
        case .clipboard: address
        case .chinese: "下午三点"
        case .emoji: StartGame.emoji
        case .improve: better
        }
    }

    static func rightWay(_ level: Level) -> Way {
        switch level {
        case .sum, .emoji: .magicKey
        case .clipboard: .clipboardHistory
        case .chinese: .selection
        case .improve: .answer
        }
    }

    static func everyWay() -> [Way] { [.typed, .magicKey, .clipboardHistory, .selection, .answer] }

    @Test func theConstantsAreThoseOfTheLevels() {
        #expect(StartGame.sum == "486/3")
        #expect(StartGame.sumAnswer == "162")
        #expect(StartGame.letters == "xiawusandian")
        #expect(StartGame.emojiName == "party")
        #expect(StartGame.emoji == "🎉")
    }

    @Test func aPinyinTyperGetsSumClipboardAndChinese() {
        let game = Self.game(typesPinyin: true)
        #expect(game.levels == [.sum, .clipboard, .chinese])
    }

    @Test func anyoneElseGetsSumClipboardAndEmoji() {
        let game = Self.game(typesPinyin: false)
        #expect(game.levels == [.sum, .clipboard, .emoji])
    }

    @Test func theGameBeginsOnTheFirstLevelWithNothingPassed() {
        let game = Self.game()
        #expect(game.level == .sum)
        #expect(game.number == 1)
        #expect(game.passed.isEmpty)
        #expect(!game.levelPassed)
    }

    @Test func everyLevelIsPassedByTheRightTextInTheRightWay() {
        for level in Level.allCases {
            var game = Self.game(at: level)
            #expect(game.level == level)
            let said = game.put(Self.rightText(level), by: Self.rightWay(level))
            #expect(said == .passed, "\(level)")
            #expect(game.levelPassed, "\(level)")
            #expect(game.passed == [level], "\(level)")
            #expect(game.level == level, "\(level)")
        }
    }

    @Test func spacesAndNewlinesAroundTheTextDoNotMatter() {
        for level in Level.allCases {
            var game = Self.game(at: level)
            let said = game.put(" \n" + Self.rightText(level) + " \n", by: Self.rightWay(level))
            #expect(said == .passed, "\(level)")
        }
    }

    @Test func traditionalChineseAndMixedTextPassTheChineseLevel() {
        for text in ["下午三點", "下午3点", "會", "meeting 下午"] {
            var game = Self.game(at: .chinese)
            let said = game.put(text, by: .selection)
            #expect(said == .passed, "\(text)")
        }
    }

    @Test func theRightTextInAnotherWayIsToldAndDoesNotPass() {
        for level in Level.allCases where level != .improve {
            for way in Self.everyWay() where way != Self.rightWay(level) {
                var game = Self.game(at: level)
                let said = game.put(Self.rightText(level), by: way)
                #expect(said == .anotherWay, "\(level) \(way)")
                #expect(!game.levelPassed, "\(level) \(way)")
                #expect(game.passed.isEmpty, "\(level) \(way)")
            }
        }
    }

    @Test func improvingByAnotherFeatureIsAnotherWay() {
        var game = Self.game(at: .improve)
        let said = game.put(Self.better, by: .magicKey)
        #expect(said == .anotherWay)
        #expect(!game.levelPassed)
    }

    @Test func improvingByHandSaysNothing() {
        var game = Self.game(at: .improve)
        let said = game.put(Self.better, by: .typed)
        #expect(said == .nothing)
        #expect(!game.levelPassed)
    }

    @Test func anotherTextPutInByAFeatureIsTold() {
        let tries: [(level: Level, text: String, way: Way)] = [
            (.sum, "243", .magicKey), (.sum, "243", .clipboardHistory),
            (.clipboard, "something copied earlier", .clipboardHistory), (.clipboard, "162", .magicKey),
            (.chinese, "Xia Wu San Dian", .selection), (.emoji, "🎂", .magicKey)
        ]
        for attempt in tries {
            var game = Self.game(at: attempt.level)
            let said = game.put(attempt.text, by: attempt.way)
            #expect(said == .anotherText, "\(attempt)")
            #expect(!game.levelPassed, "\(attempt)")
        }
    }

    @Test func anotherTextTypedByHandSaysNothing() {
        for level in Level.allCases {
            var game = Self.game(at: level)
            let said = game.put("16", by: .typed)
            #expect(said == .nothing, "\(level)")
            #expect(!game.levelPassed, "\(level)")
        }
    }

    @Test func anEmptyFieldOrTheStartTextSaysNothingWhateverTheWay() {
        for level in Level.allCases {
            for way in Self.everyWay() {
                var game = Self.game(at: level)
                for text in ["", " \n", game.startText] {
                    let said = game.put(text, by: way)
                    #expect(said == .nothing, "\(level) \(way) \(text)")
                }
                #expect(!game.levelPassed, "\(level) \(way)")
            }
        }
    }

    @Test func aPassStaysWhateverComesAfterIt() {
        for level in Level.allCases {
            var game = Self.game(at: level)
            _ = game.put(Self.rightText(level), by: Self.rightWay(level))
            for way in Self.everyWay() {
                for text in ["", "243", Self.rightText(level)] {
                    let said = game.put(text, by: way)
                    #expect(said == .nothing, "\(level) \(way) \(text)")
                }
            }
            #expect(game.levelPassed, "\(level)")
            #expect(game.passed == [level], "\(level)")
        }
    }

    @Test func aWrongTryCostsNothing() {
        for level in Level.allCases {
            var game = Self.game(at: level)
            for way in Self.everyWay() where way != Self.rightWay(level) {
                _ = game.put("243", by: way)
                _ = game.put(Self.rightText(level), by: way)
            }
            _ = game.put("", by: Self.rightWay(level))
            #expect(!game.levelPassed, "\(level)")
            let said = game.put(Self.rightText(level), by: Self.rightWay(level))
            #expect(said == .passed, "\(level)")
        }
    }

    @Test func aWrongTextInTheRightWayCostsNothing() {
        var game = Self.game()
        let wrong = game.put("243", by: .magicKey)
        let right = game.put("162", by: .magicKey)
        #expect(wrong == .anotherText)
        #expect(right == .passed)
    }
}

struct StartGameProgressAcceptanceTests {
    typealias Games = StartGameAcceptanceTests

    static func pass(_ game: inout StartGame) throws {
        let level = try #require(game.level)
        let said = game.put(Games.rightText(level), by: Games.rightWay(level))
        #expect(said == .passed)
    }

    @Test func nextGoesOnOnlyAfterAPass() throws {
        var game = Games.game()
        game.next()
        #expect(game.level == .sum)
        _ = game.put("162", by: .typed)
        game.next()
        #expect(game.level == .sum)
        try Self.pass(&game)
        game.next()
        #expect(game.level == .clipboard)
        #expect(game.number == 2)
        #expect(!game.levelPassed)
        #expect(game.passed == [.sum])
        game.next()
        #expect(game.level == .clipboard)
    }

    @Test func passingEveryLevelEndsTheGame() throws {
        for typesPinyin in [true, false] {
            var game = Games.game(typesPinyin: typesPinyin)
            for (index, level) in game.levels.enumerated() {
                #expect(game.level == level)
                #expect(game.number == index + 1)
                try Self.pass(&game)
                game.next()
            }
            #expect(game.level == nil)
            #expect(game.passed == Set(game.levels))
        }
    }

    @Test func skipGoesOnAndDoesNotCountAsPassed() throws {
        var game = Games.game()
        game.skip()
        #expect(game.level == .clipboard)
        #expect(game.number == 2)
        #expect(game.passed.isEmpty)
        #expect(!game.levelPassed)
        try Self.pass(&game)
        game.next()
        game.skip()
        #expect(game.level == nil)
        #expect(game.passed == [.clipboard])
    }

    @Test func skipAllEndsTheGameAndKeepsWhatWasPassed() throws {
        var game = Games.game()
        try Self.pass(&game)
        game.next()
        game.skipAll()
        #expect(game.level == nil)
        #expect(game.passed == [.sum])
    }

    @Test func nothingDoesHarmOnceItIsOver() {
        var game = Games.game()
        game.skipAll()
        for _ in 0..<5 {
            game.next()
            game.skip()
            game.skipAll()
        }
        for way in Games.everyWay() {
            let said = game.put("162", by: way)
            #expect(said == .nothing, "\(way)")
        }
        #expect(game.level == nil)
        #expect(game.passed.isEmpty)
        #expect(game.startText.isEmpty)
        #expect((1...game.levels.count).contains(game.number))
    }

    @Test func theThirdLevelSwapsWhileThePlayerIsOnTheFirstTwo() {
        for skipped in 0...1 {
            for typesPinyin in [true, false] {
                var game = Games.game(typesPinyin: !typesPinyin)
                for _ in 0..<skipped { game.skip() }
                let level = game.level
                game.typesPinyin(typesPinyin)
                #expect(game.levels == [.sum, .clipboard, typesPinyin ? .chinese : .emoji])
                #expect(game.level == level)
                #expect(game.number == skipped + 1)
            }
        }
    }

    @Test func theThirdLevelStaysOnceItHasBegun() {
        for typesPinyin in [true, false] {
            let third: StartGame.Level = typesPinyin ? .chinese : .emoji
            var game = Games.game(typesPinyin: typesPinyin)
            game.skip()
            game.skip()
            game.typesPinyin(!typesPinyin)
            #expect(game.level == third)
            #expect(game.levels == [.sum, .clipboard, third])
            game.skip()
            game.typesPinyin(!typesPinyin)
            #expect(game.level == nil)
            #expect(game.levels == [.sum, .clipboard, third])
        }
    }

    @Test func swappingTheThirdLevelKeepsImproveLast() {
        var game = Games.game(typesPinyin: false)
        game.aiIsReady()
        game.typesPinyin(true)
        #expect(game.levels == [.sum, .clipboard, .chinese, .improve])
    }

    @Test func aiAddsImproveAsTheLastLevelOnce() {
        var game = Games.game()
        game.aiIsReady()
        game.aiIsReady()
        #expect(game.levels == [.sum, .clipboard, .chinese, .improve])
        #expect(game.level == .sum)
        #expect(game.number == 1)
    }

    @Test func aiReadyAfterTheThreeGoesOnWithImprove() throws {
        var game = Games.game()
        for _ in 0..<3 {
            try Self.pass(&game)
            game.next()
        }
        #expect(game.level == nil)
        game.aiIsReady()
        #expect(game.level == .improve)
        #expect(game.number == 4)
        #expect(game.startText == Games.sentence)
        #expect(!game.levelPassed)
        try Self.pass(&game)
        game.next()
        game.aiIsReady()
        #expect(game.level == nil)
        #expect(game.levels == [.sum, .clipboard, .chinese, .improve])
        #expect(game.passed == [.sum, .clipboard, .chinese, .improve])
    }

    @Test func eachLevelBeginsWithItsOwnText() {
        #expect(Games.game(at: .sum).startText.isEmpty)
        #expect(Games.game(at: .clipboard).startText.isEmpty)
        #expect(Games.game(at: .chinese).startText == "xiawusandian")
        #expect(Games.game(at: .emoji).startText.isEmpty)
        #expect(Games.game(at: .improve).startText == Games.sentence)
    }
}

struct StartGameKeysAcceptanceTests {
    typealias Games = StartGameAcceptanceTests
    typealias Level = StartGame.Level

    @Test func eachLevelShowsItsKeys() {
        #expect(Level.sum.keys == [.magicKey, .text("486/3"), .enter])
        #expect(Level.clipboard.keys == [.history, .down, .enter])
        #expect(Level.chinese.keys == [.selectAll, .magicKey, .enter])
        #expect(Level.emoji.keys == [.magicKey, .text("party"), .enter])
        #expect(Level.improve.keys == [.selectAll, .magicKey, .text("improve"), .enter, .text("1")])
    }

    @Test func eachLevelNamesItsWay() {
        for level in Level.allCases {
            #expect(level.way == Games.rightWay(level), "\(level)")
        }
    }

    @Test func theFirstKeyIsLitBeforeAnythingBegan() {
        for level in Level.allCases {
            #expect(Games.game(at: level).nextKey(after: "", by: .typed) == 0, "\(level)")
        }
    }

    @Test func theWordIsLitUntilItIsWholeThenReturn() {
        for (level, word) in [(Level.sum, "486/3"), (Level.emoji, "party")] {
            let game = Games.game(at: level)
            for length in 0..<word.count {
                let draft = String(word.prefix(length))
                #expect(game.nextKey(after: draft, by: .magicKey) == 1, "\(draft)")
            }
            #expect(game.nextKey(after: word, by: .magicKey) == 2, "\(word)")
        }
    }

    @Test func anOpenListLightsTheKeyThatComesNext() {
        #expect(Games.game(at: .clipboard).nextKey(after: "", by: .clipboardHistory) == 1)
        #expect(Games.game(at: .chinese).nextKey(after: "", by: .selection) == 2)
    }

    @Test func improveLightsItsWordThenReturnThenTheAnswersKey() {
        let game = Games.game(at: .improve)
        for draft in ["", "i", "improv"] {
            #expect(game.nextKey(after: draft, by: .selection) == 2, "\(draft)")
        }
        #expect(game.nextKey(after: "improve", by: .selection) == 3)
        #expect(game.nextKey(after: "", by: .answer) == 4)
    }

    @Test func noKeyIsLitOnceTheLevelIsPassedOrTheGameIsOver() {
        for level in Level.allCases {
            var game = Games.game(at: level)
            _ = game.put(Games.rightText(level), by: Games.rightWay(level))
            for way in Games.everyWay() {
                #expect(game.nextKey(after: "", by: way) == nil, "\(level) \(way)")
            }
            game.skipAll()
            for way in Games.everyWay() {
                #expect(game.nextKey(after: "", by: way) == nil, "\(level) \(way)")
            }
        }
    }

    @Test func theLitKeyIsAlwaysOneOfTheLevelsKeys() throws {
        for level in Level.allCases {
            let game = Games.game(at: level)
            for way in Games.everyWay() {
                for draft in ["", "4", "486/3", "486/34", "party", "improve", "something else"] {
                    let index = try #require(game.nextKey(after: draft, by: way), "\(level) \(way) \(draft)")
                    #expect(level.keys.indices.contains(index), "\(level) \(way) \(draft)")
                }
            }
        }
    }
}

struct StartGameTrialAcceptanceTests {
    @Test func theGameIsOffAtFirst() {
        #expect(Trial.allCases.contains(.startGame))
        #expect(!Config.default.tries(.startGame))
        #expect(!Config.fresh.tries(.startGame))
    }

    @Test func theGameTurnsOnAndOffAlone() {
        var config = Config.default
        config.setTrial(.startGame, on: true)
        #expect(config.tries(.startGame))
        for trial in Trial.allCases where trial != .startGame {
            #expect(!config.tries(trial), "\(trial)")
            config.setTrial(trial, on: true)
        }
        config.setTrial(.startGame, on: false)
        #expect(!config.tries(.startGame))
        for trial in Trial.allCases where trial != .startGame {
            #expect(config.tries(trial), "\(trial)")
        }
    }
}
