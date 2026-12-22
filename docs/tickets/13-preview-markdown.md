# 13: Preview Markdown

**What to build:** The person reads the Description as a formatted page and can tick task list items there.

**Blocked by:** 10: Keep history and solve conflicts, 12: Write Markdown with images

**Status:** todo

**Test cases:** [13-preview-markdown](../../.claude/test-cases/13-preview-markdown.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] The preview shows headings, bold, italic, strikethrough, nested lists, task lists, tables, quotes, code blocks, links and images
- [ ] A Task with a Description opens in Preview, and an empty Task opens in Write
- [ ] A tick in Preview changes only the correct line of the file
- [ ] When the line changed in the meantime, a tick changes nothing
- [ ] Only web and mail links open
- [ ] A local image shows only when it is an Attachment of this Task
- [ ] A missing image and an open code block do not break the page
- [ ] The style matches the prototype in light and dark mode

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Blocks for Preview mode

**Files:**
- Create: `Sources/ChhokBoardKit/Markdown/MarkdownParser.swift`, `Sources/ChhokBoardKit/Markdown/MarkdownInline.swift`
- Test: `Tests/ChhokBoardKitTests/MarkdownParserTests.swift`

**Interfaces:**
- Consumes: nothing
- Produces:

```swift
public indirect enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case code(language: String?, text: String)
    case quote([MarkdownBlock])
    case list(start: Int?, items: [ListItem])
    case table(header: [String], alignments: [ColumnAlignment], rows: [[String]])
    case image(alt: String, source: String)
    case rule
    public struct ListItem: Equatable, Sendable { public let text: String; public let done: Bool?; public let line: Int; public let children: [MarkdownBlock] }
    public enum ColumnAlignment: Sendable { case leading, center, trailing }
}
public enum MarkdownParser {
    public static func blocks(in text: String) -> [MarkdownBlock]
    public static func toggling(line: Int, expecting itemText: String, in text: String) -> String?
}
public enum MarkdownInline { public static func attributed(_ text: String) -> AttributedString }
```

- **Write the failing tests**

```swift
@Test func readsNestedAndTaskLists() {
    let blocks = MarkdownParser.blocks(in: "- a\n  - b\n    1. c\n- [x] d")
    let c = MarkdownBlock.list(start: 1, items: [.init(text: "c", done: nil, line: 2, children: [])])
    let b = MarkdownBlock.list(start: nil, items: [.init(text: "b", done: nil, line: 1, children: [c])])
    #expect(blocks == [.list(start: nil, items: [.init(text: "a", done: nil, line: 0, children: [b]), .init(text: "d", done: true, line: 3, children: [])])])
}

@Test func readsTables() {
    let blocks = MarkdownParser.blocks(in: "| A | B |\n|---|:-:|\n| 1 | x \\| y |\n| 2 |")
    #expect(blocks == [.table(header: ["A", "B"], alignments: [.leading, .center], rows: [["1", "x | y"], ["2", ""]])])
}

@Test func readsOtherBlocks() {
    let text = "# T\nline one\nline two\n\n> q\n> - r\n\n---\n![Alt](attachments/a/b.png)\n\n```swift\nlet a = 1"
    #expect(MarkdownParser.blocks(in: text) == [
        .heading(level: 1, text: "T"), .paragraph("line one\nline two"),
        .quote([.paragraph("q"), .list(start: nil, items: [.init(text: "r", done: nil, line: 5, children: [])])]),
        .rule, .image(alt: "Alt", source: "attachments/a/b.png"), .code(language: "swift", text: "let a = 1")])
}

@Test func togglesOnlyTheExpectedLine() {
    #expect(MarkdownParser.toggling(line: 1, expecting: "b", in: "- [ ] a\n- [ ] b") == "- [ ] a\n- [x] b")
    #expect(MarkdownParser.toggling(line: 0, expecting: "b", in: "- [ ] a\n- [ ] b") == nil)
    #expect(MarkdownParser.toggling(line: 9, expecting: "b", in: "- [ ] b") == nil)
}

@Test func onlySafeLinksStay() {
    let links = MarkdownInline.attributed("[a](https://a.b) [b](javascript:x) [c](file:///etc) [d](mailto:a@b.c)").runs.compactMap(\.link?.scheme)
    #expect(links == ["https", "mailto"])
}
```

- **Run `swift test --filter MarkdownParserTests`.** Expected: FAIL.
- **Implement the parser.** Use the functions `blocks`, `isTable` and `startsBlock` in the prototype as the reference for the rules. Keep the line numbers of the full text in nested blocks. An image alone on its line is an `image` block. Stop nesting at 20 levels and show the rest as a paragraph.
- **Implement `MarkdownInline`** with `AttributedString(markdown:options:)` and `.inlineOnlyPreservingWhitespace`. Remove each link that is not `http`, `https` or `mailto`. When Foundation throws, return the plain text.
- **Run the test again.** Expected: PASS.

### Stage 2: Preview mode

**Files:**
- Create: `Sources/ChhokBoard/Views/MarkdownPreview.swift`, `Sources/ChhokBoard/Views/DescriptionView.swift`
- Modify: `Sources/ChhokBoard/Views/TaskPanel.swift`, `Sources/ChhokBoard/Views/ConflictSheet.swift`, `Sources/ChhokBoardKit/Model/BoardModel+Preview.swift`
- Test: `Tests/ChhokBoardKitTests/TaskEditTests.swift`

**Interfaces:**
- Consumes: `MarkdownParser`, `MarkdownInline`, `MarkdownEditor`
- Produces: `struct MarkdownPreview: View { init(_ text: String, attachments: [Attachment], onToggle: ((Int, String) -> Void)?) }`, and on `BoardModel`: `func toggleTaskItem(line: Int, text: String, for key: TaskKey)`

- **Write the failing test `toggleChangesTheDescription`.** The Description `- [ ] a` becomes `- [x] a`. A wrong item text changes nothing. Run it, implement, and run it again. Expected: PASS.
- **Build `MarkdownPreview`** from the `.read` rules in the prototype. Use `Grid` for tables in a horizontal scroll view. The text can be selected.
- **Load images safely.** A local image shows only when its source is equal to the `link` of an Attachment of this Task. An `https` image loads with `AsyncImage`. Any other source shows `Image not found: <source>`. A click on an image opens `ImageZoom`.
- **Build `DescriptionView`** with the buttons `Write` and `Preview`. A Task with a Description opens in Preview, and an empty one opens in Write. Command-Shift-P changes the mode. Without a Description, Preview shows `No description`.
- **Use `MarkdownPreview` in `ConflictSheet`** without `onToggle`.
- **Run `swift test`, `./build.sh` and `tools/snap.sh`.** Expected: PASS, and the snapshots `preview` and `write` look like the prototype.
