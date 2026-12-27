import Foundation

public struct TextEdit: Equatable, Sendable {
    public let range: NSRange
    public let replacement: String
    public let selection: NSRange
}

public enum MarkdownEditing {
    private static let item = expression(#"^([ \t]*)(?:([-*+])|(\d{1,9})([.)]))([ \t]+)(\[[ xX]\][ \t]+)?"#)
    private static let lineEnds: Set<unichar> = [10, 13]

    public static func newLine(in text: String, selection: NSRange) -> TextEdit {
        let text = text as NSString
        var start = 0, end = 0
        text.getParagraphStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: selection.location, length: 0))
        let line = NSRange(location: start, length: end - start)
        guard let match = item.firstMatch(in: text as String, range: line), selection.location >= match.range.upperBound,
              !isCode(at: start, in: text) else { return replace(selection, with: "\n") }
        if selection.length == 0, match.range == line {
            return TextEdit(range: line, replacement: "", selection: NSRange(location: start, length: 0))
        }
        func part(_ index: Int) -> String {
            let range = match.range(at: index)
            return range.location == NSNotFound ? "" : text.substring(with: range)
        }
        let number = Int(part(3)).map { "\($0 + 1)" } ?? ""
        let box = part(6).isEmpty ? "" : "[ ] "
        return replace(selection, with: "\n" + part(1) + part(2) + number + part(4) + part(5) + box)
    }

    public static func wrap(_ marker: String, in text: String, selection: NSRange) -> TextEdit {
        let text = text as NSString
        let words = words(in: text, selection: selection).map { MarkedWords($0, marker: marker, in: text) }
        guard let first = words.first, let last = words.last else {
            return TextEdit(range: selection, replacement: text.substring(with: selection), selection: selection)
        }
        let removes = words.allSatisfy(\.isMarked)
        let result = NSMutableString()
        var place = first.whole.location
        for word in words {
            result.append(text.substring(with: NSRange(location: place, length: word.whole.location - place)))
            result.append(removes ? word.plain : word.marked)
            place = word.whole.upperBound
        }
        let edge = removes || words.count > 1 ? 0 : marker.utf16.count
        return TextEdit(
            range: NSRange(location: first.whole.location, length: last.whole.upperBound - first.whole.location),
            replacement: result as String,
            selection: NSRange(location: first.whole.location + edge, length: result.length - edge * 2)
        )
    }

    public static func image(_ attachment: Attachment, in text: String, selection: NSRange) -> TextEdit {
        let text = text as NSString
        let startsLine = selection.location == 0 || lineEnds.contains(text.character(at: selection.location - 1))
        let name = (attachment.name as NSString).deletingPathExtension
        return replace(selection, with: (startsLine ? "" : "\n") + "![\(name)](\(attachment.link))\n")
    }

    private static func replace(_ range: NSRange, with text: String) -> TextEdit {
        TextEdit(range: range, replacement: text, selection: NSRange(location: range.location + text.utf16.count, length: 0))
    }

    private static func isCode(at place: Int, in text: NSString) -> Bool {
        MarkdownLines(text).all.last { $0.range.location <= place }?.kind == .code
    }

    private static func words(in text: NSString, selection: NSRange) -> [NSRange] {
        guard selection.length > 0 else { return [selection] }
        var words: [NSRange] = []
        text.enumerateSubstrings(in: text.paragraphRange(for: selection), options: [.byParagraphs, .substringNotRequired]) { _, line, _, _ in
            let marker = item.firstMatch(in: text as String, range: line)?.range.upperBound ?? line.location
            var start = max(selection.location, marker)
            var end = min(selection.upperBound, line.upperBound)
            while start < end, isBlank(text.character(at: start)) { start += 1 }
            while start < end, isBlank(text.character(at: end - 1)) { end -= 1 }
            if start < end { words.append(NSRange(location: start, length: end - start)) }
        }
        return words
    }

    private static func isBlank(_ unit: unichar) -> Bool {
        Unicode.Scalar(unit)?.properties.isWhitespace == true
    }
}

private struct MarkedWords {
    private static let star: unichar = 42

    let whole: NSRange
    let plain: String
    let marked: String
    let isMarked: Bool

    init(_ words: NSRange, marker: String, in text: NSString) {
        let count = marker.utf16.count
        let isOutside = Self.has(count, in: min(
            Self.stars(in: text, from: words.location - 1, by: -1), Self.stars(in: text, from: words.upperBound, by: 1)
        ))
        whole = isOutside ? NSRange(location: words.location - count, length: words.length + count * 2) : words
        let content = text.substring(with: whole) as NSString
        let first = Self.stars(in: content, from: 0, by: 1)
        let last = Self.stars(in: content, from: content.length - 1, by: -1)
        let isInside = first + last < content.length && Self.has(count, in: min(first, last))
        let markers = Self.markers(of: count == 1 ? .italic : .bold, in: content as String)
        isMarked = (isOutside || isInside) && markers.count <= 2
        if isMarked {
            plain = content.substring(with: NSRange(location: count, length: content.length - count * 2))
            marked = content as String
        } else {
            let rest = NSMutableString(string: content)
            for range in markers.reversed() { rest.deleteCharacters(in: range) }
            plain = rest as String
            marked = marker + plain + marker
        }
    }

    private static func markers(of style: MarkdownStyle, in text: String) -> [NSRange] {
        let styles = MarkdownStyler.ranges(in: text)
        return styles.indices.filter { styles[$0].style == style }
            .flatMap { [styles[$0 - 1].range, styles[$0 + 1].range] }
            .sorted { $0.location < $1.location }
    }

    private static func has(_ count: Int, in stars: Int) -> Bool {
        count == 1 ? stars % 2 == 1 : stars >= count
    }

    private static func stars(in text: NSString, from place: Int, by step: Int) -> Int {
        var place = place, count = 0
        while place >= 0, place < text.length, text.character(at: place) == star {
            place += step
            count += 1
        }
        return count
    }
}
