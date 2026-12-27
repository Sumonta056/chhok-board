import Foundation

public struct LivePiece: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case text, heading(Int), code, block(MarkdownBlock)
    }

    public enum Marker: Equatable, Sendable {
        case bullet, number(String), box(Bool)
    }

    public struct Lead: Equatable, Sendable {
        public var quotes = 0
        public var level = 0
        public var marker: Marker?
        public var length = 0
    }

    public struct Signs: Equatable, Sendable {
        public var styles: [StyledRange] = []
        public var hidden: [NSRange] = []
    }

    public let text: String
    public let kind: Kind
    public let lead: Lead
    public let cursor: NSRange?

    public var length: Int { text.utf16.count }

    public var block: MarkdownBlock? {
        if case .block(let block) = kind { block } else { nil }
    }

    public var showsLead: Bool {
        guard let cursor, lead.length > 0 else { return false }
        if case .heading = kind { return true }
        return cursor.location < lead.length
    }

    public var signs: Signs {
        var signs = Signs()
        switch kind {
        case .block: return signs
        case .code:
            let text = text as NSString
            for line in MarkdownLines(text).all where line.range.length > 0 {
                signs.styles.append(StyledRange(range: line.range, style: line.kind == .fence ? .marker : .code))
            }
            return signs
        case .heading(let level): signs.styles.append(StyledRange(range: NSRange(location: 0, length: length), style: .heading(level)))
        case .text: break
        }
        func add(_ sign: NSRange, isShown: Bool) {
            if isShown { signs.styles.append(StyledRange(range: sign, style: .marker)) } else { signs.hidden.append(sign) }
        }
        if lead.length > 0 { add(NSRange(location: 0, length: lead.length), isShown: showsLead) }
        for span in MarkdownStyler.spans(in: text, from: lead.length) {
            signs.styles.append(StyledRange(range: span.content, style: span.style))
            let isShown = cursor.map { $0.location <= span.close.upperBound && $0.upperBound >= span.open.location } ?? false
            add(span.open, isShown: isShown)
            add(span.close, isShown: isShown)
        }
        return signs
    }

    public func toggle(at place: Int, selection: NSRange) -> TextEdit? {
        guard case .box(let done) = lead.marker else { return nil }
        let box = (text as NSString).range(of: "[", options: .literal, range: NSRange(location: 0, length: lead.length))
        guard box.location != NSNotFound else { return nil }
        return TextEdit(range: NSRange(location: place + box.location + 1, length: 1), replacement: done ? " " : "x", selection: selection)
    }
}

public enum LiveMarkdown {
    private static let heading = expression(#"^ {0,3}(#{1,6})[ \t]+"#)
    private static let start = expression(#"^((?:[ \t]*>[ \t]?)*)(?:([ \t]*)([-*+]|\d{1,9}[.)])[ \t]+(?:\[([ xX])\][ \t]+)?)?"#)

    public static func pieces(in text: String, cursor: NSRange?) -> [LivePiece] {
        let text = text as NSString
        let lines = MarkdownLines(text).all
        var pieces: [LivePiece] = []
        var levels: [Int] = []
        var next = 0

        func add(_ count: Int, _ kind: LivePiece.Kind, lead: LivePiece.Lead = .init()) {
            let start = lines[next].range.location, last = next + count
            let end = last < lines.count ? lines[last].range.location : text.length
            let content = lines[last - 1].range.upperBound
            var inside: NSRange?
            if let cursor, cursor.location <= content, cursor.upperBound >= start {
                let from = max(cursor.location, start)
                inside = NSRange(location: from - start, length: min(cursor.upperBound, content) - from)
            }
            pieces.append(LivePiece(text: text.substring(with: NSRange(location: start, length: end - start)), kind: kind, lead: lead, cursor: inside))
            next = last
        }

        while next < lines.count {
            if lines[next].kind == .fence {
                let end = lines[(next + 1)...].firstIndex { $0.kind == .fence } ?? lines.count - 1
                levels = []
                add(end - next + 1, .code)
                continue
            }
            let line = text.substring(with: lines[next].range)
            if let (count, block) = block(at: next, line, in: lines, of: text) {
                add(count, .block(block))
                continue
            }
            let (kind, lead) = look(of: line, levels: &levels)
            add(1, kind, lead: lead)
        }
        return pieces
    }

    public static func link(at place: Int, in line: String) -> URL? {
        let span = MarkdownStyler.spans(in: line, from: 0).first {
            $0.style == .link && NSLocationInRange(place, NSRange(location: $0.open.location, length: $0.close.upperBound - $0.open.location))
        }
        guard let span else { return nil }
        let source = NSRange(location: span.open.location, length: span.close.upperBound - span.open.location)
        return MarkdownInline.attributed((line as NSString).substring(with: source)).runs.lazy.compactMap(\.link).first
    }

    private static func look(of line: String, levels: inout [Int]) -> (LivePiece.Kind, LivePiece.Lead) {
        var lead = LivePiece.Lead()
        guard let first = line.unicodeScalars.first(where: { $0 != " " && $0 != "\t" }) else { return (.text, lead) }
        let isIndented = line.first == " " || line.first == "\t"
        let all = NSRange(location: 0, length: line.utf16.count)
        if first == "#", let match = heading.firstMatch(in: line, range: all) {
            levels = []
            lead.length = match.range.length
            return (.heading(match.range(at: 1).length), lead)
        }
        guard "-*+>0123456789".unicodeScalars.contains(first), let match = start.firstMatch(in: line, range: all), match.range.length > 0 else {
            if !isIndented { levels = [] }
            return (.text, lead)
        }
        func part(_ index: Int) -> String? { Range(match.range(at: index), in: line).map { String(line[$0]) } }
        lead.length = match.range.length
        lead.quotes = part(1)?.count { $0 == ">" } ?? 0
        guard let sign = part(3) else {
            levels = []
            return (.text, lead)
        }
        let indent = (part(2) ?? "").reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        while let last = levels.last, indent <= last + 1 { levels.removeLast() }
        lead.level = levels.count
        levels.append(indent)
        lead.marker = part(4).map { .box($0 != " ") } ?? (sign.first?.isNumber == true ? .number(sign) : .bullet)
        return (.text, lead)
    }

    private static func block(
        at place: Int, _ line: String, in lines: [(range: NSRange, kind: MarkdownLines.Kind)], of text: NSString
    ) -> (Int, MarkdownBlock)? {
        guard let first = line.unicodeScalars.first(where: { $0 != " " && $0 != "\t" }) else { return nil }
        if "!-*_".unicodeScalars.contains(first), case let blocks = MarkdownParser.blocks(in: line), blocks.count == 1 {
            switch blocks[0] {
            case .image, .rule: return (1, blocks[0])
            default: break
            }
        }
        guard line.contains("|"), place + 1 < lines.count, lines[place + 1].kind == .text else { return nil }
        let sides = text.substring(with: lines[place + 1].range)
        guard sides.contains("-"), sides.allSatisfy({ "|:- \t".contains($0) }) else { return nil }
        var end = place + 2
        while end < lines.count, lines[end].kind == .text, text.substring(with: lines[end].range).contains("|") { end += 1 }
        let start = lines[place].range.location
        let blocks = MarkdownParser.blocks(in: text.substring(with: NSRange(location: start, length: lines[end - 1].range.upperBound - start)))
        guard blocks.count == 1, case .table = blocks[0] else { return nil }
        return (end - place, blocks[0])
    }
}
