public enum NoteBlock {
    private static let start = "<!-- chhok-board:start -->"
    private static let end = "<!-- chhok-board:end -->"

    public static func adding(_ note: String, to text: String) -> String {
        var scalars = text.unicodeScalars
        var places = places(in: scalars)
        while places.count > 1 {
            remove(places[places.count - 1], from: &scalars)
            places = self.places(in: scalars)
        }
        if let place = places.first {
            scalars.replaceSubrange(place.range, with: block(note, ownsLineBreak: place.ownsLineBreak).unicodeScalars)
        } else {
            let needsLineBreak = scalars.last.map { !$0.isLineBreak } ?? false
            if needsLineBreak { scalars.append("\n") }
            scalars.append(contentsOf: block(note, ownsLineBreak: needsLineBreak).unicodeScalars)
        }
        return String(scalars)
    }

    public static func removing(from text: String) -> String {
        var scalars = text.unicodeScalars
        while let place = places(in: scalars).last { remove(place, from: &scalars) }
        return String(scalars)
    }

    public static func isPresent(in text: String) -> Bool {
        !places(in: text.unicodeScalars).isEmpty
    }

    private struct Place {
        let range: Range<String.Index>
        let ownsLineBreak: Bool
    }

    private struct Line {
        let text: Substring.UnicodeScalarView
        let end: String.Index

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

    private static func remove(_ place: Place, from scalars: inout String.UnicodeScalarView) {
        var kept = scalars[..<place.range.lowerBound]
        let rest = scalars[place.range.upperBound...]
        if place.ownsLineBreak, rest.isEmpty {
            if kept.last == "\n" { kept.removeLast() }
            if kept.last == "\r" { kept.removeLast() }
        }
        scalars = String.UnicodeScalarView(kept) + rest
    }

    private static func places(in scalars: String.UnicodeScalarView) -> [Place] {
        let lines = lines(of: scalars)
        var places: [Place] = []
        var first: Int?
        for (index, line) in lines.enumerated() {
            switch line.withoutBlanksAtEnd {
            case start:
                first = index
            case end:
                guard let opening = first else { continue }
                places.append(Place(
                    range: lines[opening].text.startIndex..<line.end,
                    ownsLineBreak: lines[opening + 1].withoutBlanksAtEnd.isEmpty
                ))
                first = nil
            default:
                continue
            }
        }
        return places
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
