import ChhokBoardKit
import Testing

private struct Change: CustomTestStringConvertible {
    let testDescription: String
    let first: String
    let removedAtStart: Int
    let removedAtEnd: Int
    let last: String

    static let all = [
        Change(testDescription: "other words", first: "Changed ", removedAtStart: 1, removedAtEnd: 1, last: "changed too "),
        Change(testDescription: "added words", first: "New text ", removedAtStart: 0, removedAtEnd: 0, last: "more text "),
        Change(testDescription: "removed words", first: "", removedAtStart: 2, removedAtEnd: 2, last: ""),
        Change(testDescription: "Bangla words", first: "নতুন ", removedAtStart: 2, removedAtEnd: 1, last: "শেষ কথা "),
    ]

    func text(from words: [String]) -> String {
        first + words.dropFirst(removedAtStart).dropLast(removedAtEnd).joined() + last
    }

    func distance(in words: [String]) -> Int {
        first.utf16.count - length(of: words.prefix(removedAtStart))
    }
}

private func length(of words: some Sequence<String>) -> Int {
    words.reduce(0) { $0 + $1.utf16.count }
}

private func expectPlaces(in words: [String], after change: Change, before: String = "", newBefore: String = "", sourceLocation: SourceLocation = #_sourceLocation) {
    let old = before + words.joined()
    let new = newBefore + change.text(from: words)
    let distance = change.distance(in: words) + newBefore.utf16.count - before.utf16.count
    for index in [words.count / 4, words.count / 2, words.count * 2 / 3] {
        let start = before.utf16.count + length(of: words.prefix(index))
        let end = start + words[index].utf16.count - 1
        let later = before.utf16.count + length(of: words.prefix(index + 4)) + 3
        for place in [start..<start, start + 3..<start + 3, end..<end, start..<end, start + 3..<later] {
            let expected = place.lowerBound + distance..<place.upperBound + distance
            let result = TextPlace.moved(place, from: old, to: new)
            #expect(result == expected, "\(change.testDescription), word \(index), \(place)", sourceLocation: sourceLocation)
        }
    }
}

@Suite(.timeLimit(.minutes(1))) struct LongParagraphTests {
    @Test("T05-52 The cursor and a selection stay beside the same text when both ends of a long paragraph change",
          arguments: [20, 200, 2_000], ["word", "ক্ষমা"])
    func bothEnds(_ count: Int, _ word: String) {
        let words = (1...count).map { "\(word)\($0) " }
        for change in Change.all { expectPlaces(in: words, after: change) }
    }

    @Test("T05-52 The cursor and a selection stay beside the same text when the line before a long paragraph also changes",
          arguments: [20, 200, 2_000], ["word", "ক্ষমা"])
    func lineBefore(_ count: Int, _ word: String) {
        let words = (1...count).map { "\(word)\($0) " }
        for change in Change.all { expectPlaces(in: words, after: change, before: "Title\n", newBefore: "New title\nLine\n") }
    }

    @Test("T05-52 In a long paragraph with equal words the place has the same text around it",
          arguments: [20, 200, 2_000], [["word "], ["ক্ষমা "], ["red ", "ball ", "ক্ষমা "]])
    func equalWords(_ count: Int, _ pattern: [String]) {
        let words = (0..<count).map { pattern[$0 % pattern.count] }
        let old = Array(words.joined().utf16)
        let around = 12
        for change in Change.all {
            let text = change.text(from: words)
            let new = Array(text.utf16)
            for index in [count / 2, count / 2 + 1] {
                let start = length(of: words.prefix(index))
                for place in [start..<start, start + 3..<start + 3, start..<start + 3] {
                    let result = TextPlace.moved(place, from: words.joined(), to: text)
                    let isInside = result.lowerBound >= around && result.upperBound + around <= new.count
                    let isEqual = isInside && new[result.lowerBound - around..<result.upperBound + around]
                        .elementsEqual(old[place.lowerBound - around..<place.upperBound + around])
                    #expect(isEqual, "\(change.testDescription), word \(index), \(place) goes to \(result)")
                }
            }
        }
    }
}
