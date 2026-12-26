# 12: Write Markdown with images

**What to build:** The person writes the Description as Markdown. The style shows while the person types, and a pasted screenshot goes into the text.

**Blocked by:** 11: Add checklists and attachments

**Status:** in-progress

**Test cases:** [12-write-markdown-with-images](../../.claude/test-cases/12-write-markdown-with-images.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [ ] Headings, bold, italic, strikethrough, code, links and list markers have a style, and the file text stays exact
- [ ] Return continues a list, a numbered list and a task list. Return in an empty item ends the list
- [ ] Command-B and Command-I add and remove their markers
- [ ] A pasted screenshot becomes an Attachment, and its link is at the cursor
- [ ] Undo works for text, shortcuts and image links
- [ ] Text with a Bangla or Japanese input method is correct during composition
- [ ] The app does not change quotes or dashes automatically
- [ ] Typing stays fast in a Description of 5,000 lines

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Styles for Write mode

**Files:**
- Create: `Sources/ChhokBoardKit/Markdown/MarkdownStyler.swift`
- Test: `Tests/ChhokBoardKitTests/MarkdownStylerTests.swift`

**Interfaces:**
- Consumes: nothing
- Produces:

```swift
public enum MarkdownStyle: Equatable, Sendable { case heading(Int), bold, italic, strike, code, link, marker }
public struct StyledRange: Equatable, Sendable { public let range: NSRange; public let style: MarkdownStyle }
public enum MarkdownStyler { public static func ranges(in text: String) -> [StyledRange] }
```

- **Write the failing tests.** The helper `styled(_ text: String, _ style: MarkdownStyle) -> [String]` returns the parts of the text with that style.

```swift
@Test func stylesOneLine() {
    let text = "## A **bold** and *thin* `co**de**` ~~old~~ [site](https://a.b) ছক **বোর্ড**"
    #expect(styled(text, .heading(2)) == [text])
    #expect(styled(text, .bold) == ["bold", "বোর্ড"])
    #expect(styled(text, .italic) == ["thin"])
    #expect(styled(text, .code) == ["co**de**"])
    #expect(styled(text, .strike) == ["old"])
    #expect(styled(text, .link) == ["site"])
}

@Test func codeBlocksHaveNoOtherStyle() {
    let text = "```swift\n# no **heading**\n```\n- [ ] item\n> quote"
    #expect(styled(text, .heading(1)).isEmpty && styled(text, .bold).isEmpty)
    #expect(styled(text, .code) == ["# no **heading**"])
    #expect(styled(text, .marker) == ["```swift", "```", "- [ ] ", "> "])
}

@Test func isFastForLongText() {
    let text = String(repeating: "- a **bold** line with `code`\n", count: 5000)
    let time = ContinuousClock().measure { _ = MarkdownStyler.ranges(in: text) }
    #expect(time < .milliseconds(250))
}
```

- **Run `swift test --filter MarkdownStylerTests`.** Expected: FAIL.
- **Implement** with one pass over the lines and static `NSRegularExpression` values. Find code first, and skip its range for all other styles. All ranges are UTF-16 ranges, because `NSTextView` uses them. When only the debug build is slower than 250 milliseconds, measure with `swift test -c release`.
- **Run the test again.** Expected: PASS.

### Stage 2: Write mode

**Files:**
- Create: `Sources/ChhokBoardKit/Markdown/MarkdownEditing.swift`, `Sources/ChhokBoard/Views/MarkdownEditor.swift`, `Sources/ChhokBoard/Views/MarkdownTextView.swift`
- Test: `Tests/ChhokBoardKitTests/MarkdownEditingTests.swift`

**Interfaces:**
- Consumes: `MarkdownStyler`, `BoardModel.attach`
- Produces:

```swift
public struct TextEdit: Equatable, Sendable { public let range: NSRange; public let replacement: String; public let selection: NSRange }
public enum MarkdownEditing {
    public static func newLine(in text: String, selection: NSRange) -> TextEdit
    public static func wrap(_ marker: String, in text: String, selection: NSRange) -> TextEdit
    public static func image(_ attachment: Attachment, in text: String, selection: NSRange) -> TextEdit
}
struct MarkdownEditor: NSViewRepresentable { init(text: Binding<String>, onImage: @escaping (Data, String) async -> Attachment?) }
```

- **Write the failing tests.** The helper `apply(_ edit: TextEdit, to text: String) -> String` returns the new text.

| Function | Text, with `^` at the cursor | Result |
|---|---|---|
| `newLine` | `- [x] one^` | `- [x] one`, then `- [ ] ` on a new line |
| `newLine` | `  9. nine^` | `  9. nine`, then `  10. ` on a new line |
| `newLine` | `- one`, then `- ^` | `- one`, then an empty line |
| `newLine` | `plain^` | `plain`, then an empty line |
| `wrap("**")` | `a ^b^ c` (selected `b`) | `a **b** c`, with `b` selected |
| `wrap("**")` | `a **^b^** c` (selected `b`) | `a b c`, with `b` selected |
| `image` for `k7m2/x.png` | `text^` | `text`, then `![x](attachments/k7m2/x.png)` on a new line, then a line break |

- **Run `swift test --filter MarkdownEditingTests`.** Expected: FAIL. Implement. Expected: PASS.
- **Build `MarkdownTextView`,** a subclass of `NSTextView`.
  - Turn off smart quotes, smart dashes, automatic replacement and rich text. They change the file text.
  - Apply styles in `textDidChange` with `beginEditing` and `endEditing` on the text storage. Do nothing while `hasMarkedText()` is true.
  - Apply each `TextEdit` with `shouldChangeText`, `replaceCharacters` and `didChangeText`, so that Undo works.
  - Return calls `newLine`. Command-B and Command-I call `wrap` with `**` and `*`.
  - In `paste`, look for an image on the clipboard first, but only when the clipboard has no plain text. Call `onImage`, then insert `image` at the cursor. A drop of an image file does the same.
  - Change the text from outside only when it is different from the current text, and keep the selection inside the new length.
- **Make the editor grow with its text,** at least 240 points high, so that only the panel scrolls.
- **Test by hand.** Type `ছক বোর্ড` with the Bangla input source, use Undo 5 times, paste a screenshot, and paste plain text from Safari. Expected: no lost letters, and the image link is at the cursor.
