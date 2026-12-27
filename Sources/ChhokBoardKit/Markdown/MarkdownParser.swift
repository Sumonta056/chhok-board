import Foundation

public indirect enum MarkdownBlock: Equatable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case code(language: String?, text: String)
    case quote([MarkdownBlock])
    case list(start: Int?, items: [ListItem])
    case table(header: [String], alignments: [ColumnAlignment], rows: [[String]])
    case image(alt: String, source: String)
    case rule

    public struct ListItem: Equatable, Sendable {
        public let text: String
        public let done: Bool?
        public let line: Int
        public let children: [MarkdownBlock]

        public init(text: String, done: Bool?, line: Int, children: [MarkdownBlock]) {
            self.text = text
            self.done = done
            self.line = line
            self.children = children
        }
    }

    public enum ColumnAlignment: Sendable {
        case leading, center, trailing
    }
}

public enum MarkdownParser {
    private static let maximumLevel = 20

    public static func blocks(in text: String) -> [MarkdownBlock] {
        blocks(in: rows(of: Array(text.utf8)), level: 0)
    }

    public static func toggling(line: Int, expecting itemText: String, done shown: Bool? = nil, in text: String) -> String? {
        var bytes = Array(text.utf8)
        let rows = rows(of: bytes)
        guard let item = item(at: line, in: blocks(in: rows, level: 0)), let done = item.done, item.text == itemText,
              shown == nil || shown == done,
              let box = rows[line].text.firstIndex(of: .openBracket) else { return nil }
        bytes[box + 1] = done ? .space : .x
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func item(at line: Int, in blocks: [MarkdownBlock]) -> MarkdownBlock.ListItem? {
        for block in blocks {
            switch block {
            case .quote(let inner):
                if let found = item(at: line, in: inner) { return found }
            case .list(_, let items):
                for item in items {
                    if item.line == line { return item }
                    if let found = self.item(at: line, in: item.children) { return found }
                }
            default: continue
            }
        }
        return nil
    }

    private static func rows(of bytes: [UInt8]) -> [MarkdownRow] {
        var rows: [MarkdownRow] = []
        var start = 0
        for place in bytes.indices {
            let byte = bytes[place]
            guard byte == .lineFeed || byte == .carriageReturn else { continue }
            if byte == .lineFeed, place > 0, bytes[place - 1] == .carriageReturn {
                start = place + 1
                continue
            }
            rows.append(MarkdownRow(line: rows.count, text: bytes[start..<place]))
            start = place + 1
        }
        rows.append(MarkdownRow(line: rows.count, text: bytes[start...]))
        return rows
    }

    private static func blocks(in rows: [MarkdownRow], level: Int) -> [MarkdownBlock] {
        guard level < maximumLevel else {
            let lines = rows.filter { !$0.isBlank }.map(\.content.string)
            return lines.isEmpty ? [] : [.paragraph(lines.joined(separator: "\n"))]
        }
        var blocks: [MarkdownBlock] = []
        var next = 0
        while next < rows.count {
            let row = rows[next]
            if row.isBlank {
                next += 1
            } else if let fence = row.fence {
                blocks.append(code(after: fence, in: rows, &next))
            } else if let heading = row.heading {
                blocks.append(.heading(level: heading.level, text: heading.text.string))
                next += 1
            } else if row.isRule {
                blocks.append(.rule)
                next += 1
            } else if row.isQuote {
                var inner: [MarkdownRow] = []
                while next < rows.count, rows[next].isQuote {
                    inner.append(rows[next].withoutQuoteSign)
                    next += 1
                }
                blocks.append(.quote(self.blocks(in: inner, level: level + 1)))
            } else if let table = table(in: rows, &next) {
                blocks.append(table)
            } else if let marker = row.marker {
                blocks.append(list(from: marker, in: rows, &next, level: level))
            } else if let image = row.image {
                blocks.append(image)
                next += 1
            } else {
                var lines: [String] = []
                repeat {
                    lines.append(rows[next].content.string)
                    next += 1
                } while next < rows.count && !rows[next].isBlank && !rows[next].startsBlock && !startsTable(in: rows, at: next)
                blocks.append(.paragraph(lines.joined(separator: "\n")))
            }
        }
        return blocks
    }

    private static func code(after fence: MarkdownRow.Fence, in rows: [MarkdownRow], _ next: inout Int) -> MarkdownBlock {
        let indent = rows[next].indent
        var lines: [String] = []
        next += 1
        while next < rows.count {
            let row = rows[next]
            next += 1
            if let end = row.fence, end.sign == fence.sign, end.length >= fence.length, end.info.isEmpty { break }
            lines.append(row.dropping(min(indent, row.indent)).text.string)
        }
        let language = fence.info.prefix { !$0.isBlank }
        return .code(language: language.isEmpty ? nil : language.string, text: lines.joined(separator: "\n"))
    }

    private static func startsTable(in rows: [MarkdownRow], at place: Int) -> Bool {
        guard place + 1 < rows.count, rows[place].content.contains(.pipe), let sides = rows[place + 1].alignments else { return false }
        return rows[place].cells.count == sides.count
    }

    private static func table(in rows: [MarkdownRow], _ next: inout Int) -> MarkdownBlock? {
        guard startsTable(in: rows, at: next), let sides = rows[next + 1].alignments else { return nil }
        let header = rows[next].cells
        var body: [[String]] = []
        next += 2
        while next < rows.count, rows[next].content.contains(.pipe) {
            let cells = rows[next].cells.prefix(sides.count)
            body.append(cells + Array(repeating: "", count: sides.count - cells.count))
            next += 1
        }
        return .table(header: header, alignments: sides, rows: body)
    }

    private static func list(from first: MarkdownRow.Marker, in rows: [MarkdownRow], _ next: inout Int, level: Int) -> MarkdownBlock {
        let depth = rows[next].indent
        let isOrdered = first.number != nil
        var items: [(line: Int, text: ArraySlice<UInt8>, inner: [MarkdownRow])] = []
        while next < rows.count {
            let row = rows[next]
            if row.isBlank {
                let end = rows[next...].firstIndex { !$0.isBlank } ?? rows.endIndex
                guard end < rows.endIndex, rows[end].indent > depth || rows[end].marker != nil else { break }
                items[items.endIndex - 1].inner += rows[next..<end].map { $0.dropping(depth + (isOrdered ? 3 : 2)) }
                next = end
            } else if (depth...depth + 1).contains(row.indent), !row.isRule, let marker = row.marker, (marker.number != nil) == isOrdered {
                items.append((row.line, marker.text, []))
                next += 1
            } else if row.indent > depth {
                items[items.endIndex - 1].inner.append(row.dropping(min(row.indent, depth + (isOrdered ? 3 : 2))))
                next += 1
            } else {
                break
            }
        }
        return .list(start: first.number, items: items.map { item in
            let box = item.text.box
            return MarkdownBlock.ListItem(
                text: (box?.text ?? item.text).string,
                done: box?.done,
                line: item.line,
                children: blocks(in: item.inner, level: level + 1)
            )
        })
    }
}

private struct MarkdownRow {
    typealias Fence = (sign: UInt8, length: Int, info: ArraySlice<UInt8>)
    typealias Marker = (number: Int?, text: ArraySlice<UInt8>)

    let line: Int
    let text: ArraySlice<UInt8>
    let content: ArraySlice<UInt8>
    let indent: Int

    init(line: Int, text: ArraySlice<UInt8>) {
        self.line = line
        self.text = text
        content = text.trimmed
        indent = text[..<content.startIndex].reduce(0) { $0 + $1.width }
    }

    var isBlank: Bool { content.isEmpty }

    var isQuote: Bool { content.first == .quoteSign }

    var withoutQuoteSign: MarkdownRow {
        let rest = text[(content.startIndex + 1)...]
        return MarkdownRow(line: line, text: rest.first == .space ? rest.dropFirst() : rest)
    }

    var fence: Fence? {
        guard let sign = content.first, sign == .backtick || sign == .tilde else { return nil }
        let length = content.prefix { $0 == sign }.count
        let info = content.dropFirst(length).trimmed
        return length < 3 || sign == .backtick && info.contains(sign) ? nil : (sign, length, info)
    }

    var heading: (level: Int, text: ArraySlice<UInt8>)? {
        guard indent < 4, content.first == .numberSign else { return nil }
        let level = content.prefix { $0 == .numberSign }.count
        guard level < 7, let title = rest(after: level) else { return nil }
        let end = title.lastIndex { $0 != .numberSign }.map { $0 + 1 } ?? title.startIndex
        let hasEnd = end == title.startIndex || title[end - 1].isBlank
        return (level, hasEnd ? title[..<end].trimmed : title)
    }

    var isRule: Bool {
        guard indent < 4, let sign = content.first, sign == .dash || sign == .star || sign == .underscore else { return false }
        return content.allSatisfy { $0 == sign || $0.isBlank } && content.count { $0 == sign } > 2
    }

    var marker: Marker? {
        guard let first = content.first else { return nil }
        if first == .dash || first == .star || first == .plus { return rest(after: 1).map { (nil, $0) } }
        guard first.isDigit else { return nil }
        let digits = content.prefix(10).prefix { $0.isDigit }
        guard digits.count < 10, let sign = content.dropFirst(digits.count).first, sign == .dot || sign == .closeParenthesis,
              let rest = rest(after: digits.count + 1) else { return nil }
        return (digits.reduce(0) { $0 * 10 + Int($1 - .zero) }, rest)
    }

    var image: MarkdownBlock? {
        guard content.first == .exclamationMark else { return nil }
        let line = content.string
        guard let match = Self.imageLine.firstMatch(in: line, range: NSRange(location: 0, length: line.utf16.count)) else { return nil }
        let parts = (1...3).map { Range(match.range(at: $0), in: line).map { String(line[$0]) } }
        return .image(alt: parts[0] ?? "", source: parts[1] ?? parts[2] ?? "")
    }

    var startsBlock: Bool {
        isQuote || fence != nil || heading != nil || marker != nil || isRule || image != nil
    }

    var alignments: [MarkdownBlock.ColumnAlignment]? {
        guard content.contains(.dash), content.allSatisfy({ $0 == .dash || $0 == .pipe || $0 == .colon || $0.isBlank }) else { return nil }
        var sides: [MarkdownBlock.ColumnAlignment] = []
        for cell in cells {
            let signs = cell.utf8.drop { $0 == .colon }
            let dashes = signs.prefix { $0 == .dash }.count
            let left = cell.utf8.count - signs.count, right = signs.count - dashes
            guard dashes > 0, left < 2, right < 2, signs.dropFirst(dashes).allSatisfy({ $0 == .colon }) else { return nil }
            sides.append(right == 0 ? .leading : left == 0 ? .trailing : .center)
        }
        return sides
    }

    var cells: [String] {
        var cells: [String] = []
        var cell: [UInt8] = []
        var last: UInt8?
        for byte in content.first == .pipe ? content.dropFirst() : content {
            if byte == .pipe, last != .backslash {
                cells.append(cell[...].trimmed.string)
                cell = []
            } else {
                if byte == .pipe { cell.removeLast() }
                cell.append(byte)
            }
            last = byte
        }
        if last != .pipe || !cell.isEmpty || cells.isEmpty { cells.append(cell[...].trimmed.string) }
        return cells
    }

    func dropping(_ columns: Int) -> MarkdownRow {
        var place = text.startIndex, width = 0
        while width < columns, place < content.startIndex {
            width += text[place].width
            place += 1
        }
        let rest = text[place...]
        return MarkdownRow(line: line, text: width > columns ? Array(repeating: .space, count: width - columns) + rest : rest)
    }

    private func rest(after length: Int) -> ArraySlice<UInt8>? {
        let end = content.startIndex + length
        return end < text.endIndex && text[end].isBlank ? text[end...].trimmed : nil
    }

    private static let imageLine = expression(#"^!\[((?:[^\[\]\\]|\\.|\[[^\[\]]*\])*)\]"# + MarkdownInline.address + "$")
}

private extension ArraySlice<UInt8> {
    var string: String { String(decoding: self, as: UTF8.self) }

    var trimmed: ArraySlice<UInt8> {
        guard let first = firstIndex(where: { !$0.isBlank }), let last = lastIndex(where: { !$0.isBlank }) else { return self[endIndex...] }
        return self[first...last]
    }

    var box: (done: Bool, text: ArraySlice<UInt8>)? {
        guard count > 4, self[startIndex] == .openBracket, self[startIndex + 2] == .closeBracket, self[startIndex + 3].isBlank else { return nil }
        let sign = self[startIndex + 1]
        guard sign == .space || sign == .x || sign == .capitalX else { return nil }
        return (sign != .space, dropFirst(3).trimmed)
    }
}

private extension UInt8 {
    static let tab = UInt8(ascii: "\t"), lineFeed = UInt8(ascii: "\n"), carriageReturn = UInt8(ascii: "\r")
    static let space = UInt8(ascii: " "), x = UInt8(ascii: "x"), capitalX = UInt8(ascii: "X"), zero = UInt8(ascii: "0")
    static let openBracket = UInt8(ascii: "["), closeBracket = UInt8(ascii: "]"), closeParenthesis = UInt8(ascii: ")")
    static let dash = UInt8(ascii: "-"), star = UInt8(ascii: "*"), plus = UInt8(ascii: "+"), underscore = UInt8(ascii: "_")
    static let backtick = UInt8(ascii: "`"), tilde = UInt8(ascii: "~"), numberSign = UInt8(ascii: "#"), quoteSign = UInt8(ascii: ">")
    static let pipe = UInt8(ascii: "|"), backslash = UInt8(ascii: "\\"), colon = UInt8(ascii: ":"), dot = UInt8(ascii: ".")
    static let exclamationMark = UInt8(ascii: "!")

    var isBlank: Bool { self == .space || (.tab ... .carriageReturn).contains(self) }
    var isDigit: Bool { (.zero ... .zero + 9).contains(self) }
    var width: Int { self == .tab ? 4 : 1 }
}
