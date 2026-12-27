@testable import ChhokBoardKit
import Foundation
import Testing

@Suite struct MarkdownStylerTests {
    private func styled(_ text: String, _ style: MarkdownStyle) -> [String] {
        MarkdownStyler.ranges(in: text)
            .filter { $0.style == style }
            .map { (text as NSString).substring(with: $0.range) }
    }

    private func codeLines(_ text: String) -> [String] {
        styled(text, .code)
            .flatMap { $0.components(separatedBy: "\n") }
            .filter { !$0.isEmpty }
    }

    @Test("T12-01 All styles in one line have the correct ranges") func stylesOneLine() {
        let text = "## A **bold** and *thin* `co**de**` ~~old~~ [site](https://a.b) ছক **বোর্ড**"
        #expect(styled(text, .heading(2)) == [text])
        #expect(styled(text, .bold) == ["bold", "বোর্ড"])
        #expect(styled(text, .italic) == ["thin"])
        #expect(styled(text, .code) == ["co**de**"])
        #expect(styled(text, .strike) == ["old"])
        #expect(styled(text, .link) == ["site"])
    }

    @Test("T12-02 A code block has no other style") func codeBlocksHaveNoOtherStyle() {
        let text = "```swift\n# no **heading**\n```\n- [ ] item\n> quote"
        #expect(styled(text, .heading(1)).isEmpty && styled(text, .bold).isEmpty)
        #expect(styled(text, .code) == ["# no **heading**"])
        #expect(styled(text, .marker) == ["```swift", "```", "- [ ] ", "> "])
    }

    @Test("T12-02 Code in a line has no other style", arguments: [
        "**a**", "*a*", "~~a~~", "[a](https://a.b)",
    ])
    func codeInLineHasNoOtherStyle(_ code: String) {
        let text = "one `\(code)` two"
        #expect(styled(text, .code) == [code])
        #expect(styled(text, .bold).isEmpty)
        #expect(styled(text, .italic).isEmpty)
        #expect(styled(text, .strike).isEmpty)
        #expect(styled(text, .link).isEmpty)
    }

    @Test("T12-03 The rest of the text is code after an open code block") func openCodeBlock() {
        let text = "**one**\n```\n# two\n- **three**\n\n*four*"
        #expect(styled(text, .bold) == ["one"])
        #expect(codeLines(text) == ["# two", "- **three**", "*four*"])
        #expect(styled(text, .heading(1)).isEmpty)
        #expect(styled(text, .italic).isEmpty)
        #expect(styled(text, .marker).filter { $0.hasPrefix("-") }.isEmpty)
    }

    @Test("T12-04 Emoji before a bold word keep the UTF-16 range correct") func emojiBeforeBold() {
        let text = "😀 👨‍👩‍👧 🇧🇩 **bold**"
        let expected = (text as NSString).range(of: "bold")
        let ranges = MarkdownStyler.ranges(in: text).filter { $0.style == .bold }.map(\.range)
        #expect(ranges == [expected])
    }

    @Test("T12-05 Stars and underscores in plain text are not italic", arguments: [
        "2 * 3 * 4", "snake_case_name",
    ])
    func plainSigns(_ text: String) {
        #expect(styled(text, .italic).isEmpty)
        #expect(styled(text, .bold).isEmpty)
    }

    @Test("T12-06 Empty text and only line breaks have no style", arguments: [
        "", "\n", "\n\n\n", "\r\n\r\n",
    ])
    func noText(_ text: String) {
        #expect(MarkdownStyler.ranges(in: text).isEmpty)
    }

    @Test("T12-07 5,000 lines take less than 250 ms") func isFastForLongText() {
        let text = String(repeating: "- a **bold** line with `code`\n", count: 5000)
        let time = ContinuousClock().measure { _ = MarkdownStyler.ranges(in: text) }
        #expect(time < .milliseconds(250))
    }
}
