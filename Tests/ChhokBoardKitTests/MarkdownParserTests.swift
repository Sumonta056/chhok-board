import ChhokBoardKit
import Foundation
import Testing

@Suite struct MarkdownParserTests {
    private func item(_ text: String, _ line: Int, done: Bool? = nil, _ children: [MarkdownBlock] = []) -> MarkdownBlock.ListItem {
        .init(text: text, done: done, line: line, children: children)
    }

    private func bullets(_ items: MarkdownBlock.ListItem...) -> MarkdownBlock {
        .list(start: nil, items: items)
    }

    private func numbers(_ start: Int, _ items: MarkdownBlock.ListItem...) -> MarkdownBlock {
        .list(start: start, items: items)
    }

    private func allItems(in blocks: [MarkdownBlock]) -> [MarkdownBlock.ListItem] {
        blocks.flatMap { block -> [MarkdownBlock.ListItem] in
            switch block {
            case .quote(let inner): allItems(in: inner)
            case .list(_, let items): items.flatMap { [$0] + allItems(in: $0.children) }
            default: []
            }
        }
    }

    private func deepest(_ blocks: [MarkdownBlock]) -> (levels: Int, blocks: [MarkdownBlock]) {
        var levels = 0, blocks = blocks
        while true {
            switch blocks.first {
            case .quote(let inner): blocks = inner
            case .list(_, let items): blocks = items.first?.children ?? []
            default: return (levels, blocks)
            }
            levels += 1
        }
    }

    private func changedBytes(_ old: String, _ new: String) -> Int? {
        let old = Array(old.utf8), new = Array(new.utf8)
        return old.count == new.count ? zip(old, new).filter { $0 != $1 }.count : nil
    }

    private func links(_ text: String) -> [String] {
        MarkdownInline.attributed(text).runs.compactMap { $0.link?.absoluteString }
    }

    private func shown(_ text: String) -> String {
        String(MarkdownInline.attributed(text).characters)
    }

    @Test("T13-01 Nested lists and task lists have the correct tree") func readsNestedAndTaskLists() {
        let blocks = MarkdownParser.blocks(in: "- a\n  - b\n    1. c\n- [x] d")
        let c = MarkdownBlock.list(start: 1, items: [.init(text: "c", done: nil, line: 2, children: [])])
        let b = MarkdownBlock.list(start: nil, items: [.init(text: "b", done: nil, line: 1, children: [c])])
        #expect(blocks == [.list(start: nil, items: [.init(text: "a", done: nil, line: 0, children: [b]), .init(text: "d", done: true, line: 3, children: [])])])
    }

    @Test("T13-01 Nested items keep the line numbers of the full text") func keepsLineNumbers() {
        let text = "# T\n\ntext\n\n1. a\n   - b\n     - [ ] c\n     - [X] d\n2. e"
        let b = item("b", 5, [bullets(item("c", 6, done: false), item("d", 7, done: true))])
        #expect(MarkdownParser.blocks(in: text) == [
            .heading(level: 1, text: "T"), .paragraph("text"),
            numbers(1, item("a", 4, [bullets(b)]), item("e", 8)),
        ])
    }

    @Test("T13-01 Empty lines between items keep one list") func looseList() {
        #expect(MarkdownParser.blocks(in: "- a\n\n  - b\n\n- c") == [
            bullets(item("a", 0, [bullets(item("b", 2))]), item("c", 4)),
        ])
    }

    @Test("T13-01 A tab makes a nested item") func tabList() {
        #expect(MarkdownParser.blocks(in: "- a\n\t- b\n- c") == [
            bullets(item("a", 0, [bullets(item("b", 1))]), item("c", 2)),
        ])
    }

    @Test("T13-01 Signs and numbers at one level are two lists") func mixedTypes() {
        #expect(MarkdownParser.blocks(in: "- a\n* b\n+ c\n1. d\n2) e") == [
            bullets(item("a", 0), item("b", 1), item("c", 2)),
            numbers(1, item("d", 3), item("e", 4)),
        ])
    }

    @Test("T13-02 A list starts at its first number") func listStart() {
        #expect(MarkdownParser.blocks(in: "5. five\n6. six\n9. nine") == [
            numbers(5, item("five", 0), item("six", 1), item("nine", 2)),
        ])
    }

    @Test("T13-03 A short table row gets empty cells") func readsTables() {
        let blocks = MarkdownParser.blocks(in: "| A | B |\n|---|:-:|\n| 1 | x \\| y |\n| 2 |")
        #expect(blocks == [.table(header: ["A", "B"], alignments: [.leading, .center], rows: [["1", "x | y"], ["2", ""]])])
    }

    @Test("T13-03 Every table row has as many cells as the header") func tableCells() {
        let text = "| A | B | C | D |\n|:--|:-:|--:|---|\n| 1 | 2 | 3 | 4 | 5 | 6 |\n| 1 || 3 |\n| a \\| |\nafter"
        #expect(MarkdownParser.blocks(in: text) == [
            .table(
                header: ["A", "B", "C", "D"],
                alignments: [.leading, .center, .trailing, .leading],
                rows: [["1", "2", "3", "4"], ["1", "", "3", ""], ["a |", "", "", ""]]
            ),
            .paragraph("after"),
        ])
    }

    @Test("T13-03 A table can start without pipes at the sides") func openTable() {
        #expect(MarkdownParser.blocks(in: "text\nA | B\n--- | --:\n1 | 2") == [
            .paragraph("text"),
            .table(header: ["A", "B"], alignments: [.leading, .trailing], rows: [["1", "2"]]),
        ])
    }

    @Test("T13-04 A line with a pipe that is not a table is a paragraph", arguments: [
        "a | b",
        "a | b\nnext line",
        "a | b\nc | d",
        "| a | b |\n|---|",
        "| a | b |",
    ])
    func pipeInText(_ text: String) {
        #expect(MarkdownParser.blocks(in: text) == [.paragraph(text)])
    }

    @Test("T13-05 T13-06 T13-07 T13-08 All other blocks are in the correct order") func readsOtherBlocks() {
        let text = "# T\nline one\nline two\n\n> q\n> - r\n\n---\n![Alt](attachments/a/b.png)\n\n```swift\nlet a = 1"
        #expect(MarkdownParser.blocks(in: text) == [
            .heading(level: 1, text: "T"), .paragraph("line one\nline two"),
            .quote([.paragraph("q"), .list(start: nil, items: [.init(text: "r", done: nil, line: 5, children: [])])]),
            .rule, .image(alt: "Alt", source: "attachments/a/b.png"), .code(language: "swift", text: "let a = 1"),
        ])
    }

    @Test("T13-24 An image alone on its line is an image block, also directly after text") func imageOnItsLine() {
        #expect(MarkdownParser.blocks(in: "text\n![x](attachments/k7m2/x.png)\nafter") == [
            .paragraph("text"), .image(alt: "x", source: "attachments/k7m2/x.png"), .paragraph("after"),
        ])
        #expect(MarkdownParser.blocks(in: "see ![x](attachments/k7m2/x.png) here") == [
            .paragraph("see ![x](attachments/k7m2/x.png) here"),
        ])
    }

    @Test("T13-05 A quote in a quote with a list has the correct tree") func nestedQuotes() {
        #expect(MarkdownParser.blocks(in: "top\n\n> a\n> > b\n> > - [ ] c\n> > - d\n>\n> e\n\nend") == [
            .paragraph("top"),
            .quote([
                .paragraph("a"),
                .quote([.paragraph("b"), bullets(item("c", 4, done: false), item("d", 5))]),
                .paragraph("e"),
            ]),
            .paragraph("end"),
        ])
    }

    @Test("T13-05 A quote in a list item stays in the item") func quoteInList() {
        #expect(MarkdownParser.blocks(in: "- a\n  > q\n  > - b") == [
            bullets(item("a", 0, [.quote([.paragraph("q"), bullets(item("b", 2))])])),
        ])
    }

    @Test("T13-06 The text of a code block is exact", arguments: [
        "let a = 1",
        "# no heading\n- [ ] no item\n> no quote\n| a | b |\n|---|---|\n**no bold**",
        "  two spaces\n\n\n\tone tab\nend  ",
        "<b>html</b> & \\| \\*",
        "~~~\nছক 😀",
        "",
    ])
    func exactCode(_ code: String) {
        #expect(MarkdownParser.blocks(in: "```\n\(code)\n```\nafter") == [.code(language: nil, text: code), .paragraph("after")])
        #expect(MarkdownParser.blocks(in: "```swift\n\(code)\n```") == [.code(language: "swift", text: code)])
        #expect(MarkdownParser.blocks(in: "before\n```swift\n\(code)") == [.paragraph("before"), .code(language: "swift", text: code)])
    }

    @Test("T13-06 Only a fence of the same type and length ends a code block") func fenceLength() {
        #expect(MarkdownParser.blocks(in: "````md\n```\na\n```\n````\nafter") == [
            .code(language: "md", text: "```\na\n```"), .paragraph("after"),
        ])
        #expect(MarkdownParser.blocks(in: "~~~\n```\na\n~~~\nafter") == [
            .code(language: nil, text: "```\na"), .paragraph("after"),
        ])
    }

    @Test("T13-06 A code block in a list item loses only the indent of the item") func codeInList() {
        #expect(MarkdownParser.blocks(in: "- a\n  ```\n  one\n    two\n  ```\n- b") == [
            bullets(item("a", 0, [.code(language: nil, text: "one\n  two")]), item("b", 5)),
        ])
    }

    @Test("T13-07 One to six signs make a heading", arguments: 1...6)
    func headings(_ level: Int) {
        let signs = String(repeating: "#", count: level)
        #expect(MarkdownParser.blocks(in: "\(signs) A **b**") == [.heading(level: level, text: "A **b**")])
        #expect(MarkdownParser.blocks(in: "\(signs) A \(signs)") == [.heading(level: level, text: "A")])
    }

    @Test("T13-07 Seven signs or no space make a paragraph", arguments: ["####### seven", "#tag"])
    func noHeading(_ text: String) {
        #expect(MarkdownParser.blocks(in: text) == [.paragraph(text)])
    }

    @Test("T13-08 A line break in a paragraph stays visible") func lineBreak() {
        #expect(MarkdownParser.blocks(in: "one\ntwo\n\nthree") == [.paragraph("one\ntwo"), .paragraph("three")])
        #expect(shown("one\ntwo") == "one\ntwo")
    }

    @Test("T13-09 Only web and mail links stay") func onlySafeLinksStay() {
        let text = "[a](https://a.b) [b](javascript:x) [c](file:///etc) [d](mailto:a@b.c)"
        let links = MarkdownInline.attributed(text).runs.compactMap(\.link?.scheme)
        #expect(links == ["https", "mailto"])
        #expect(shown(text) == "a b c d")
    }

    @Test("T13-09 Other links lose the address and keep the text", arguments: [
        "[a](JavaScript:x)", "[a](FILE:///etc)", "[a](data:text/html,x)", "[a](notes.md)", "[a](/etc/hosts)", "[a](//a.b)", "[a](x-apple.systempreferences:)",
    ])
    func unsafeLinks(_ text: String) {
        #expect(links(text).isEmpty)
        #expect(shown(text) == "a")
    }

    @Test("T13-09 Links without a label follow the same rule") func plainLinks() {
        #expect(links("<javascript:x> <file:///etc> <https://a.b>") == ["https://a.b"])
        #expect(links("see https://a.b now") == ["https://a.b"])
        #expect(links("[a](http://a.b) [b](HTTPS://a.b)") == ["http://a.b", "HTTPS://a.b"])
    }

    @Test("T13-10 HTML shows as text", arguments: [
        "<b>x</b> and <script>alert(1)</script>",
        "<div>\nhi\n</div>",
        "<img src=\"https://a.b/c.png\">",
        "a <!-- b --> c",
    ])
    func html(_ text: String) {
        #expect(MarkdownParser.blocks(in: text) == [.paragraph(text)])
        #expect(shown(text) == text)
        #expect(links(text).isEmpty)
    }

    @Test("T13-12 100 nested quotes stop at 20 levels", arguments: ["> ", ">"])
    func deepQuotes(_ sign: String) throws {
        let end = deepest(MarkdownParser.blocks(in: String(repeating: sign, count: 100) + "deep"))
        #expect(end.levels == 20)
        try #require(end.blocks.count == 1)
        guard case .paragraph(let text) = end.blocks[0] else { Issue.record("\(end.blocks[0]) is not a paragraph"); return }
        #expect(text.hasSuffix("deep"))
    }

    @Test("T13-12 100 nested lists stop at 20 levels") func deepLists() throws {
        let lines = (1...100).map { String(repeating: "  ", count: $0 - 1) + "- item \($0)" }
        let end = deepest(MarkdownParser.blocks(in: lines.joined(separator: "\n")))
        #expect(end.levels == 20)
        try #require(end.blocks.count == 1)
        guard case .paragraph(let text) = end.blocks[0] else { Issue.record("\(end.blocks[0]) is not a paragraph"); return }
        #expect(text.contains("item 21") && text.hasSuffix("item 100"))
    }

    @Test("T13-13 Empty text and text with only spaces have no blocks", arguments: [
        "", " ", "    ", "\n", "\n\n\n", "  \n\t\n  ", "\r\n\r\n",
    ])
    func noBlocks(_ text: String) {
        #expect(MarkdownParser.blocks(in: text).isEmpty)
    }

    @Test("T13-14 A tick changes only the expected line") func togglesOnlyTheExpectedLine() {
        #expect(MarkdownParser.toggling(line: 1, expecting: "b", in: "- [ ] a\n- [ ] b") == "- [ ] a\n- [x] b")
        #expect(MarkdownParser.toggling(line: 0, expecting: "b", in: "- [ ] a\n- [ ] b") == nil)
        #expect(MarkdownParser.toggling(line: 9, expecting: "b", in: "- [ ] b") == nil)
    }

    @Test("T13-14 A tick changes the sign in the box and nothing else", arguments: [
        ("- [x] a", 0, "a", "- [ ] a"),
        ("- [X] a", 0, "a", "- [ ] a"),
        ("1. [ ] a", 0, "a", "1. [x] a"),
        ("- [ ] a [ ] b", 0, "a [ ] b", "- [x] a [ ] b"),
        ("- [ ] a\n- [ ] a\n- [ ] a", 1, "a", "- [ ] a\n- [x] a\n- [ ] a"),
        ("- p\n  - [ ] **ছক** 😀\n", 1, "**ছক** 😀", "- p\n  - [x] **ছক** 😀\n"),
        ("> - [ ] a", 0, "a", "> - [x] a"),
        ("> > 1. b\n> >    - [x] a", 1, "a", "> > 1. b\n> >    - [ ] a"),
    ])
    func togglesBox(_ text: String, _ line: Int, _ expecting: String, _ expected: String) {
        #expect(MarkdownParser.toggling(line: line, expecting: expecting, in: text) == expected)
    }

    @Test("T13-14 A line that is not the expected task item changes nothing", arguments: [
        ("- [ ] a", -1, "a"),
        ("- [ ] a", 1, "a"),
        ("", 0, "a"),
        ("", 0, ""),
        ("new\n- [ ] a", 0, "a"),
        ("- [ ] a b", 0, "a"),
        ("- a", 0, "a"),
        ("a", 0, "a"),
        ("[ ] a", 0, "a"),
    ])
    func togglesNothing(_ text: String, _ line: Int, _ expecting: String) {
        #expect(MarkdownParser.toggling(line: line, expecting: expecting, in: text) == nil)
    }

    @Test("T13-14 T13-15 Each task item of the page can be ticked", arguments: ["\n", "\r\n"])
    func togglesEveryItem(_ end: String) throws {
        let text = "# T\n\n- [ ] a\n  - [x] b  \n\t- [ ] c\td\n\n> 1. [ ] e\n>    - [X] f\n\n```\n- [ ] code\n```\n* [ ] ছক 😀"
            .replacingOccurrences(of: "\n", with: end)
        let items = allItems(in: MarkdownParser.blocks(in: text)).filter { $0.done != nil }
        #expect(items.map(\.line) == [2, 3, 4, 6, 7, 12])
        for item in items {
            let result = try #require(MarkdownParser.toggling(line: item.line, expecting: item.text, in: text))
            #expect(changedBytes(text, result) == 1)
            let after = allItems(in: MarkdownParser.blocks(in: result)).first { $0.line == item.line }
            #expect(after?.done == item.done.map { !$0 })
        }
    }

    @Test("T13-50 A tick changes a box only when the box still has the state of the page", arguments: [
        ("- [ ] a", false, "- [x] a"), ("- [x] a", true, "- [ ] a"), ("- [X] a", true, "- [ ] a"),
        ("- [x] a", false, nil), ("- [X] a", false, nil), ("- [ ] a", true, nil),
    ] as [(String, Bool, String?)])
    func togglesTheStateOfThePage(_ text: String, _ done: Bool, _ expected: String?) {
        #expect(MarkdownParser.toggling(line: 0, expecting: "a", done: done, in: text) == expected)
        #expect(MarkdownParser.toggling(line: 0, expecting: "b", done: done, in: text) == nil)
    }

    @Test("T13-15 A tick in a text with Windows line ends changes one character") func windowsLineEnds() {
        let text = "one\r\n- [ ] a\r\n- [ ] b\r\n"
        let result = MarkdownParser.toggling(line: 2, expecting: "b", in: text)
        #expect(result.map { Array($0.utf8) } == Array("one\r\n- [ ] a\r\n- [x] b\r\n".utf8))
    }

    @Test("T13-15 Windows line ends give the same blocks") func windowsBlocks() {
        let text = "# T\none\ntwo\n\n- a\n  - [ ] b\n\n| A |\n|---|\n| 1 |\n\n> q\n\n---\n```swift\na\n\nb\n```"
        let blocks = MarkdownParser.blocks(in: text)
        #expect(blocks.count == 7)
        #expect(MarkdownParser.blocks(in: text.replacingOccurrences(of: "\n", with: "\r\n")) == blocks)
    }

    @Test("T13-16 5,000 lines take less than 250 ms", arguments: [
        "- a **bold** item\n  - [ ] b\n    1. c\n",
        "a line with a | pipe and `code`\n",
        "| 1 | x \\| y | 3 |\n",
        "> a quote\n> - [x] item\n",
        "# T\n\ntext\n- [ ] a\n> q\n---\n```\ncode\n```\n",
    ])
    func isFastForLongText(_ part: String) {
        let lines = part.split(separator: "\n", omittingEmptySubsequences: false).count - 1
        let head = part.hasPrefix("|") ? "| A | B | C |\n|---|---|---|\n" : ""
        let text = head + String(repeating: part, count: 5000 / lines + 1)
        var blocks: [MarkdownBlock] = []
        let time = ContinuousClock().measure { blocks = MarkdownParser.blocks(in: text) }
        #expect(!blocks.isEmpty)
        #expect(time < .milliseconds(250))
    }

    @Test("T13-16 A tick in 5,000 lines takes less than 250 ms") func tickIsFast() {
        let text = String(repeating: "- [ ] a **bold** item\n", count: 5000)
        var result: String?
        let time = ContinuousClock().measure {
            result = MarkdownParser.toggling(line: 4999, expecting: "a **bold** item", in: text)
        }
        #expect(result.flatMap { changedBytes(text, $0) } == 1)
        #expect(time < .milliseconds(250))
    }

    private func shown(_ text: String, with intent: InlinePresentationIntent) -> [String] {
        let page = MarkdownInline.attributed(text)
        return page.runs
            .filter { $0.inlinePresentationIntent?.contains(intent) == true }
            .map { String(page[$0.range].characters) }
    }

    @Test("T13-25 A list number that is too large keeps the text and does not crash", arguments: [
        "9223372036854775807", "9223372036854775808", String(repeating: "9", count: 400),
    ])
    func largeNumber(_ number: String) {
        #expect(String(describing: MarkdownParser.blocks(in: "\(number). word")).contains("word"))
        #expect(String(describing: MarkdownParser.blocks(in: "1. a\n\(number). word")).contains("word"))
        _ = MarkdownParser.toggling(line: 0, expecting: "word", in: "\(number). [ ] word")
    }

    @Test("T13-26 A sign at the end of a word stays in the heading", arguments: [
        ("# C#", "C#"), ("## F# and C#", "F# and C#"), ("# C# #", "C#"), ("# C ##", "C"),
    ])
    func signInHeading(_ text: String, _ expected: String) {
        let level = text.prefix { $0 == "#" }.count
        #expect(MarkdownParser.blocks(in: text) == [.heading(level: level, text: expected)])
    }

    @Test("T13-27 All styles in one line are correct") func inlineStyles() {
        let text = "**ছক** *thin* ~~old~~ `co**de**` snake_case_name 2 * 3 * 4"
        #expect(shown(text) == "ছক thin old co**de** snake_case_name 2 * 3 * 4")
        #expect(shown(text, with: .stronglyEmphasized) == ["ছক"])
        #expect(shown(text, with: .emphasized) == ["thin"])
        #expect(shown(text, with: .strikethrough) == ["old"])
        #expect(shown(text, with: .code) == ["co**de**"])
    }

    @Test("T13-28 A tick in a code block changes nothing", arguments: [
        ("```\n- [ ] a\n```", 1),
        ("~~~md\n```\n- [ ] a\n~~~", 2),
        ("text\n```\n\n- [ ] a", 3),
        ("> ```\n> - [ ] a\n> ```", 1),
        ("- b\n  ```\n  - [ ] a\n  ```", 2),
    ])
    func tickInCode(_ text: String, _ line: Int) {
        #expect(MarkdownParser.toggling(line: line, expecting: "a", in: text) == nil)
    }

    @Test("T13-28 A tick after a code block changes its line") func tickAfterCode() {
        let text = "```\n- [ ] a\n```\n- [ ] a"
        #expect(MarkdownParser.toggling(line: 3, expecting: "a", in: text) == "```\n- [ ] a\n```\n- [x] a")
    }

    @Test("T13-29 A second line with an indent stays in its item") func secondLine() {
        #expect(MarkdownParser.blocks(in: "- a\n  more\n  text\n- [ ] b\n  more\n\n1. c\n   more") == [
            bullets(item("a", 0, [.paragraph("more\ntext")]), item("b", 3, done: false, [.paragraph("more")])),
            numbers(1, item("c", 6, [.paragraph("more")])),
        ])
        #expect(MarkdownParser.toggling(line: 0, expecting: "a", in: "- [ ] a\n  more") == "- [x] a\n  more")
    }

    @Test("T13-30 A pipe in code splits the cell, and an escaped pipe does not") func pipeInCode() {
        #expect(MarkdownParser.blocks(in: "| A | B |\n|---|---|\n| `x|y` | z |\n| `x\\|y` | z |") == [
            .table(header: ["A", "B"], alignments: [.leading, .leading], rows: [["`x", "y`"], ["`x|y`", "z"]]),
        ])
    }

    @Test("T13-31 A box without text is a normal item") func emptyTask() {
        #expect(MarkdownParser.blocks(in: "- [ ]\n- [x]\n- [ ] a") == [
            bullets(item("[ ]", 0), item("[x]", 1), item("a", 2, done: false)),
        ])
        #expect(MarkdownParser.toggling(line: 0, expecting: "[ ]", in: "- [ ]") == nil)
        #expect(MarkdownParser.toggling(line: 0, expecting: "", in: "- [ ]") == nil)
    }

    @Test("T13-32 An image in a sentence shows its alt text or its source", arguments: [
        ("see ![a cat](attachments/k7m2/x.png) here", "see a cat here"),
        ("see ![](attachments/k7m2/x.png) here", "see attachments/k7m2/x.png here"),
        ("![](a.png) and ![](https://a.b/c.png)", "a.png and https://a.b/c.png"),
        ("![ছক](a.png) and ![](b.png) and ![c](c.png)", "ছক and b.png and c"),
        ("see ![](ছক.png) here", "see ছক.png here"),
        ("**bold ![](a.png)**", "bold a.png"),
        ("`![](a.png)`", "![](a.png)"),
    ])
    func imageInSentence(_ text: String, _ expected: String) {
        #expect(MarkdownParser.blocks(in: text) == [.paragraph(text)])
        #expect(shown(text) == expected)
        #expect(links(text).isEmpty)
    }

    @Test("T13-33 A box with only spaces after it is a normal item", arguments: ["[ ]", "[x]"], [" ", "   "])
    func emptyTaskWithSpaces(_ box: String, _ spaces: String) {
        let text = "- \(box)\(spaces)\n- [ ] a"
        #expect(MarkdownParser.blocks(in: text) == [bullets(item(box, 0), item("a", 1, done: false))])
        #expect(MarkdownParser.toggling(line: 0, expecting: box, in: text) == nil)
        #expect(MarkdownParser.toggling(line: 0, expecting: "", in: text) == nil)
    }

    @Test("T13-34 An image without an alt text in a link shows its source", arguments: [
        ("[![](x.png)](https://a.b)", "x.png", ["https://a.b"]),
        ("see [![](x.png)](https://a.b) here", "see x.png here", ["https://a.b"]),
        ("[![a cat](x.png)](https://a.b)", "a cat", ["https://a.b"]),
        ("[![](x.png)](javascript:x)", "x.png", []),
    ])
    func imageInLink(_ text: String, _ expected: String, _ addresses: [String]) {
        #expect(shown(text) == expected)
        #expect(links(text) == addresses)
    }

    @Test("T13-34 Only the source is the text of the link") func linkedSource() {
        let page = MarkdownInline.attributed("see [![](x.png)](https://a.b) here")
        let linked = page.runs.filter { $0.link != nil }.map { String(page[$0.range].characters) }
        #expect(linked.joined() == "x.png")
    }

    @Test("T13-35 A second line at the left edge ends the list") func lineAfterList() {
        #expect(MarkdownParser.blocks(in: "- a\nmore\n- b") == [
            bullets(item("a", 0)), .paragraph("more"), bullets(item("b", 2)),
        ])
        #expect(MarkdownParser.blocks(in: "1. a\nmore") == [numbers(1, item("a", 0)), .paragraph("more")])
    }
}
