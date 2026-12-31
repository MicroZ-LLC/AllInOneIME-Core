import AllInOneIMETestSupport
import Foundation
import Testing
@testable import AllInOneIMECore

struct OneLineScreenshotTextTests {
    enum Place: CaseIterable, Sendable {
        case questionReadOnThisMac
        case questionReadOnThisPC
        case questionWithItsImage
        case followUpWithItsImage
        case followUpWithOnlyItsText

        var isFollowUp: Bool { self == .followUpWithItsImage || self == .followUpWithOnlyItsText }
        var seesImages: Bool { self == .questionWithItsImage || self == .followUpWithItsImage }
        var terms: PlatformTerms { self == .questionReadOnThisPC ? .windows : .mac }

        var whereItGoes: String {
            switch self {
            case .questionReadOnThisMac: " (read on this Mac)"
            case .questionReadOnThisPC: " (read on this PC)"
            case .questionWithItsImage, .followUpWithItsImage: " · its image and text go to the AI"
            case .followUpWithOnlyItsText: " · only its text is sent"
            }
        }

        var oneLine: String { "Screenshot · 1 line" + whereItGoes }
        var manyLines: String { "Screenshot · %@ lines" + whereItGoes }
    }

    static let languagesWithAPlural = ["de", "es", "fr", "pt-BR"]

    let image = PromptImage(data: Data([0xFF, 0xD8, 0xFF, 0x01, 0x02]), mediaType: "image/jpeg")

    func type(_ text: String, _ c: Composer) {
        for ch in text { _ = c.handleKeyDown(ch == " " ? spaceKey : k(String(ch))) }
    }

    func text(lines: Int) -> ScreenText {
        ScreenText(transcript: ChatTranscript(messages: (0..<lines).map { .init(speaker: .unknown, text: "row \($0)") }, labelled: false))
    }

    func composer(_ place: Place, screenshot: ScreenText?) throws -> Composer {
        let c = Composer(engine: FakeEngine(), actionKey: .enter)
        c.setInputMode(.english)
        c.aiSeesImages = { place.seesImages }
        _ = c.handleKeyDown(KeyEvent(keyCode: 0x13, characters: "@", charactersIgnoringModifiers: "@", modifiers: .shift))
        type("question", c)
        _ = c.handleKeyDown(KeyEvent(keyCode: VirtualKey.tab, characters: "\t"))
        type("what is this", c)
        if place.isFollowUp {
            _ = c.handleKeyDown(enterKey)
            _ = c.receive(ConversionResult(versions: [CandidateLine("A receipt.")]), isFinal: true, id: 1)
        }
        let paste = KeyEvent(keyCode: 0x09, characters: "\u{16}", charactersIgnoringModifiers: "v", modifiers: .control)
        let read = try #require(c.handleKeyDown(paste).effects.compactMap { if case let .readClipboard(id) = $0 { id } else { nil } }.last)
        let recognition = try #require(c.pasted(.image(Data([1, 2, 3])), id: read)
            .compactMap { if case let .recognizeText(_, id) = $0 { id } else { nil } }.last)
        _ = c.recognized(screenshot, image: image, id: recognition)
        return c
    }

    func header(_ c: Composer, _ place: Place, in language: String) -> [String] {
        place.isFollowUp ? SessionText.followUpHeader(c, language: language)
            : SessionText.attachmentHeader(c, language: language, terms: place.terms)
    }

    func panel(_ c: Composer, _ place: Place) -> [String] {
        PanelPresenter(config: .default, language: "en", terms: place.terms).model(for: c).header
    }

    @Test(arguments: Place.allCases)
    func aScreenshotOfOneLineIsSaidToHaveOneLine(place: Place) throws {
        let c = try composer(place, screenshot: text(lines: 1))
        let header = header(c, place, in: "en")
        #expect(header.first == place.oneLine)
        #expect(!header.joined(separator: "\n").contains("1 lines"))
        #expect(panel(c, place) == header)
    }

    @Test(arguments: Place.allCases, [2, 11, 21, 101])
    func aScreenshotOfMoreLinesIsSaidToHaveThatManyLines(place: Place, count: Int) throws {
        let c = try composer(place, screenshot: text(lines: count))
        let header = header(c, place, in: "en")
        #expect(header.first == InterfaceText.fill(place.manyLines, [String(count)]))
        #expect(panel(c, place) == header)
    }

    @Test(arguments: [Place.questionWithItsImage, .followUpWithItsImage])
    func aScreenshotNoTextWasReadInIsSaidToHaveNone(place: Place) throws {
        let c = try composer(place, screenshot: nil)
        #expect(header(c, place, in: "en") == ["Screenshot (no text) · its image goes to the AI"])
    }

    @Test(arguments: [(Place.questionWithItsImage, Place.questionReadOnThisMac), (.followUpWithItsImage, .followUpWithOnlyItsText)])
    func aScreenshotWithoutTextWhoseImageStaysHereIsSaidToHaveNoLines(asked: Place, shown: Place) throws {
        let c = try composer(asked, screenshot: nil)
        c.aiSeesImages = { false }
        #expect(header(c, shown, in: "en").first == InterfaceText.fill(shown.manyLines, ["0"]))
    }

    @Test(arguments: Place.allCases)
    func simplifiedChineseCountsOneLineAsItCountsTwo(place: Place) throws {
        let one = header(try composer(place, screenshot: text(lines: 1)), place, in: "zh-Hans")
        let two = header(try composer(place, screenshot: text(lines: 2)), place, in: "zh-Hans")
        #expect(one.first?.contains("1 行") == true)
        #expect(one == two.map { $0.replacingOccurrences(of: "2 行", with: "1 行") })
    }

    @Test(arguments: StringCatalogCheck.languages, Place.allCases)
    func everyOtherLanguageHasItsOwnTextForOneLine(language: String, place: Place) throws {
        CatalogLookupForTests.serve([place.oneLine, place.manyLines], in: [language])
        let table = try #require(CatalogLookupForTests.tables[language])
        let shown = header(try composer(place, screenshot: text(lines: 1)), place, in: language).first
        #expect(shown == table[place.oneLine])
        #expect(shown != place.oneLine)
        if Self.languagesWithAPlural.contains(language) {
            #expect(shown != table[place.manyLines].flatMap { InterfaceText.fill($0, ["1"]) })
        }
    }
}
