@testable import ChhokBoardKit
import Foundation
import Testing

@Suite struct LiveMarkdownTests {
    private func shown(_ text: String, cursorIn word: String? = nil, length: Int = 0) -> [String] {
        let cursor = word.map { NSRange(location: (text as NSString).range(of: $0).location, length: length) }
        return LiveMarkdown.pieces(in: text, cursor: cursor).map { piece in
            let shown = NSMutableString(string: piece.text)
            for range in piece.signs.hidden.sorted(by: { $0.location > $1.location }) { shown.deleteCharacters(in: range) }
            return (shown as String).trimmingCharacters(in: .newlines)
        }
    }

    @Test("T13-63 All signs are hidden without a cursor") func hidesSigns() {
        #expect(shown("## A **bold** *thin* `code` ~~old~~ [site](https://a.b)\n- one\n- [x] two\n3. three\n> quote")
            == ["A bold thin code old site", "one", "two", "three", "quote"])
    }

    @Test("T13-64 Only the part at the cursor shows its signs", arguments: [
        ("old", "a **b** *c* ~~old~~"), ("a", "a **b** *c* old"), ("c", "a **b** *c* old"),
    ])
    func showsSignsAtTheCursor(_ word: String, _ whole: String) {
        let text = "a **b** *c* ~~old~~"
        let expected = ["old": "a b c ~~old~~", "a": "a b c old", "c": "a b *c* old"][word]
        #expect(shown(text, cursorIn: word) == [expected])
    }

    @Test("T13-64 The signs show at both edges of the part") func showsSignsAtTheEdges() {
        let text = "a **b** c"
        for (place, isShown) in [(1, false), (2, true), (7, true), (8, false)] {
            let piece = LiveMarkdown.pieces(in: text, cursor: NSRange(location: place, length: 0))[0]
            #expect(piece.signs.hidden.isEmpty == isShown, "\(place)")
        }
    }

    @Test("T13-65 A heading shows its sign when the cursor is on the line") func heading() {
        #expect(shown("# One\n# Two", cursorIn: "Two") == ["One", "# Two"])
    }

    @Test("T13-66 A list sign shows only when the cursor is in the sign") func listSign() {
        #expect(shown("- [ ] one", cursorIn: "one") == ["one"])
        #expect(shown("- [ ] one", cursorIn: "]") == ["- [ ] one"])
        #expect(shown("> one", cursorIn: "one") == ["one"])
        #expect(shown("> one", cursorIn: ">") == ["> one"])
    }

    @Test("T13-67 Lists keep their level, number and tick") func leads() {
        let leads = LiveMarkdown.pieces(in: "- a\n  - b\n    9. c\n  - [x] d\n\ntext\n- e", cursor: nil).map(\.lead)
        #expect(leads.map(\.level) == [0, 1, 2, 1, 0, 0, 0])
        #expect(leads.map(\.marker) == [.bullet, .bullet, .number("9."), .box(true), nil, nil, .bullet])
    }

    @Test("T13-68 A table, an image and a rule are blocks until the cursor enters them") func blocks() {
        let text = "a\n| A | B |\n|---|---|\n| 1 | 2 |\n\n![x](attachments/t/a.png)\n---\nend | no table"
        let pieces = LiveMarkdown.pieces(in: text, cursor: nil)
        #expect(pieces.compactMap(\.block) == [
            .table(header: ["A", "B"], alignments: [.leading, .leading], rows: [["1", "2"]]),
            .image(alt: "x", source: "attachments/t/a.png"), .rule,
        ])
        #expect(pieces.allSatisfy { $0.cursor == nil })
        #expect(LiveMarkdown.pieces(in: text, cursor: NSRange(location: 4, length: 0))[1].cursor == NSRange(location: 2, length: 0))
    }

    @Test("T13-69 The pieces together are the exact text", arguments: [
        "", "\n", "a", "a\n", "a\r\nb\r\n", "```\nx\n```\n\n- a\n\n| a | b |\n|-|-|\n", "```\nopen\n\n", "ছক **বোর্ড** 👩‍👩‍👧\n",
    ])
    func exactText(_ text: String) {
        #expect(LiveMarkdown.pieces(in: text, cursor: nil).map(\.text).joined() == text)
    }

    @Test("T13-70 Code has no bullets, tables or hidden signs") func code() {
        let text = "```\n- **a**\n| a | b |\n|---|---|\n```\nend"
        let pieces = LiveMarkdown.pieces(in: text, cursor: nil)
        #expect(pieces.count == 2)
        #expect(pieces[0].kind == .code)
        #expect(pieces[0].signs.hidden.isEmpty)
    }

    @Test("T13-71 Only web and mail links have an address") func links() {
        let text = "a [b](https://a.b) [c](javascript:x) [d](mailto:a@b.c)"
        func link(_ word: String) -> String? { LiveMarkdown.link(at: (text as NSString).range(of: word).location, in: text)?.absoluteString }
        #expect(link("b]") == "https://a.b")
        #expect(link("c]") == nil)
        #expect(link("d]") == "mailto:a@b.c")
        #expect(link("a ") == nil)
    }

    @Test("T13-72 A tick changes only the sign of the box") func tick() throws {
        let piece = LiveMarkdown.pieces(in: "  - [x] a [ ] b\n", cursor: nil)[0]
        let edit = try #require(piece.toggle(at: 10, selection: NSRange(location: 3, length: 1)))
        #expect(edit == TextEdit(range: NSRange(location: 15, length: 1), replacement: " ", selection: NSRange(location: 3, length: 1)))
        #expect(LiveMarkdown.pieces(in: "- a", cursor: nil)[0].toggle(at: 0, selection: NSRange()) == nil)
    }

    @Test("T13-73 5,000 lines take less than 250 ms") func isFast() {
        let text = (0..<1000).map { "- [ ] item **\($0)**\n1. two\ntext *thin*\n# T\n\n" }.joined()
        let time = ContinuousClock().measure { _ = LiveMarkdown.pieces(in: text, cursor: nil) }
        #expect(time < .milliseconds(250), "\(time)")
    }
}
