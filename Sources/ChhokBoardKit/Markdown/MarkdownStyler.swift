import Foundation

public enum MarkdownStyle: Equatable, Sendable {
    case heading(Int), bold, italic, strike, code, link, marker
}

public struct StyledRange: Equatable, Sendable {
    public let range: NSRange
    public let style: MarkdownStyle
}

public struct StyledPart: Equatable, Sendable {
    public let range: NSRange
    public let styles: [StyledRange]
    public let fences: [String]
}

public enum MarkdownStyler {
    public static func ranges(in text: String) -> [StyledRange] {
        part(of: text, changed: NSRange(location: 0, length: text.utf16.count), fences: []).styles
    }

    public static func part(of text: String, changed: NSRange, fences: [String]) -> StyledPart {
        let text = NSString(string: text)
        let lines = MarkdownLines(text)
        let all = NSRange(location: 0, length: text.length)
        let end = min(changed.upperBound + 1, text.length)
        let near = NSRange(location: changed.location, length: end - changed.location)
        let range = lines.fences == fences ? text.paragraphRange(for: near) : all
        var styles: [StyledRange] = []
        for line in lines.all where NSLocationInRange(line.range.location, range) {
            switch line.kind {
            case .fence: styles.append(StyledRange(range: line.range, style: .marker))
            case .code: styles.append(StyledRange(range: line.range, style: .code))
            case .text:
                styles += self.styles(of: text.substring(with: line.range)).map {
                    StyledRange(range: NSRange(location: $0.range.location + line.range.location, length: $0.range.length), style: $0.style)
                }
            }
        }
        return StyledPart(range: range, styles: styles.filter { $0.range.length > 0 }, fences: lines.fences)
    }

    private static let heading = expression(#"^ {0,3}(#{1,6})[ \t]+"#)
    private static let start = expression(#"^(?:[ \t]*>[ \t]?)*(?:[ \t]*(?:[-*+]|\d{1,9}[.)])[ \t]+(?:\[[ xX]\][ \t]+)?)?"#)
    private static let sign = CharacterSet(charactersIn: "`*_~[")
    private static let escaped = expression(#"\\[*_~\[\]\\]"#)
    private static let inline: [(NSRegularExpression, MarkdownStyle)] = [
        (expression(#"(?<![`\\])(`+)(?!`)(.+?)(?<!`)(\1)(?!`)"#), .code),
        (expression(#"(!?\[)([^\]]*)(\]\([^)]*\))"#), .link),
        (expression(#"(\*\*)(?=\S)(.+?)(?<=\S)(\*\*)(?!\*)"#), .bold),
        (expression(#"(?<![\p{L}\p{M}\p{N}_])(__)(?=\S)(.+?)(?<=\S)(__)(?![\p{L}\p{M}\p{N}_])"#), .bold),
        (expression(#"(~~)(?=\S)(.+?)(?<=\S)(~~)"#), .strike),
        (expression(#"(?<!\*)(\*)(?=[^\s*])([^*]*)(?<=[^\s*])(\*)(?!\*)"#), .italic),
        (expression(#"(?<![\p{L}\p{M}\p{N}_])(_)(?=[^\s_])([^_]*)(?<=[^\s_])(_)(?![\p{L}\p{M}\p{N}_])"#), .italic),
    ]

    private static func styles(of line: String) -> [StyledRange] {
        let text = NSMutableString(string: line)
        let line = NSRange(location: 0, length: text.length)
        var styles: [StyledRange] = []
        if let match = heading.firstMatch(in: text as String, range: line) {
            styles.append(StyledRange(range: line, style: .heading(match.range(at: 1).length)))
            styles.append(StyledRange(range: match.range, style: .marker))
        } else if let match = start.firstMatch(in: text as String, range: line), match.range.length > 0 {
            styles.append(StyledRange(range: match.range, style: .marker))
            hide(match.range, in: text)
        }
        guard text.rangeOfCharacter(from: sign, range: line).location != NSNotFound else { return styles }
        for (expression, style) in inline {
            for match in expression.matches(in: text as String, range: line) {
                styles += [
                    StyledRange(range: match.range(at: 1), style: .marker),
                    StyledRange(range: match.range(at: 2), style: style),
                    StyledRange(range: match.range(at: 3), style: .marker),
                ]
                hide(style == .code ? match.range : match.range(at: 1), in: text)
                hide(match.range(at: 3), in: text)
            }
            if style == .code {
                for match in escaped.matches(in: text as String, range: line) { hide(match.range, in: text) }
            }
        }
        return styles
    }

    private static func hide(_ range: NSRange, in text: NSMutableString) {
        text.replaceCharacters(in: range, with: String(repeating: "\u{1}", count: range.length))
    }
}

struct MarkdownLines {
    enum Kind {
        case text, fence, code
    }

    private(set) var all: [(range: NSRange, kind: Kind)] = []
    private(set) var fences: [String] = []

    private static let fence = expression(#"^[ \t]*(`{3,}(?=[^`]*$)|~{3,})(.*)$"#)

    init(_ text: NSString) {
        var open: String?
        var place = 0
        while place < text.length {
            var next = 0, end = 0
            text.getParagraphStart(nil, end: &next, contentsEnd: &end, for: NSRange(location: place, length: 0))
            let line = NSRange(location: place, length: end - place)
            var kind = open == nil ? Kind.text : .code
            if let (mark, isBare) = Self.fence(in: line, of: text),
               open.map({ isBare && mark.hasPrefix($0) }) ?? true {
                kind = .fence
                open = open == nil ? mark : nil
                fences.append(mark)
            }
            all.append((line, kind))
            place = next
        }
    }

    private static func fence(in line: NSRange, of text: NSString) -> (mark: String, isBare: Bool)? {
        var place = line.location
        while place < line.upperBound, [32, 9].contains(text.character(at: place)) { place += 1 }
        guard place + 2 < line.upperBound, [96, 126].contains(text.character(at: place)),
              case let text = text.substring(with: line) as NSString,
              let match = fence.firstMatch(in: text as String, range: NSRange(location: 0, length: line.length)) else { return nil }
        let rest = text.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
        return (text.substring(with: match.range(at: 1)), rest.isEmpty)
    }
}

func expression(_ pattern: String) -> NSRegularExpression {
    do {
        return try NSRegularExpression(pattern: pattern)
    } catch {
        preconditionFailure("\(pattern): \(error)")
    }
}
