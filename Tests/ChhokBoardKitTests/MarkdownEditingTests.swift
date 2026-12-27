@testable import ChhokBoardKit
import Foundation
import Testing

@Suite struct MarkdownEditingTests {
    private struct Marked {
        let text: String
        let selection: NSRange

        init(_ marked: String) {
            let parts = marked.components(separatedBy: "^")
            let start = parts[0].utf16.count
            text = parts.joined()
            selection = NSRange(location: start, length: parts.count == 3 ? parts[1].utf16.count : 0)
        }
    }

    private func apply(_ edit: TextEdit, to text: String) -> String {
        (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    private func marked(_ edit: TextEdit, in text: String) -> String {
        let result = NSMutableString(string: apply(edit, to: text))
        guard edit.selection.location >= 0, edit.selection.upperBound <= result.length else {
            return "selection \(edit.selection) is outside \(result)"
        }
        if edit.selection.length > 0 { result.insert("^", at: edit.selection.upperBound) }
        result.insert("^", at: edit.selection.location)
        return result as String
    }

    private func newLine(_ start: String) -> String {
        let start = Marked(start)
        return marked(MarkdownEditing.newLine(in: start.text, selection: start.selection), in: start.text)
    }

    private func wrap(_ marker: String, _ start: String) -> String {
        let start = Marked(start)
        return marked(MarkdownEditing.wrap(marker, in: start.text, selection: start.selection), in: start.text)
    }

    @Test("T12-08 Return continues a list with the next marker", arguments: [
        ("- one^", "- one\n- ^"),
        ("* one^", "* one\n* ^"),
        ("1. one^", "1. one\n2. ^"),
        ("9. nine^", "9. nine\n10. ^"),
        ("- [ ] one^", "- [ ] one\n- [ ] ^"),
        ("- [x] one^", "- [x] one\n- [ ] ^"),
        ("  - one^", "  - one\n  - ^"),
        ("  9. nine^", "  9. nine\n  10. ^"),
        ("- ছক 😀^\nend", "- ছক 😀\n- ^\nend"),
    ])
    func continuesList(_ start: String, _ expected: String) {
        #expect(newLine(start) == expected)
    }

    @Test("T12-08 Return in plain text adds only a line break", arguments: [
        ("plain^", "plain\n^"),
        ("^", "\n^"),
        ("- one\n\nplain^", "- one\n\nplain\n^"),
    ])
    func plainLine(_ start: String, _ expected: String) {
        #expect(newLine(start) == expected)
    }

    @Test("T12-09 Return in an empty item ends the list", arguments: [
        ("- one\n- ^", "- one\n^"),
        ("1. one\n2. ^", "1. one\n^"),
        ("- [x] one\n- [ ] ^", "- [x] one\n^"),
        ("- one\n- ^\nend", "- one\n^\nend"),
    ])
    func endsList(_ start: String, _ expected: String) {
        #expect(newLine(start) == expected)
    }

    @Test("T12-10 Return in the middle of an item moves the rest to the new item", arguments: [
        ("- one^two", "- one\n- ^two"),
        ("9. one^two", "9. one\n10. ^two"),
        ("- [x] one^two", "- [x] one\n- [ ] ^two"),
        ("- one^two\n- three", "- one\n- ^two\n- three"),
    ])
    func splitsItem(_ start: String, _ expected: String) {
        #expect(newLine(start) == expected)
    }

    @Test("T12-11 Return in a code block adds no list marker", arguments: [
        ("```\n- one^\n```", "```\n- one\n^\n```"),
        ("```swift\n1. one^", "```swift\n1. one\n^"),
        ("```\ncode\n```\n- one^", "```\ncode\n```\n- one\n- ^"),
    ])
    func codeBlock(_ start: String, _ expected: String) {
        #expect(newLine(start) == expected)
    }

    @Test("T12-12 Bold and italic add their markers and keep the selection", arguments: [
        ("**", "a ^b^ c", "a **^b^** c"),
        ("*", "a ^b^ c", "a *^b^* c"),
        ("**", "a ^b^", "a **^b^**"),
        ("*", "a ^b^", "a *^b^*"),
        ("**", "😀 ^বোর্ড^ c", "😀 **^বোর্ড^** c"),
    ])
    func addsMarkers(_ marker: String, _ start: String, _ expected: String) {
        #expect(wrap(marker, start) == expected)
    }

    @Test("T12-12 Bold and italic remove their markers and keep the selection", arguments: [
        ("**", "a **^b^** c", "a ^b^ c"),
        ("*", "a *^b^* c", "a ^b^ c"),
        ("**", "a **^b^**", "a ^b^"),
        ("*", "a *^b^*", "a ^b^"),
    ])
    func removesMarkers(_ marker: String, _ start: String, _ expected: String) {
        #expect(wrap(marker, start) == expected)
    }

    @Test("T12-12 Bold and italic without a selection put the cursor between the markers", arguments: [
        ("**", "a ^ c", "a **^** c"),
        ("*", "a ^ c", "a *^* c"),
        ("**", "a ^", "a **^**"),
        ("*", "a ^", "a *^*"),
        ("**", "^", "**^**"),
    ])
    func wrapsCursor(_ marker: String, _ start: String, _ expected: String) {
        #expect(wrap(marker, start) == expected)
    }

    private func expectImage(_ start: String, _ expected: String) throws {
        let start = Marked(start)
        let url = URL(filePath: "/tmp/board/home/attachments/k7m2/x.png")
        let edit = MarkdownEditing.image(
            ChhokBoardKit.Attachment(name: "x.png", url: url), in: start.text, selection: start.selection
        )
        let result = apply(edit, to: start.text)
        #expect(result == expected)
        let link = (result as NSString).range(of: "![x](attachments/k7m2/x.png)")
        try #require(link.location != NSNotFound)
        #expect(edit.selection == NSRange(location: link.upperBound + 1, length: 0))
    }

    @Test("T12-13 An image link is on its own line", arguments: [
        ("text^", "text\n![x](attachments/k7m2/x.png)\n"),
        ("^", "![x](attachments/k7m2/x.png)\n"),
        ("^text", "![x](attachments/k7m2/x.png)\ntext"),
        ("one^two", "one\n![x](attachments/k7m2/x.png)\ntwo"),
        ("ছক 😀^two", "ছক 😀\n![x](attachments/k7m2/x.png)\ntwo"),
        ("one\n^", "one\n![x](attachments/k7m2/x.png)\n"),
    ])
    func imageLink(_ start: String, _ expected: String) throws {
        try expectImage(start, expected)
    }

    @Test("T12-22 Return before the marker adds an empty line above and keeps the item", arguments: [
        ("^- one", "\n^- one"),
        ("^1. one", "\n^1. one"),
        ("- one\n^- [x] two", "- one\n\n^- [x] two"),
    ])
    func beforeMarker(_ start: String, _ expected: String) {
        #expect(newLine(start) == expected)
    }

    @Test("T12-23 Return with selected text replaces the text", arguments: [
        ("- o^ne^", "- o\n- ^"),
        ("- o^n^e", "- o\n- ^e"),
        ("9. o^ne^", "9. o\n10. ^"),
        ("- [x] o^ne^", "- [x] o\n- [ ] ^"),
        ("pl^ai^n", "pl\n^n"),
    ])
    func replacesSelection(_ start: String, _ expected: String) {
        #expect(newLine(start) == expected)
    }

    @Test("T12-24 Italic on a bold word keeps the bold", arguments: [
        ("**^b^**", "***^b^***"),
        ("a **^বোর্ড^** c", "a ***^বোর্ড^*** c"),
    ])
    func italicOnBold(_ start: String, _ expected: String) {
        #expect(wrap("*", start) == expected)
    }

    @Test("T12-25 Bold and italic remove markers that are inside the selection", arguments: [
        ("**", "^**b**^", "^b^"),
        ("*", "^*b*^", "^b^"),
        ("**", "a ^**বোর্ড**^ c", "a ^বোর্ড^ c"),
    ])
    func removesSelectedMarkers(_ marker: String, _ start: String, _ expected: String) {
        #expect(wrap(marker, start) == expected)
    }

    @Test("T12-26 An image link replaces the selected text", arguments: [
        ("one^old^two", "one\n![x](attachments/k7m2/x.png)\ntwo"),
        ("^old^", "![x](attachments/k7m2/x.png)\n"),
        ("one^ছক 😀^", "one\n![x](attachments/k7m2/x.png)\n"),
    ])
    func imageReplacesSelection(_ start: String, _ expected: String) throws {
        try expectImage(start, expected)
    }

    @Test("T12-27 Bold and italic mark each line with text, and the shortcut again removes the markers", arguments: [
        ("**", "^one line\n^next", "**one line**\nnext", "one line"),
        ("*", "^one line\n^next", "*one line*\nnext", "one line"),
        ("**", "^one\n\ntwo^", "**one**\n\n**two**", "one**\n\n**two"),
        ("*", "^one\n\ntwo^", "*one*\n\n*two*", "one*\n\n*two"),
        ("**", "^- one\n- two^", "- **one**\n- **two**", "one**\n- **two"),
        ("*", "^- one\n- two^", "- *one*\n- *two*", "one*\n- *two"),
        ("**", "^- one^", "- **one**", "one"),
        ("**", "^1. one\n2. two\n^", "1. **one**\n2. **two**\n", "one**\n2. **two"),
        ("**", "^- [x] ছক 😀\n  - [ ] বোর্ড^", "- [x] **ছক 😀**\n  - [ ] **বোর্ড**", "ছক 😀**\n  - [ ] **বোর্ড"),
        ("**", "o^ne\ntw^o", "o**ne**\n**tw**o", "ne**\n**tw"),
    ])
    func wrapsEachLine(_ marker: String, _ start: String, _ expected: String, _ changed: String) throws {
        let start = Marked(start)
        let edit = MarkdownEditing.wrap(marker, in: start.text, selection: start.selection)
        let result = apply(edit, to: start.text)
        try #require(result == expected)
        let words = (result as NSString).range(of: changed)
        try #require(edit.selection.upperBound <= result.utf16.count)
        #expect(NSUnionRange(edit.selection, words) == edit.selection, "The selection does not cover the changed text")
        let again = MarkdownEditing.wrap(marker, in: result, selection: edit.selection)
        #expect(apply(again, to: result) == start.text)
    }

    @Test("T12-28 Bold and italic on a selection with marked words leave no loose markers", arguments: [
        ("**", "^**a** and **b**^", "**a and b**"),
        ("*", "^*a* and *b*^", "*a and b*"),
    ])
    func joinsMarkedWords(_ marker: String, _ start: String, _ expected: String) {
        let start = Marked(start)
        let edit = MarkdownEditing.wrap(marker, in: start.text, selection: start.selection)
        #expect(apply(edit, to: start.text) == expected)
    }
}
