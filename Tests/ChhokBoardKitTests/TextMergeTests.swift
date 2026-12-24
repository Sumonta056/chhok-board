import ChhokBoardKit
import Testing

private struct Merge: CustomTestStringConvertible {
    let old: String
    let typed: String
    let new: String
    let results: [(text: String, end: Int)]

    init(_ old: String, typed: String, agent new: String, _ results: String...) {
        self.old = old
        self.typed = typed
        self.new = new
        self.results = results.map { marked in
            let parts = marked.split(separator: "‸", omittingEmptySubsequences: false)
            precondition(parts.count == 2)
            return (parts.joined(), parts[0].utf16.count)
        }
    }

    var testDescription: String {
        "\(old.debugDescription), typed \(typed.debugDescription), agent \(new.debugDescription)"
    }
}

private func check(_ merge: Merge, sourceLocation: SourceLocation = #_sourceLocation) {
    let result = TextPlace.merged(merge.typed, over: merge.old, into: merge.new)
    #expect(
        merge.results.contains { $0.text.utf16.elementsEqual(result.text.utf16) && $0.end == result.end },
        "The result is \(result.text.debugDescription) with the place \(result.end)", sourceLocation: sourceLocation
    )
}

@Suite(.timeLimit(.minutes(1))) struct TextMergeTests {
    @Test("T05-50 A finished letter and a line of an Agent are both in the text", arguments: [
        Merge("One two", typed: "One twoক", agent: "Zero\nOne two", "Zero\nOne twoক‸"),
        Merge("One two", typed: "One twoক", agent: "One two\nThree", "One twoক‸\nThree"),
        Merge("One two", typed: "Oneক two", agent: "Zero\nOne two\nThree", "Zero\nOneক‸ two\nThree"),
        Merge("One\nTwo\nRed", typed: "One\nTwoক\nRed", agent: "One\nNew\nTwo\nNew\nRed", "One\nNew\nTwoক‸\nNew\nRed"),
        Merge("One\nTwo\nRed", typed: "One\nকTwo\nRed", agent: "One!\nTwo\nRed!", "One!\nক‸Two\nRed!"),
    ])
    private func addedLine(_ merge: Merge) {
        check(merge)
    }

    @Test("T05-50 A finished letter and a change of an Agent in the same line are both in the text", arguments: [
        Merge("One two red", typed: "One twoক red", agent: "One two red four", "One twoক‸ red four"),
        Merge("One two red", typed: "One twoক red", agent: "Zero One two red", "Zero One twoক‸ red"),
        Merge("One two red", typed: "One twoক red", agent: "Zero One two red four", "Zero One twoক‸ red four"),
        Merge("One two red", typed: "One twoক red", agent: "Six two blue", "Six twoক‸ blue"),
    ])
    private func sameLine(_ merge: Merge) {
        check(merge)
    }

    @Test("T05-50 A finished letter and text of an Agent at the same place are both in the text", arguments: [
        Merge("One two", typed: "One কtwo", agent: "One big two", "One ক‸big two", "One big ক‸two"),
        Merge("One", typed: "Oneক", agent: "One two", "Oneক‸ two", "One twoক‸"),
        Merge("One", typed: "কOne", agent: "Zero One", "ক‸Zero One", "Zero ক‸One"),
        Merge("One", typed: "Oneক", agent: "Oneক", "Oneক‸ক", "Oneকক‸"),
    ])
    private func samePlace(_ merge: Merge) {
        check(merge)
    }

    @Test("T05-50 A finished letter stays when an Agent removes the text around it", arguments: [
        Merge("One two red", typed: "One twoক red", agent: "two red", "twoক‸ red"),
        Merge("One two red", typed: "One twoক red", agent: "One two", "One twoক‸"),
        Merge("One two red", typed: "One twoক red", agent: "two", "twoক‸"),
        Merge("One\nTwo\nRed", typed: "One\nTwoক\nRed", agent: "Two", "Twoক‸"),
        Merge("One\nTwo\nRed", typed: "One\nTwoক\nRed", agent: "One\nRed", "Oneক‸\nRed", "One\nক‸Red"),
        Merge("One two red", typed: "One twoক red", agent: "", "ক‸"),
    ])
    private func removedText(_ merge: Merge) {
        check(merge)
    }

    @Test("T05-50 A Bangla sign that joins the letter before it stays joined next to a change of an Agent", arguments: [
        Merge("আমি ক", typed: "আমি কি", agent: "নতুন\nআমি ক", "নতুন\nআমি কি‸"),
        Merge("আমি ক", typed: "আমি কি", agent: "আমি ক\nশেষ", "আমি কি‸\nশেষ"),
        Merge("আমি ক", typed: "আমি কি", agent: "নতুন\nআমি ক\nশেষ", "নতুন\nআমি কি‸\nশেষ"),
        Merge("আমি ক", typed: "আমি কি", agent: "আজ আমি ক ভাই", "আজ আমি কি‸ ভাই"),
        Merge("আমি ক", typed: "আমি কি", agent: "আমি ক!", "আমি কি‸!"),
        Merge("আমি ক", typed: "আমি কি", agent: "আমি বড় ক", "আমি বড় কি‸"),
        Merge("রক ভালো", typed: "রক্ষ ভালো", agent: "এই রক ভালো নয়", "এই রক্ষ‸ ভালো নয়"),
        Merge("ক", typed: "ক্ষ", agent: "এক\nক\nদুই", "এক\nক্ষ‸\nদুই"),
    ])
    private func joinedLetter(_ merge: Merge) {
        check(merge)
    }

    @Test("T05-50 Text that the person replaces is replaced next to a change of an Agent", arguments: [
        Merge("One two red", typed: "One ক red", agent: "One two red\nFour", "One ক‸ red\nFour"),
        Merge("One two red", typed: "One ক red", agent: "Zero One two red!", "Zero One ক‸ red!"),
        Merge("One 👨‍👩‍👧 red", typed: "One ক red", agent: "👍🏽 One 👨‍👩‍👧 red", "👍🏽 One ক‸ red"),
    ])
    private func replacedText(_ merge: Merge) {
        check(merge)
    }

    @Test("T05-50 Without a change of an Agent the text is the text of the person", arguments: [
        Merge("One two", typed: "Oneক two", agent: "One two", "Oneক‸ two"),
        Merge("আমি ক", typed: "আমি কি", agent: "আমি ক", "আমি কি‸"),
        Merge("One two", typed: "One", agent: "One two", "One‸"),
        Merge("", typed: "ক", agent: "", "ক‸"),
        Merge("", typed: "", agent: "", "‸"),
    ])
    private func noChangeOfTheAgent(_ merge: Merge) {
        check(merge)
    }

    @Test("T05-50 Without a change of the person the text is the text of the Agent", arguments: [
        ("One two", "Zero\nOne two\nRed"), ("আমি ক", "আমি কি"), ("One", ""), ("", "New 👍🏽"), ("One two", "Red"),
    ])
    func noChangeOfThePerson(_ old: String, _ new: String) {
        let result = TextPlace.merged(old, over: old, into: new)
        #expect(result.text.utf16.elementsEqual(new.utf16))
        #expect((new.indices + [new.endIndex]).contains { $0.utf16Offset(in: new) == result.end })
    }

    @Test("T05-50 An empty text loses nothing of the person or of the Agent", arguments: [
        Merge("", typed: "ক", agent: "Line", "ক‸Line", "Lineক‸"),
        Merge("One", typed: "", agent: "One\nTwo", "‸\nTwo"),
        Merge("One", typed: "Oneক", agent: "", "ক‸"),
    ])
    private func emptyText(_ merge: Merge) {
        check(merge)
    }

    @Test("T05-50 A letter and two changes of an Agent are correct at each place", arguments: ["ক", "ক্ষি", "👨‍👩‍👧"])
    func eachPlace(_ letter: String) {
        let words = ["Alpha ", "ক্ষমা ", "👍🏽\n", "Delta ", "Omega"]
        for place in words.indices {
            let typed = (words[...place] + [letter] + words[(place + 1)...]).joined()
            for first in 0...place {
                for last in place + 2..<max(place + 3, words.count + 1) {
                    let start = words[..<first].joined() + "<" + words[first...place].joined()
                    let rest = place + 1 < words.count
                        ? words[(place + 1)..<min(last, words.count)].joined() + ">" + words[min(last, words.count)...].joined()
                        : ""
                    let result = TextPlace.merged(typed, over: words.joined(), into: start + rest)
                    #expect(result.text == start + letter + rest)
                    #expect(result.end == (start + letter).utf16.count)
                }
            }
        }
    }

    @Test("T05-50 A letter stays at its place when an Agent changes both ends of a long paragraph", arguments: [20, 60, 200, 1_000])
    func longParagraph(_ wordsOnEachSide: Int) {
        let half = (1...wordsOnEachSide).map { "word\($0) " }.joined()
        for typed in ["কক", "কি"] {
            let start = "Changed " + half + typed
            let rest = " " + half + "changed"
            let result = TextPlace.merged(
                "First " + half + typed + " " + half + "last",
                over: "First " + half + "ক " + half + "last",
                into: "Changed " + half + "ক" + rest
            )
            let isCorrect = result.text == start + rest && result.end == start.utf16.count
            #expect(isCorrect, "\(2 * wordsOnEachSide) words, \(typed): the place is \(result.end), not \(start.utf16.count)")
        }
    }

    @Test("T05-50 A letter in a very long text that an Agent replaces does not stop the app")
    func veryLongText() {
        let old = String(repeating: "ab", count: 30_000)
        let new = String(repeating: "cd", count: 30_000)
        let result = TextPlace.merged("ক" + old, over: old, into: new)
        #expect(result.text.utf16.count == new.utf16.count + 1)
        #expect(result.text.contains("ক"))
    }
}
