import Foundation
import Testing
@testable import AllInOneIMECore

struct PromiseReminder079OrdinaryEnglishAcceptanceTests {
    static let questions = [
        "Will I see you tomorrow?", "Should I send it tomorrow?", "I'll send it tomorrow?",
        "Can I call you at 5pm?", "Do you want me to send it on Friday?", "I'll see you Friday, right?",
    ]

    static let negations = [
        "I won't send it tomorrow", "I will not be sending it on Friday", "I can't send it tomorrow",
        "I cannot call you tonight", "I'm not going to finish it next week", "I don't think I'll send it tomorrow",
        "I’ll never send it tomorrow", "I won’t reply tonight",
    ]

    static let otherPeople = [
        "You'll send it tomorrow", "He will send the report on Friday", "She'll call tonight",
        "They are going to email us next week", "Please send it tomorrow", "Send me the file on Monday",
        "Let's meet tomorrow", "Can you reply tonight", "Bob will pay the invoice next Tuesday",
        "We need it tomorrow", "Remember to call mom tonight", "The package will arrive on Friday",
    ]

    static let reported = [
        "He said I'll send it tomorrow", "She told me \"I'll call you tonight\"", "\"I'll pay on Friday\"",
        "The email says I will reply tomorrow", "My boss thinks I'll finish it next week",
        "They asked whether I will join tomorrow",
    ]

    static let past = [
        "I sent it yesterday", "I called him last Friday", "I was going to send it yesterday",
        "I have already booked the room for tomorrow", "I did the slides yesterday", "I'll admit I forgot yesterday",
        "I will have you know I sent it yesterday", "I sent the invite for next Tuesday",
    ]

    static let conditions = [
        "If I finish early I'll send it tomorrow", "I'll send it tomorrow if I can",
        "If it rains tomorrow I will stay home", "Unless the build fails, I'll ship it on Friday",
        "I'll call you tonight if you want",
    ]

    static let states = [
        "I'll be out tomorrow", "I will be in Shanghai next week", "I'm free tomorrow", "I'll be busy on Friday",
        "I am on leave next week", "I will be 30 tomorrow", "I'll be home tonight", "I have a meeting at 5pm",
        "My birthday is tomorrow", "I'm going to Paris next week", "I will be available on Monday",
    ]

    static let timeWithoutADeed = [
        "tomorrow at 3pm", "I'll tomorrow", "See the chart for Monday", "Friday was long", "The weather tomorrow",
        "Happy Friday",
    ]

    static let withoutATime = [
        "I'll send it", "I'll send it later", "I will get back to you soon", "Let me check", "Will do",
        "I'm going to fix it in a moment", "I'll do it right away", "I'll be there", "Thanks, sounds good",
        "I will look into it when I can",
    ]

    static let notProse = [
        "https://example.com/i-will-send-it-tomorrow", "curl http://host/send?when=tomorrow",
        "// I'll fix this tomorrow", "print(\"I'll send it tomorrow\")", "let tomorrow = Date()",
        "SELECT * FROM jobs WHERE day = 'tomorrow'", "git commit -m \"I will finish this tomorrow\"",
        "if (i == today) { send(file); }",
    ]

    @Test(arguments: questions + negations)
    func aQuestionOrANegationOffersNothing(_ text: String) {
        PromiseReminder079.nothing(text)
    }

    @Test(arguments: otherPeople + reported)
    func anotherPersonsPromiseOrReportedSpeechOffersNothing(_ text: String) {
        PromiseReminder079.nothing(text)
    }

    @Test(arguments: past + conditions)
    func thePastOrAConditionOffersNothing(_ text: String) {
        PromiseReminder079.nothing(text)
    }

    @Test(arguments: states + timeWithoutADeed)
    func aStateOrATimeWithNoDeedOffersNothing(_ text: String) {
        PromiseReminder079.nothing(text)
    }

    @Test(arguments: withoutATime + notProse)
    func aDeedWithNoTimeOrCodeOffersNothing(_ text: String) {
        PromiseReminder079.nothing(text)
    }

    @Test(arguments: questions + negations + conditions)
    func theReaderDoesFindATimeSoItIsTheWordsThatStopIt(_ text: String) {
        #expect(PromiseReminder079.parse(text).due != nil)
    }
}
