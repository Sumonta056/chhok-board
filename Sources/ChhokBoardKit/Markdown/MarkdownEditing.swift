import Foundation

public struct TextEdit: Equatable, Sendable {
    public let range: NSRange
    public let replacement: String
    public let selection: NSRange
}

public enum MarkdownEditing {
    private static let item = expression(#"^([ \t]*)(?:([-*+])|(\d{1,9})([.)]))([ \t]+)(\[[ xX]\][ \t]+)?"#)
    private static let star: unichar = 42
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
        let count = marker.utf16.count
        let selected = text.substring(with: selection)
        let before = stars(in: text, from: selection.location - 1, by: -1)
        let after = stars(in: text, from: selection.upperBound, by: 1)
        if has(count, in: min(before, after)) {
            return TextEdit(
                range: NSRange(location: selection.location - count, length: selection.length + count * 2),
                replacement: selected, selection: NSRange(location: selection.location - count, length: selection.length)
            )
        }
        let inside = selected as NSString
        let first = stars(in: inside, from: 0, by: 1)
        let last = stars(in: inside, from: inside.length - 1, by: -1)
        if first + last < inside.length, has(count, in: min(first, last)) {
            let rest = NSRange(location: count, length: inside.length - count * 2)
            return TextEdit(
                range: selection, replacement: inside.substring(with: rest),
                selection: NSRange(location: selection.location, length: rest.length)
            )
        }
        return TextEdit(
            range: selection, replacement: marker + selected + marker,
            selection: NSRange(location: selection.location + count, length: selection.length)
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
