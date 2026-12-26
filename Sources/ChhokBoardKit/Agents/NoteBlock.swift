import Foundation

public enum NoteState: Sendable {
    case missing, different, current
}

public enum NoteBlock {
    private static let start = "<!-- chhok-board:start -->"
    private static let end = "<!-- chhok-board:end -->"

    public static func adding(_ note: String, to text: String) -> String {
        guard isPresent(in: text) else {
            let needsLineBreak = text.unicodeScalars.last.map { !$0.isLineBreak } ?? false
            return text + (needsLineBreak ? "\n" : "") + block(note, ownsLineBreak: needsLineBreak)
        }
        return replacing(in: text, with: note)
    }

    public static func removing(from text: String) -> String {
        replacing(in: text, with: nil)
    }

    public static func isPresent(in text: String) -> Bool {
        !places(in: text.unicodeScalars).isEmpty
    }

    static func state(of note: String, in text: String) -> NoteState {
        let scalars = text.unicodeScalars
        let places = places(in: scalars)
        guard let place = places.first else { return .missing }
        let lines = String(scalars[place.range]).plainLineEnds.trimmingCharacters(in: .newlines).split(
            separator: "\n", omittingEmptySubsequences: false
        )
        let body = lines.dropFirst().dropLast().joined(separator: "\n")
        let isCurrent = places.count == 1
            && body.trimmingCharacters(in: .whitespacesAndNewlines) == note.trimmingCharacters(in: .whitespacesAndNewlines)
        return isCurrent ? .current : .different
    }

    private struct Place {
        let range: Range<String.Index>
        var isNote = false
        var ownsLineBreak = false
    }

    private struct Line {
        let text: Substring.UnicodeScalarView
        let end: String.Index

        var range: Range<String.Index> { text.startIndex..<end }

        var withoutBlanksAtEnd: String {
            var text = text
            while text.last == " " || text.last == "\t" { text.removeLast() }
            return String(text)
        }
    }

    private static func block(_ note: String, ownsLineBreak: Bool) -> String {
        var note = note[...]
        while note.first?.isWhitespace == true { note.removeFirst() }
        while note.last?.isWhitespace == true { note.removeLast() }
        return "\(start)\n\(ownsLineBreak ? "\n" : "")\(note)\n\(end)\n"
    }

    private static func replacing(in text: String, with note: String?) -> String {
        let scalars = text.unicodeScalars
        let places = places(in: scalars)
        let kept = note == nil ? nil : places.firstIndex(where: \.isNote)
        var rest = String.UnicodeScalarView()
        var end = scalars.endIndex
        for (index, place) in places.enumerated().reversed() {
            rest = String.UnicodeScalarView(scalars[place.range.upperBound..<end]) + rest
            end = place.range.lowerBound
            if let note, index == kept {
                rest = block(note, ownsLineBreak: place.ownsLineBreak).unicodeScalars + rest
            } else if place.ownsLineBreak, rest.isEmpty {
                let limit = index == 0 ? scalars.startIndex : places[index - 1].range.upperBound
                var before = scalars[limit..<end]
                if before.last == "\n" { before.removeLast() }
                if before.last == "\r" { before.removeLast() }
                end = before.endIndex
            }
        }
        return String(String.UnicodeScalarView(scalars[..<end]) + rest)
    }

    private static func places(in scalars: String.UnicodeScalarView) -> [Place] {
        let lines = lines(of: scalars)
        var places: [Place] = []
        var open: [Int] = []
        var lastMarker: Int?
        for (index, line) in lines.enumerated() {
            let marker = line.withoutBlanksAtEnd
            guard marker == start || marker == end else { continue }
            if marker == start {
                open.append(index)
            } else if let opening = open.popLast() {
                if lastMarker == opening {
                    places.append(Place(
                        range: lines[opening].range.lowerBound..<line.end, isNote: true,
                        ownsLineBreak: lines[opening + 1].withoutBlanksAtEnd.isEmpty
                    ))
                } else {
                    places += [Place(range: lines[opening].range), Place(range: line.range)]
                }
            }
            lastMarker = index
        }
        return places.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    private static func lines(of scalars: String.UnicodeScalarView) -> [Line] {
        var lines: [Line] = []
        var rest = scalars[...]
        while !rest.isEmpty {
            let text = rest.prefix { !$0.isLineBreak }
            rest = rest[text.endIndex...]
            if rest.popFirst() == "\r", rest.first == "\n" { rest.removeFirst() }
            lines.append(Line(text: text, end: rest.startIndex))
        }
        return lines
    }
}

private extension Unicode.Scalar {
    var isLineBreak: Bool { self == "\n" || self == "\r" }
}
