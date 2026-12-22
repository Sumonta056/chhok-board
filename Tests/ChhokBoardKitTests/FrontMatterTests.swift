import ChhokBoardKit
import Foundation
import Testing

@Suite struct FrontMatterTests {
    private func bytes(_ text: String) -> [UInt8] {
        Array(text.utf8)
    }

    @Test("T01-01 A header without changes is written byte for byte", arguments: [
        "---\ntitle: A\n---\n\nBody\n",
        "---\ntitle: A\n---\nBody without an empty line before it\n",
        "---\ntitle: A\n---\n\nNo line end at the end",
        "---\ntitle: A\n---\n\n\n\nMore empty lines\n\n\n",
        "---\ntitle: A\n---\n",
        "---\ntitle: A\n---",
        "---\ntitle: A\n---\n\n",
        "---\n---\n",
        "---\r\ntitle: A\r\n---\r\n\r\nBody\r\n",
        "---\ntitle:   'Odd  spaces'  \ntags: [ a,b ,  \"c\" ]\nlist:\n    - x\n    - 'y'\n\nlast: \"1\"\n---\n\nBody\n",
        "---\ntitle: \u{09DC} \u{09A1}\u{09BC} caf\u{E9} cafe\u{301}\n---\n\n\u{09DC} \u{09A1}\u{09BC}\n",
    ])
    func unchangedTextIsTheSame(_ text: String) throws {
        #expect(try bytes(FrontMatter(text: text).text) == bytes(text))
    }

    @Test("T01-01 A new header has an empty line before a body")
    func newHeaderText() {
        var matter = FrontMatter()
        matter.set("title", to: .scalar("A"))
        #expect(matter.text == "---\ntitle: A\n---\n")
        matter.body = "Body\n"
        #expect(matter.text == "---\ntitle: A\n---\n\nBody\n")
    }

    @Test("T01-02 T01-03 T01-06 Only the key that is set changes")
    func changesOnlyTheKeyThatIsSet() throws {
        let text = "---\n# made by hand\ntitle: Old\nextra:\n  deep: |\n    a\n    b\n---\n\nBody\n---\nmore\n"
        var matter = try FrontMatter(text: text)
        #expect(matter.text == text)
        #expect(matter.body == "Body\n---\nmore\n")
        matter.set("title", to: .scalar("New"))
        #expect(bytes(matter.text) == bytes(text.replacingOccurrences(of: "Old", with: "New")))
    }

    @Test("T01-02 All lines of a list change, and its neighbors stay")
    func replacesAListWithManyLines() throws {
        var matter = try FrontMatter(text: "---\ntitle:  'A'\nchecklist:\n  - one\n  - two\nowner:   me\n---\n\nBody\n")
        matter.set("checklist", to: .block(["three"]))
        #expect(matter["checklist"] == .list(["three"]))
        let lines = matter.text.components(separatedBy: "\n")
        #expect(lines.first { $0.hasPrefix("title") } == "title:  'A'")
        #expect(lines.first { $0.hasPrefix("owner") } == "owner:   me")
        #expect(!matter.text.contains("one"))
        #expect(!matter.text.contains("two"))
        #expect(matter.body == "Body\n")
    }

    @Test("T01-02 A new key goes at the end of the header")
    func addsANewKeyAtTheEnd() throws {
        var matter = try FrontMatter(text: "---\ntitle: A\nowner: me\n---\n\nBody\n")
        matter.set("status", to: .scalar("Done"))
        #expect(matter.text == "---\ntitle: A\nowner: me\nstatus: Done\n---\n\nBody\n")
    }

    @Test("T01-02 A key that is removed takes only its own lines")
    func removesAKey() throws {
        var matter = try FrontMatter(text: "---\ntitle: A\ntags:\n  - x\n  - y\nowner: me\n---\n\nBody\n")
        matter.set("tags", to: nil)
        #expect(matter["tags"] == nil)
        #expect(matter.text == "---\ntitle: A\nowner: me\n---\n\nBody\n")
        matter.set("missing", to: nil)
        #expect(matter.text == "---\ntitle: A\nowner: me\n---\n\nBody\n")
    }

    @Test("T01-02 A key is not confused with a longer key")
    func keysMatchExactly() throws {
        var matter = try FrontMatter(text: "---\ntitle2: B\ntitle: A\n---\n")
        matter.set("title", to: .scalar("C"))
        #expect(matter.text == "---\ntitle2: B\ntitle: C\n---\n")
        #expect(matter["titl"] == nil)
    }

    @Test("T01-03 A comment after the key that is set stays")
    func keepsACommentAfterAChangedKey() throws {
        let text = "---\ntitle: Old\n# written by the person\nowner: me\n---\n\nBody\n"
        var matter = try FrontMatter(text: text)
        matter.set("title", to: .scalar("New"))
        #expect(matter.text == text.replacingOccurrences(of: "Old", with: "New"))
    }

    @Test("T01-03 Values of other YAML forms are given as raw text", arguments: ["{a: 1, b: 2}", "&anchor text"])
    func givesRawText(_ raw: String) throws {
        let text = "---\nextra: \(raw)\ntitle: Old\n---\n"
        var matter = try FrontMatter(text: text)
        #expect(matter["extra"] == .scalar(raw))
        matter.set("title", to: .scalar("New"))
        #expect(matter.text == text.replacingOccurrences(of: "Old", with: "New"))
    }

    @Test("T01-04 Windows line ends stay")
    func keepsWindowsLineEnds() throws {
        let text = "---\r\ntitle: A\r\n---\r\n\r\nOne\r\nTwo\r\n"
        var matter = try FrontMatter(text: text)
        #expect(matter["title"] == .scalar("A"))
        #expect(matter.body == "One\nTwo\n")
        matter.set("title", to: .scalar("B"))
        #expect(bytes(matter.text) == bytes(text.replacingOccurrences(of: ": A", with: ": B")))
    }

    @Test("T01-04 New keys, lists and body text get Windows line ends")
    func writesWindowsLineEnds() throws {
        var matter = try FrontMatter(text: "---\r\ntitle: A\r\ntags:\r\n  - x\r\n---\r\n\r\nOne\r\n")
        #expect(matter["tags"] == .list(["x"]))
        matter.set("checklist", to: .block(["one", "two"]))
        matter.body = "Three\nFour\n"
        let written = bytes(matter.text)
        let breaks = written.indices.filter { written[$0] == 10 }
        #expect(breaks.allSatisfy { $0 > 0 && written[$0 - 1] == 13 })
        #expect(written.filter { $0 == 13 }.count == breaks.count)
        let again = try FrontMatter(text: matter.text)
        #expect(again["checklist"] == .list(["one", "two"]))
        #expect(again.body == "Three\nFour\n")
    }

    @Test("T01-05 A byte order mark at the start is ignored", arguments: ["\n", "\r\n"])
    func ignoresAByteOrderMark(_ lineEnd: String) throws {
        let text = "\u{FEFF}" + ["---", "title: A", "---", "", "Body", ""].joined(separator: lineEnd)
        let matter = try FrontMatter(text: text)
        #expect(matter["title"] == .scalar("A"))
        #expect(matter.body == "Body\n")
    }

    @Test("T01-06 A line of three dashes stays in the body", arguments: [
        "---\n", "---\nfirst\n", "One\n\n---\n\nTwo\n---\n", "```\n---\ntitle: not a header\n---\n```\n",
    ])
    func keepsDashesInTheBody(_ body: String) throws {
        let text = "---\ntitle: Old\n---\n\n" + body
        var matter = try FrontMatter(text: text)
        #expect(matter.body == body)
        #expect(matter["title"] == .scalar("Old"))
        matter.set("title", to: .scalar("New"))
        #expect(matter.text == "---\ntitle: New\n---\n\n" + body)
    }

    @Test("T01-07 A value is the same after write and read", arguments: [
        "Fix: the bug", "a #tag", "\"quoted\"", "back\\slash", "ছক বোর্ড", " space ", "- dash", "[x]", "true", "",
        "ends with:", "#start", "'single'", "it's", "a \"b\" c", "\\n", "ends with\\", "two\nlines", "~", "null",
        "no", "a, b", "a]b", "{a}", "| pipe", "> more", "@me", "50%", "https://example.com/a#b", "---",
        "ছক: বোর্ড #১", "\u{09BE}", "\u{09DC} \u{09A1}\u{09BC}",
    ])
    func scalarSurvives(_ value: String) throws {
        var matter = FrontMatter()
        matter.set("title", to: .scalar(value))
        matter.set("tags", to: .list([value, "b, c"]))
        matter.set("checklist", to: .block([value]))
        let again = try FrontMatter(text: matter.text)
        #expect(again["title"] == .scalar(value))
        #expect(again["tags"] == .list([value, "b, c"]))
        #expect(again["checklist"] == .list([value]))
        if case .scalar(let found) = again["title"] {
            #expect(bytes(found) == bytes(value))
        }
    }

    @Test("T01-07 Only a value that needs quotes gets them", arguments: [
        ("Plain text", "Plain text"), ("09:00", "09:00"), ("ছক বোর্ড", "ছক বোর্ড"),
        ("Fix: the bug", "\"Fix: the bug\""), ("true", "\"true\""), ("", "\"\""),
        ("- \"a\\b\"", "\"- \\\"a\\\\b\\\"\""), ("a\nb", "\"a\\nb\""),
    ])
    func quotesOnlyWhenNecessary(_ value: String, _ written: String) {
        var matter = FrontMatter()
        matter.set("title", to: .scalar(value))
        #expect(matter.text == "---\ntitle: \(written)\n---\n")
    }

    @Test("T01-08 Both list styles give the same values")
    func readsBothListStyles() throws {
        let matter = try FrontMatter(text: "---\na: [x, 'y z']\nb:\n- x\n- \"y z\"\nc: []\n---\n")
        #expect(matter["a"] == .list(["x", "y z"]))
        #expect(matter["b"] == .list(["x", "y z"]))
        #expect(matter["c"] == .list([]))
    }

    @Test("T01-08 A comma in a list value does not split it", arguments: [
        "[x, \"b, c\"]", "[x, 'b, c']", "[ x ,  \"b, c\" ]", "\n  - x\n  - b, c", "\n- x\n- \"b, c\"", "\n    - 'x'\n    - 'b, c'",
    ])
    func readsAListValueWithAComma(_ list: String) throws {
        let matter = try FrontMatter(text: "---\ntags: \(list)\ntitle: A\n---\n")
        #expect(matter["tags"] == .list(["x", "b, c"]))
        #expect(matter["title"] == .scalar("A"))
    }

    @Test("T01-08 An empty list is the same after write and read")
    func emptyListSurvives() throws {
        var matter = FrontMatter()
        matter.set("tags", to: .list([]))
        #expect(try FrontMatter(text: matter.text)["tags"] == .list([]))
    }

    @Test("T01-09 Broken headers give their own errors")
    func reportsBrokenHeaders() {
        #expect(throws: FormatError.missingHeader) { try FrontMatter(text: "Hello") }
        #expect(throws: FormatError.missingHeader) { try FrontMatter(text: "title: A\n---\n") }
        #expect(throws: FormatError.unclosedHeader) { try FrontMatter(text: "---\ntitle: A\n") }
        #expect(throws: FormatError.unclosedHeader) { try FrontMatter(text: "---") }
        #expect(throws: FormatError.badLine(2)) { try FrontMatter(text: "---\nno colon here\n---\n") }
    }

    @Test("T01-09 The line number counts from the start of the file", arguments: ["\n", "\r\n"])
    func reportsTheLineNumber(_ lineEnd: String) {
        let lines = ["---", "# note", "title: A", "tags:", "  - x", "", "no colon here", "---", ""]
        #expect(throws: FormatError.badLine(7)) { try FrontMatter(text: lines.joined(separator: lineEnd)) }
    }

    @Test("T01-10 An empty file is an error, and a file with only a header has an empty body")
    func readsEmptyFiles() throws {
        #expect(throws: FormatError.missingHeader) { try FrontMatter(text: "") }
        #expect(try FrontMatter(text: "---\ntitle: A\n---\n").body == "")
        #expect(try FrontMatter(text: "---\ntitle: A\n---").body == "")
        #expect(try FrontMatter(text: "---\ntitle: A\n---\n\n").body == "")
    }

    @Test("T01-46 Line ends and tabs in a value are the same after write and read", arguments: [
        "a\r\nb", "a\rb", "a\tb", "\r\n", "\r", "\t", "\ta", "a\t", "a\r", "a\n\r\nb\r", "a:\tb", "a\t#b",
    ])
    func controlCharactersSurvive(_ value: String) throws {
        var matter = FrontMatter()
        matter.set("title", to: .scalar(value))
        matter.set("tags", to: .list([value, "b"]))
        matter.set("checklist", to: .block([value]))
        matter.set("owner", to: .scalar("me"))
        #expect(!bytes(matter.text).contains(13))
        let again = try FrontMatter(text: matter.text)
        #expect(again["title"] == .scalar(value))
        #expect(again["tags"] == .list([value, "b"]))
        #expect(again["checklist"] == .list([value]))
        #expect(again["owner"] == .scalar("me"))
    }

    @Test("T01-47 A byte order mark stays in a saved file", arguments: ["\n", "\r\n"])
    func keepsAByteOrderMark(_ lineEnd: String) throws {
        let text = "\u{FEFF}" + ["---", "title: Old", "---", "", "Body", ""].joined(separator: lineEnd)
        var matter = try FrontMatter(text: text)
        #expect(bytes(matter.text) == bytes(text))
        matter.set("title", to: .scalar("New"))
        #expect(bytes(matter.text) == bytes(text.replacingOccurrences(of: "Old", with: "New")))
    }

    @Test("T01-48 Mixed line ends stay when one key changes", arguments: [
        "---\ntitle: Old\nowner: me\r\ntags:\r\n  - x\n---\r\n\nOne\r\nTwo\nThree\r\n",
        "---\r\ntitle: Old\r\nowner: me\ntags:\n  - x\r\n---\n\r\nOne\nTwo\r\nThree",
    ])
    func keepsMixedLineEnds(_ text: String) throws {
        var matter = try FrontMatter(text: text)
        #expect(bytes(matter.text) == bytes(text))
        #expect(matter["owner"] == .scalar("me"))
        #expect(matter["tags"] == .list(["x"]))
        #expect(matter.body.hasPrefix("One\nTwo\nThree"))
        matter.set("title", to: .scalar("New"))
        #expect(bytes(matter.text) == bytes(text.replacingOccurrences(of: "Old", with: "New")))
    }

    @Test("T01-48 A new line gets the line end of the first line", arguments: [("\n", "\r\n"), ("\r\n", "\n")])
    func newLinesFollowTheFirstLine(_ first: String, _ other: String) throws {
        let start = "---" + first + "title: A" + other
        let end = "---" + other + other + "One" + other + "Two" + first
        var matter = try FrontMatter(text: start + end)
        matter.set("status", to: .scalar("Done"))
        #expect(bytes(matter.text) == bytes(start + "status: Done" + first + end))
    }

    @Test("T01-49 The second use of a key is a bad line", arguments: [
        ("---\ntitle: A\ntitle: B\n---\n", 3),
        ("---\r\ntitle: A\r\ntags:\r\n  - x\r\n# note\r\ntitle: A\r\n---\r\n", 6),
    ])
    func refusesTheSameKeyTwice(_ text: String, _ line: Int) {
        #expect(throws: FormatError.badLine(line)) { try FrontMatter(text: text) }
    }

    @Test("T01-49 The same word in a deeper level or in the body is not a second key")
    func allowsTheSameWordInOtherPlaces() throws {
        let text = "---\ntitle: A\nextra:\n  title: B\n---\n\ntitle: C\n"
        let matter = try FrontMatter(text: text)
        #expect(matter["title"] == .scalar("A"))
        #expect(matter.text == text)
    }

    @Test("T01-50 A key without a value reads as empty text", arguments: [
        "---\ntitle:\nowner: me\n---\n", "---\ntitle: \nowner: me\n---\n", "---\r\ntitle:\r\nowner: me\r\n---\r\n",
    ])
    func readsAKeyWithoutAValue(_ text: String) throws {
        let matter = try FrontMatter(text: text)
        #expect(matter["title"] == .scalar(""))
        #expect(matter["owner"] == .scalar("me"))
        #expect(bytes(matter.text) == bytes(text))
    }

    @Test("T01-50 An empty block list is written as an empty inline list")
    func writesAnEmptyBlockList() throws {
        var matter = try FrontMatter(text: "---\ntitle: A\nchecklist:\n  - one\n---\n")
        matter.set("checklist", to: .block([]))
        #expect(matter.text == "---\ntitle: A\nchecklist: []\n---\n")
        #expect(try FrontMatter(text: matter.text)["checklist"] == .list([]))
    }

    @Test("T01-51 A comment after a value is not part of the value", arguments: [
        ("A # note", FrontMatter.Value.scalar("A")),
        ("\"A # b\" # note", .scalar("A # b")),
        ("'A # b' # note", .scalar("A # b")),
        ("C#", .scalar("C#")),
        ("[a, b] # note", .list(["a", "b"])),
        ("[a, \"b # c\"] # note, more]", .list(["a", "b # c"])),
        ("[] # note", .list([])),
    ])
    func readsAValueBeforeAComment(_ written: String, _ value: FrontMatter.Value) throws {
        let text = "---\nkey: \(written)\ntitle: Old\n---\n"
        var matter = try FrontMatter(text: text)
        #expect(matter["key"] == value)
        matter.set("title", to: .scalar("New"))
        #expect(matter.text == text.replacingOccurrences(of: "Old", with: "New"))
    }

    @Test("T01-52 Two single quotes in a value with single quotes are one")
    func readsDoubledSingleQuotes() throws {
        let matter = try FrontMatter(text: "---\ntitle: 'it''s'\na: ['it''s', 'it''s, too', b]\nb:\n  - 'it''s'\n  - b\n---\n")
        #expect(matter["title"] == .scalar("it's"))
        #expect(matter["a"] == .list(["it's", "it's, too", "b"]))
        #expect(matter["b"] == .list(["it's", "b"]))
    }

    @Test("T01-53 A key without a space after the colon is a bad line")
    func refusesAKeyWithoutASpace() {
        #expect(throws: FormatError.badLine(3)) { try FrontMatter(text: "---\nowner: me\ntitle:A\n---\n") }
    }

    @Test("T01-53 A closing line with spaces at the end closes the header", arguments: [
        "---\ntitle: Old\n--- \n\nBody\n", "---\ntitle: Old\n---   \n\nBody\n", "---\r\ntitle: Old\r\n--- \r\n\r\nBody\r\n",
    ])
    func acceptsSpacesAfterTheClosingLine(_ text: String) throws {
        var matter = try FrontMatter(text: text)
        #expect(matter.body == "Body\n")
        #expect(bytes(matter.text) == bytes(text))
        matter.set("title", to: .scalar("New"))
        #expect(bytes(matter.text) == bytes(text.replacingOccurrences(of: "Old", with: "New")))
    }

    @Test("T01-54 An open header is reported before a line without a colon", arguments: ["\n", "\r\n"])
    func reportsAnOpenHeaderFirst(_ lineEnd: String) {
        let lines = ["---", "title: A", "", "Text without a colon", ""]
        #expect(throws: FormatError.unclosedHeader) { try FrontMatter(text: lines.joined(separator: lineEnd)) }
    }

    @Test("T01-55 The first body gets one empty line before it", arguments: [
        ("---\ntitle: A\n---\n", "\n"), ("---\ntitle: A\n---", "\n"), ("---\ntitle: A\n---\n\n", "\n"),
        ("---\r\ntitle: A\r\n---\r\n", "\r\n"), ("---\r\ntitle: A\r\n---", "\r\n"),
    ])
    func addsAnEmptyLineBeforeTheFirstBody(_ text: String, _ lineEnd: String) throws {
        var matter = try FrontMatter(text: text)
        matter.body = "Body\n"
        let expected = ["---", "title: A", "---", "", "Body", ""].joined(separator: lineEnd)
        #expect(bytes(matter.text) == bytes(expected))
        #expect(try FrontMatter(text: matter.text).body == "Body\n")
    }

    @Test("A body that starts with an empty line is the same after write and read", arguments: [
        ("---\ntitle: A\n---\nOld\n", "---\ntitle: A\n---\n\n\nNew\n"),
        ("---\r\ntitle: A\r\n---\r\nOld\r\n", "---\r\ntitle: A\r\n---\r\n\r\n\r\nNew\r\n"),
    ])
    func keepsAnEmptyLineAtTheStartOfTheBody(_ text: String, _ expected: String) throws {
        var matter = try FrontMatter(text: text)
        matter.body = "\nNew\n"
        #expect(bytes(matter.text) == bytes(expected))
        #expect(try FrontMatter(text: matter.text).body == "\nNew\n")
    }

    @Test("A changed line keeps its own line end", arguments: [("\n", "\r\n"), ("\r\n", "\n")])
    func aChangedLineKeepsItsLineEnd(_ first: String, _ own: String) throws {
        let text = "---" + first + "title: Old" + own + "owner: me" + first + "---" + first
        var matter = try FrontMatter(text: text)
        matter.set("title", to: .scalar("New"))
        #expect(bytes(matter.text) == bytes(text.replacingOccurrences(of: "Old", with: "New")))
    }

    @Test("A number sign in text of many lines is not a comment that stays", arguments: ["|", ">", "|-", ">+"])
    func replacesTextWithANumberSign(_ style: String) throws {
        let text = "---\nnote: \(style)\n  One\n  # two\n  Three\n  # four\n# comment\ntitle: A\n---\n"
        var matter = try FrontMatter(text: text)
        #expect(matter["note"] == .scalar("\(style)\n  One\n  # two\n  Three\n  # four"))
        matter.set("note", to: .scalar("New"))
        #expect(matter.text == "---\nnote: New\n# comment\ntitle: A\n---\n")
    }

    @Test("Text after a closing quote is not cut off", arguments: ["\"A\" b", "'A' b", "\"A\"b", "\"A\"# b"])
    func keepsTextAfterAClosingQuote(_ written: String) throws {
        #expect(try FrontMatter(text: "---\ntitle: \(written)\n---\n")["title"] == .scalar(written))
    }

    @Test("A list inside a list is not a flat list", arguments: [
        "\n  - a\n    - b", "\n  - a\n  -\n    - b", "\n- a\n  - b", "\n    - a\n  - b",
    ])
    func refusesAListInAList(_ list: String) throws {
        let text = "---\ntags:\(list)\ntitle: Old\n---\n"
        var matter = try FrontMatter(text: text)
        #expect(matter["tags"] == .scalar(list))
        matter.set("title", to: .scalar("New"))
        #expect(matter.text == text.replacingOccurrences(of: "Old", with: "New"))
    }

    @Test("A comment with an indent below a removed key does not become text of the key above it")
    func keepsACommentBelowARemovedKey() throws {
        var matter = try FrontMatter(text: "---\nnote: |\n  One\ntags:\n  - x\n  # two\ntitle: A\n---\n")
        matter.set("tags", to: nil)
        #expect(matter.text == "---\nnote: |\n  One\n# two\ntitle: A\n---\n")
        #expect(try FrontMatter(text: matter.text)["note"] == .scalar("|\n  One"))
    }

    @Test("T01-125 Escapes in double quotes are read as a value, in an inline list and in a block list", arguments: [
        (#"\0"#, "\0"), (#"\a"#, "\u{7}"), (#"\b"#, "\u{8}"), (#"\t"#, "\t"), (#"\n"#, "\n"), (#"\v"#, "\u{B}"),
        (#"\f"#, "\u{C}"), (#"\r"#, "\r"), (#"\e"#, "\u{1B}"), (#"\""#, "\""), (#"\/"#, "/"), (#"\\"#, "\\"),
        (#"\N"#, "\u{85}"), (#"\_"#, "\u{A0}"), (#"\L"#, "\u{2028}"), (#"\P"#, "\u{2029}"), (#"\ "#, " "),
        (#"\xE9"#, "\u{E9}"), (#"\xe9"#, "\u{E9}"), (#"\x41"#, "A"), (#"\u0995"#, "ক"), (#"\u2014"#, "—"),
        (#"\u00E9"#, "\u{E9}"), (#"cafe\u0301"#, "cafe\u{301}"), (#"\uFFFF"#, "\u{FFFF}"),
        (#"\ud83d\ude00"#, "😀"), (#"\uD83D\uDE00"#, "😀"), (#"\uDBFF\uDFFF"#, "\u{10FFFF}"),
        (#"\U0001F600"#, "😀"), (#"\U0001f600"#, "😀"), (#"\U0010FFFF"#, "\u{10FFFF}"),
        (#"\u09950"#, "ক0"), (#"\x411"#, "A1"), (#"\\u0995"#, "\\u0995"), (#"\\\u0995"#, "\\ক"),
        (#"\u0022, \u005D # \u005C"#, "\", ] # \\"), (#"\u099b\u0995 \u2014 \ud83d\ude00!"#, "ছক — 😀!"),
    ])
    func readsEscapes(_ written: String, _ expected: String) throws {
        let quoted = "\"<\(written)>\""
        let value = "<\(expected)>"
        let text = "---\na: \(quoted) # note\nb: [\(quoted), x] # note\nc:\n  - \(quoted) # note\n  - x\ntitle: Old\n---\n"
        var matter = try FrontMatter(text: text)
        #expect(matter["b"] == .list([value, "x"]))
        #expect(matter["c"] == .list([value, "x"]))
        guard case .scalar(let found) = matter["a"] else { return #expect(Bool(false), "No text for a") }
        #expect(bytes(found) == bytes(value))
        matter.set("title", to: .scalar("New"))
        #expect(bytes(matter.text) == bytes(text.replacingOccurrences(of: "Old", with: "New")))
    }

    @Test("T01-125 A backslash in single quotes or without quotes is plain text", arguments: [#"'\u0995 \q'"#, #"\u0995 \q"#])
    func keepsABackslashWithoutDoubleQuotes(_ written: String) throws {
        let matter = try FrontMatter(text: "---\na: \(written)\nb: [\(written)]\nc:\n  - \(written)\n---\n")
        #expect(matter["a"] == .scalar(#"\u0995 \q"#))
        #expect(matter["b"] == .list([#"\u0995 \q"#]))
        #expect(matter["c"] == .list([#"\u0995 \q"#]))
    }

    @Test("T01-126 A block list with an entry in quotes that cannot be read is not a list", arguments: brokenQuotes)
    func givesNoListForBrokenQuotes(_ entry: String) throws {
        let text = "---\nlinks:\n  - One\n  - \(entry)\ntitle: Old\n---\n"
        var matter = try FrontMatter(text: text)
        #expect(matter["links"] == .scalar("\n  - One\n  - \(entry)"))
        matter.set("title", to: .scalar("New"))
        #expect(bytes(matter.text) == bytes(text.replacingOccurrences(of: "Old", with: "New")))
    }

    @Test("T01-128 A block list entry that starts with a check box is plain text", arguments: [
        "[ ] Fix bug #12 now", "[x] Fix bug #12 now", "[X] Fix bug #12 now", "[ ] One # two", "[ ] # two", "[ ]", "[x]", "[ ] \"One\" # two",
    ])
    func keepsTheTextAfterACheckBox(_ entry: String) throws {
        let matter = try FrontMatter(text: "---\nlist:\n  - \(entry)\n  - Two\ntitle: A\n---\n")
        #expect(matter["list"] == .list([entry, "Two"]))
    }

    @Test("T01-51 T01-95 T01-128 A comment after another block list entry is not part of it", arguments: [
        ("One # two", "One"), ("One [ ] # two", "One [ ]"), ("\"[ ] One # two\" # three", "[ ] One # two"),
        ("'[ ] One # two' # three", "[ ] One # two"), ("*One* # two", "*One*"), ("&One # two", "&One"), ("C# #", "C#"),
    ])
    func readsABlockListEntryBeforeAComment(_ entry: String, _ expected: String) throws {
        let matter = try FrontMatter(text: "---\nlist:\n  - \(entry)\n  - Two\n---\n")
        #expect(matter["list"] == .list([expected, "Two"]))
    }

    @Test("T01-128 An entry that starts with a star or an ampersand is plain text", arguments: ["*", "&", "*One*", "&One two", "* One"])
    func readsStarsAsText(_ entry: String) throws {
        #expect(try FrontMatter(text: "---\nlist:\n  - \(entry)\n---\n")["list"] == .list([entry]))
    }

    @Test("T01-129 A comment after a bracket that is not a check box is not part of the entry", arguments: [
        ("[a, b] # two", "[a, b]"), ("[WIP] One # two", "[WIP] One"), ("[WIP] C# #12", "[WIP] C#"), ("[x # two", "[x"),
        ("[ ]One # two", "[ ]One"), ("[xx] One # two", "[xx] One"), ("[] One # two", "[] One"), ("[WIP] One", "[WIP] One"),
    ])
    func readsABracketBeforeAComment(_ entry: String, _ expected: String) throws {
        let matter = try FrontMatter(text: "---\nlist:\n  - \(entry)\n  - Two\n---\n")
        #expect(matter["list"] == .list([expected, "Two"]))
    }

    @Test("T01-132 Text after a part in quotes makes a block list entry plain text", arguments: [
        (#"Fix: "Save" button does nothing"#, #"Fix: "Save" button does nothing"#),
        ("Rename: 'Done' to 'Closed'", "Rename: 'Done' to 'Closed'"),
        (#"Fix:  "Save" x"#, #"Fix:  "Save" x"#),
        (#"Fix: "Save" button # note"#, #"Fix: "Save" button"#),
        (#"Fix: "Save"x"#, #"Fix: "Save"x"#),
        ("Fix: 'it''s' here", "Fix: 'it''s' here"),
        (#"Open: "C:\Users" first"#, #"Open: "C:\Users" first"#),
        (#"[ ] text: "One""#, #"[ ] text: "One""#),
        (#"[x] Fix: "Save #12" button"#, #"[x] Fix: "Save #12" button"#),
    ])
    func keepsTextAroundQuotes(_ entry: String, _ expected: String) throws {
        let matter = try FrontMatter(text: "---\nlist:\n  - \(entry)\n  - Two\n---\n")
        #expect(matter["list"] == .list([expected, "Two"]))
    }

    @Test("T01-133 A block list with a key and only a part in quotes, or an open quote, is not a list", arguments: [
        #"text:  "Fix bug #12 now""#, #"Fix: "Save #12" button"#, #"text: "One"#, #"text: "One""#, "text:  'One' # note",
        "text:   'One'", "text: \t\"One\"", "Fix: 'Save #12' button", "text: 'it''s'", #"text: "C:\q""#,
    ])
    func givesNoListForAKeyWithQuotes(_ entry: String) throws {
        let text = "---\nlinks:\n  - One\n  - \(entry)\ntitle: Old\n---\n"
        var matter = try FrontMatter(text: text)
        #expect(matter["links"] == .scalar("\n  - One\n  - \(entry)"))
        matter.set("title", to: .scalar("New"))
        #expect(bytes(matter.text) == bytes(text.replacingOccurrences(of: "Old", with: "New")))
    }

    @Test("T01-131 A control character is written as an escape and is the same after a read", arguments: controlCharacters)
    func escapesControlCharacters(_ scalar: Unicode.Scalar) throws {
        for value in ["\(scalar)", "a\(scalar)b", "\(scalar)12", "ক\(scalar)", "C:\\\(scalar)\"\(scalar)"] {
            var matter = FrontMatter()
            matter.set("title", to: .scalar(value))
            matter.set("tags", to: .list([value, "b"]))
            matter.set("checklist", to: .block([value, "b"]))
            let isRaw = { (found: Unicode.Scalar) in found != "\n" && found.properties.generalCategory == .control }
            #expect(!matter.text.unicodeScalars.contains(where: isRaw))
            #expect(matter.text.hasPrefix("---\ntitle: \""))
            let again = try FrontMatter(text: matter.text)
            #expect(again["tags"] == .list([value, "b"]))
            #expect(again["checklist"] == .list([value, "b"]))
            guard case .scalar(let found) = again["title"] else { return #expect(Bool(false), "No text for title") }
            #expect(bytes(found) == bytes(value))
        }
    }
}

let controlCharacters = (Array(0...0x1F) + Array(0x7F...0x9F)).filter { ![9, 10, 13].contains($0) }
    .compactMap { Unicode.Scalar(UInt32($0)) }

let brokenQuotes = [
    #""One \q""#, #""\'""#, #""\x4""#, #""\xG1""#, #""\x+1""#, #""\u099""#, #""\u099G""#, #""\u+995""#, #""\u-001""#,
    #""\U0001F60""#, #""\U00110000""#, #""\U0000D83D""#, #""\UFFFFFFFF""#,
    #""\ud83d""#, #""\ud83d One""#, #""\ude00""#, #""\ude00\ud83d""#, #""\ud83d\u0995""#, #""\ud83d\ud83d""#, #""\ud83d\n""#, #""\ud83d\ude0""#, #""\ud83d\uffff""#,
    #""One"#, "\"", #""One\"#, #""One\""#, "'One", "'", "'One''", #""One" two"#, #""One"two"#, "\"One\"# two", "'One' two", #""One" "two""#,
]
