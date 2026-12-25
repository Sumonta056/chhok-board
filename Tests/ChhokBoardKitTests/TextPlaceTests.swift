import ChhokBoardKit
import Testing

private struct Marked: CustomTestStringConvertible {
    let testDescription: String
    let text: String
    let selection: Range<Int>

    init(_ marked: String) {
        testDescription = marked.debugDescription
        let parts = marked.split(separator: "‸", omittingEmptySubsequences: false).map(String.init)
        precondition(parts.count == 2 || parts.count == 3)
        text = parts.joined()
        let start = parts[0].utf16.count
        selection = start..<(parts.count == 3 ? start + parts[1].utf16.count : start)
    }
}

private struct Move: CustomTestStringConvertible {
    let old: Marked
    let new: [Marked]

    init(_ old: String, _ new: String...) {
        self.old = Marked(old)
        self.new = new.map(Marked.init)
        precondition(Set(self.new.map(\.text)).count == 1)
    }

    var testDescription: String { "\(old.testDescription) to \(new.map(\.testDescription).joined(separator: " or "))" }
}

private func edges(of text: String) -> Set<Int> {
    Set((text.indices + [text.endIndex]).map { $0.utf16Offset(in: text) })
}

private func check(_ move: Move, sourceLocation: SourceLocation = #_sourceLocation) {
    let result = TextPlace.moved(move.old.selection, from: move.old.text, to: move.new[0].text)
    #expect(move.new.map(\.selection).contains(result), sourceLocation: sourceLocation)
}

@Suite(.timeLimit(.minutes(1))) struct TextPlaceTests {
    @Test("T05-47 The cursor stays beside the same text when a line is added", arguments: [
        Move("One\nTw‸o", "One\nTw‸o\nThree"),
        Move("One\nTwo‸", "One\nTwo‸\nThree"),
        Move("On‸e\nTwo", "Zero\nOn‸e\nTwo"),
        Move("‸One\nTwo", "Zero\n‸One\nTwo"),
        Move("One\nTw‸o", "One\nNew\nTw‸o"),
        Move("O‸ne\nTwo", "O‸ne\nNew\nTwo"),
        Move("One\n‸Two", "One\n‸New\nTwo", "One\nNew\n‸Two"),
        Move("Middle li‸ne", "Start\nMiddle li‸ne\nEnd"),
        Move("One\nMiddle li‸ne\nTwo", "One\nAdded\nMiddle li‸ne\nAdded\nTwo"),
    ])
    private func addedLine(_ move: Move) {
        check(move)
    }

    @Test("T05-47 The cursor stays beside the same text when text is removed or replaced", arguments: [
        Move("One\nTwo\nRe‸d", "One\nRe‸d"),
        Move("O‸ne\nTwo\nRed", "O‸ne\nRed"),
        Move("One\nT‸wo\nRed", "One‸\nRed", "One\n‸Red"),
        Move("One\nTwo\nRe‸d", "Re‸d"),
        Move("One‸ two", "One‸"),
        Move("One two‸", "One‸"),
        Move("abc OLD xy‸z", "abc CHANGED xy‸z"),
        Move("ab‸c OLD xyz", "ab‸c CHANGED xyz"),
    ])
    private func removedText(_ move: Move) {
        check(move)
    }

    @Test("T05-47 A cursor inside changed text goes in or to the edge of that change")
    func insideAChange() {
        let old = Marked("abc 12‸34 xyz")
        let result = TextPlace.moved(old.selection, from: old.text, to: "abc 567890 xyz")
        #expect(result.isEmpty)
        #expect((4...10).contains(result.lowerBound))
    }

    @Test("T05-47 An empty text and an equal text have a correct place", arguments: [
        Move("‸", "‸"),
        Move("‸", "‸New", "New‸"),
        Move("O‸ne", "‸"),
        Move("‸One‸", "‸"),
        Move("One\nT‸w‸o", "One\nT‸w‸o"),
        Move("কি ক্ষ‸ 👨‍👩‍👧", "কি ক্ষ‸ 👨‍👩‍👧"),
    ])
    private func emptyAndEqualText(_ move: Move) {
        check(move)
    }

    @Test("T05-47 Equal lines that repeat do not move the cursor to different text", arguments: [
        Move("Buy\nBuy\nMi‸lk", "Buy\nBuy\nBuy\nMi‸lk"),
        Move("Buy\nBuy\nMi‸lk", "Buy\nMi‸lk"),
        Move("To‸p\nBuy\nBuy", "To‸p\nBuy\nBuy\nBuy"),
        Move("To‸p\nBuy\nBuy", "To‸p\nBuy"),
        Move("Buy\n‸Buy\nMilk", "Buy\n‸Buy\nBuy\nMilk", "Buy\nBuy\n‸Buy\nMilk"),
        Move("Top\nBuy\nMi‸lk\nBuy\nEnd", "Top\nBuy\nBuy\nMi‸lk\nBuy\nBuy\nEnd"),
    ])
    private func equalLines(_ move: Move) {
        check(move)
    }

    @Test("T05-47 A selection keeps the same text and grows or shrinks with a change inside it", arguments: [
        Move("One ‸two‸ three", "One ‸two‸ three four"),
        Move("One ‸two‸ three", "Zero One ‸two‸ three"),
        Move("One t‸wo thr‸ee", "One t‸wo big thr‸ee"),
        Move("One t‸wo big thr‸ee", "One t‸wo thr‸ee"),
        Move("One t‸wo OLD thr‸ee", "One t‸wo CHANGED thr‸ee"),
        Move("‸One two‸", "‸One big two‸"),
        Move("Middle ‸line‸ here", "Start\nMiddle ‸line‸ here\nEnd"),
    ])
    private func selection(_ move: Move) {
        check(move)
    }

    @Test("T05-47 A selection that is partly in changed text keeps its end in the text that stays")
    func selectionOverTheEdgeOfAChange() {
        let start = Marked("abc 12‸34 xy‸z")
        let first = TextPlace.moved(start.selection, from: start.text, to: "abc 567890 xyz")
        #expect((4...10).contains(first.lowerBound))
        #expect(first.upperBound == 13)
        let end = Marked("a‸bc 12‸34 xyz")
        let second = TextPlace.moved(end.selection, from: end.text, to: "abc 567890 xyz")
        #expect(second.lowerBound == 1)
        #expect((4...10).contains(second.upperBound))
    }

    @Test("T05-47 The place is never inside a letter, an emoji or a Bangla cluster", arguments: [
        Move("a👍‸b", "a‸👍🏽b", "a👍🏽‸b"),
        Move("e‸x", "‸e\u{301}x", "e\u{301}‸x"),
        Move("ক‸ল", "‸ক্ষল", "ক্ষ‸ল"),
        Move("ক‸ল", "‸কিল", "কি‸ল"),
        Move("a👨‍👩‍👧‸b", "a‸👨‍👩‍👦b", "a👨‍👩‍👦‸b"),
        Move("🇧🇩‸ a", "🇳🇴🇧🇩‸ a"),
        Move("a‸\nb", "a‸\r\nb", "a\r\n‸b"),
        Move("👨‍👩‍👧 ab‸c", "👨‍👩‍👧 👨‍👩‍👧 ab‸c"),
        Move("আমার ব‸ই", "নতুন\nআমার ব‸ই"),
        Move("আমার ক্ষ‸মা", "আমার ক্ষ‸মা\nশেষ"),
    ])
    private func wholeCharacters(_ move: Move) {
        check(move)
    }

    @Test("T05-47 Each selection of each text has a correct place in each other text")
    func allPlacesAreCorrect() {
        let texts = [
            "", "a", "aa", "One\nTwo", "Two\nOne\nTwo\n", "e\u{301}e", "ee\u{301}", "👍", "👍🏽👍", "a👨‍👩‍👧b", "👩‍👧👨‍👩‍👧",
            "🇧🇩🇳🇴", "🇳🇴🇧🇩", "ক্ষমা", "কষমা", "ক্ষি কি", "a\r\nb", "a\nb",
        ]
        for old in texts {
            let length = old.utf16.count
            for new in texts {
                let places = edges(of: new)
                for start in 0...length {
                    for end in start...length {
                        let result = TextPlace.moved(start..<end, from: old, to: new)
                        #expect(places.contains(result.lowerBound) && places.contains(result.upperBound),
                                "\(start)..<\(end) of \(old.debugDescription) in \(new.debugDescription): \(result)")
                    }
                }
            }
        }
    }

    @Test("T05-47 A selection after the end of the old text goes to a place inside the new text")
    func selectionAfterTheEnd() {
        for new in ["", "One", "One\nTwo and more"] {
            let result = TextPlace.moved(90..<99, from: "One\nTwo", to: new)
            #expect(result.lowerBound >= 0 && result.upperBound <= new.utf16.count)
        }
    }

    @Test("T05-47 A line that is added at each place moves only the text after it", arguments: ["◆ new 👍\n", "নতুন লাইন\n"])
    func addedLineAtEachPlace(_ line: String) {
        let lines = ["Alpha 👨‍👩‍👧\n", "ক্ষমা\n", "Gamma\n", "Delta"]
        let old = lines.joined()
        for index in 0...lines.count - 1 {
            let start = lines[..<index].joined().utf16.count
            let new = lines[..<index].joined() + line + lines[index...].joined()
            for offset in edges(of: old) where offset != start {
                let expected = offset < start ? offset : offset + line.utf16.count
                #expect(TextPlace.moved(offset..<offset, from: old, to: new) == expected..<expected)
            }
        }
    }
}
