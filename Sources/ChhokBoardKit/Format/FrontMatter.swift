public enum FormatError: Error, Equatable, Sendable {
    case missingHeader, unclosedHeader, badLine(Int), badValue(key: String, value: String), missingKey(String)
}

public struct FrontMatter: Equatable, Sendable {
    public enum Value: Equatable, Sendable {
        case scalar(String), list([String]), block([String])
    }

    private var byteOrderMark = ""
    private var opening = Line(text: "---", ending: "\n")
    private var entries: [Entry] = []
    private var closing = Line(text: "---", ending: "\n")
    private var separator = ""
    private var rawBody = ""

    private var lineEnd: String { opening.ending }

    public init() {}

    public init(text: String) throws(FormatError) {
        var scalars = text.unicodeScalars[...]
        if scalars.first == "\u{FEFF}" {
            byteOrderMark = "\u{FEFF}"
            scalars.removeFirst()
        }
        let lines = Line.split(scalars)
        guard let first = lines.first, first.isFence else { throw .missingHeader }
        guard let end = lines.dropFirst().firstIndex(where: \.isFence) else { throw .unclosedHeader }
        opening = first
        closing = lines[end]

        var keys: Set<String> = []
        for index in 1..<end {
            let line = lines[index]
            if line.continuesEntry {
                if entries.isEmpty { entries.append(Entry(key: nil, lines: [])) }
                entries[entries.count - 1].lines.append(line)
            } else if let key = line.keyAndValue?.key, keys.insert(key).inserted {
                entries.append(Entry(key: key, lines: [line]))
            } else {
                throw .badLine(index + 1)
            }
        }

        var rest = lines[(end + 1)...]
        if let blank = rest.first, blank.text.isEmpty {
            separator = blank.ending
            rest.removeFirst()
        }
        rawBody = rest.map(\.raw).joined()
    }

    public var body: String {
        get { Self.replaceLineEnds(in: rawBody, with: "\n") }
        set {
            let new = Self.replaceLineEnds(in: newValue, with: lineEnd)
            if !new.isEmpty {
                if closing.ending.isEmpty { closing.ending = lineEnd }
                let startsWithEmptyLine = Line.split(new.unicodeScalars[...]).first?.text.isEmpty == true
                if separator.isEmpty, rawBody.isEmpty || startsWithEmptyLine { separator = lineEnd }
            }
            rawBody = new
        }
    }

    public var text: String {
        byteOrderMark + opening.raw + entries.flatMap(\.lines).map(\.raw).joined() + closing.raw + separator + rawBody
    }

    public subscript(key: String) -> Value? {
        entries.first { $0.key == key }?.value
    }

    func isRaw(_ key: String) -> Bool {
        entries.contains { $0.key == key && $0.knownValue == nil }
    }

    public mutating func set(_ key: String, to value: Value?) {
        let index = entries.firstIndex { $0.key == key }
        guard let value else {
            guard let index else { return }
            let comments = entries[index].linesToKeep.map(\.withoutIndent)
            entries[index] = Entry(key: nil, lines: comments)
            return
        }
        var lines = Self.write(key, value).map { Line(text: $0, ending: lineEnd) }
        if let index {
            lines[0].ending = entries[index].lines[0].ending
            entries[index].lines = lines + entries[index].linesToKeep
        } else {
            entries.append(Entry(key: key, lines: lines))
        }
    }

    private static func write(_ key: String, _ value: Value) -> [String] {
        switch value {
        case .scalar(let text):
            ["\(key): \(YAMLText.write(text))"]
        case .list(let items):
            ["\(key): [\(items.map { YAMLText.write($0, inline: true) }.joined(separator: ", "))]"]
        case .block(let items) where items.isEmpty:
            ["\(key): []"]
        case .block(let items):
            ["\(key):"] + items.map { "  - \(YAMLText.write($0))" }
        }
    }

    private static func replaceLineEnds(in text: String, with lineEnd: String) -> String {
        Line.split(text.unicodeScalars[...])
            .map { $0.ending.isEmpty ? $0.text : $0.text + lineEnd }
            .joined()
    }
}

private typealias Scalars = Substring.UnicodeScalarView

private struct Line: Equatable, Sendable {
    var text: String
    var ending: String

    var raw: String { text + ending }
    var scalars: Scalars { text.unicodeScalars[...] }
    var isFence: Bool { String(scalars.trimmingEnd { $0.isBlank || $0 == "\r" }) == "---" }
    var isIndented: Bool { scalars.first?.isBlank == true }
    var withoutIndent: Line { Line(text: String(scalars.drop(while: \.isBlank)), ending: ending) }

    var listItem: Scalars? {
        let content = scalars.drop(while: \.isBlank)
        guard content.first == "-" else { return nil }
        let item = content.dropFirst()
        return item.first?.isBlank == false ? nil : item.trimmed
    }

    var continuesEntry: Bool {
        text.isEmpty || isIndented || scalars.first == "#" || listItem != nil
    }

    var keyAndValue: (key: String, value: Scalars)? {
        var rest = scalars
        while let colon = rest.firstIndex(of: ":") {
            rest = rest[rest.index(after: colon)...]
            if rest.first?.isBlank != false {
                let key = scalars[..<colon].trimmed
                return key.isEmpty ? nil : (String(key), rest.trimmed)
            }
        }
        return nil
    }

    static func split(_ scalars: Scalars) -> [Line] {
        var lines: [Line] = []
        var rest = scalars
        while let end = rest.firstIndex(of: "\n") {
            let line = rest[..<end]
            if line.last == "\r" {
                lines.append(Line(text: String(line.dropLast()), ending: "\r\n"))
            } else {
                lines.append(Line(text: String(line), ending: "\n"))
            }
            rest = rest[rest.index(after: end)...]
        }
        if !rest.isEmpty { lines.append(Line(text: String(rest), ending: "")) }
        return lines
    }
}

private struct Entry: Equatable, Sendable {
    var key: String?
    var lines: [Line]

    private var inlineValue: Scalars { lines[0].keyAndValue?.value ?? "".unicodeScalars[...] }

    private func isComment(_ line: Line) -> Bool {
        let isTextOfBlock = ["|", ">"].contains(inlineValue.first) && line.isIndented
        return line.scalars.trimmed.first == "#" && !isTextOfBlock
    }

    private var lastValueLine: Int {
        lines.indices.dropFirst().last { !lines[$0].scalars.trimmed.isEmpty && !isComment(lines[$0]) } ?? 0
    }

    var linesToKeep: [Line] {
        let last = lastValueLine
        return lines[...last].dropFirst().filter(isComment) + lines[(last + 1)...]
    }

    var value: FrontMatter.Value { knownValue ?? rawValue }

    var knownValue: FrontMatter.Value? {
        let inline = inlineValue
        let last = lastValueLine
        if last > 0 {
            return YAMLText.read(inline) == "" ? blockList(to: last) : nil
        }
        switch inline.first {
        case "[":
            return YAMLText.readList(inline).map { .list($0) }
        case "|", ">", "{", "&":
            return nil
        default:
            return YAMLText.read(inline).map { .scalar($0) }
        }
    }

    private func blockList(to last: Int) -> FrontMatter.Value? {
        let content = lines[1...last].filter { !$0.scalars.trimmed.isEmpty && !isComment($0) }
        let indent = content[0].scalars.prefix(while: \.isBlank).count
        var items: [String] = []
        for line in content {
            guard let item = line.listItem, line.scalars.prefix(while: \.isBlank).count == indent else { return nil }
            guard let text = YAMLText.readBlockItem(item) else { return nil }
            items.append(text)
        }
        return .list(items)
    }

    private var rawValue: FrontMatter.Value {
        .scalar(([String(inlineValue)] + lines[...lastValueLine].dropFirst().map(\.text)).joined(separator: "\n"))
    }
}

private enum YAMLText {
    private static let escapes: [(scalar: Unicode.Scalar, letter: Unicode.Scalar)] = [
        ("\"", "\""), ("\\", "\\"), ("\n", "n"), ("\r", "r"), ("\t", "t"),
    ]
    private static let readOnlyEscapes: [(scalar: Unicode.Scalar, letter: Unicode.Scalar)] = [
        ("\0", "0"), ("\u{7}", "a"), ("\u{8}", "b"), ("\u{B}", "v"), ("\u{C}", "f"), ("\u{1B}", "e"), ("/", "/"),
        (" ", " "), ("\u{85}", "N"), ("\u{A0}", "_"), ("\u{2028}", "L"), ("\u{2029}", "P"),
    ]

    static func write(_ text: String, inline: Bool = false) -> String {
        guard needsQuotes(text, inline: inline) else { return text }
        var quoted = "\"".unicodeScalars
        for scalar in text.unicodeScalars {
            if let escape = escapes.first(where: { $0.scalar == scalar }) {
                quoted.append("\\")
                quoted.append(escape.letter)
            } else if scalar.isControl {
                quoted.append(contentsOf: (scalar.value < 0x10 ? "\\x0" : "\\x").unicodeScalars)
                quoted.append(contentsOf: String(scalar.value, radix: 16, uppercase: true).unicodeScalars)
            } else {
                quoted.append(scalar)
            }
        }
        quoted.append("\"")
        return String(quoted)
    }

    private static func needsQuotes(_ text: String, inline: Bool) -> Bool {
        let scalars = text.unicodeScalars
        guard let first = scalars.first, let last = scalars.last else { return true }
        if first == " " || last == " " || last == ":" { return true }
        if "-?:,[]{}#&*!|>'\"%@`".unicodeScalars.contains(first) { return true }
        if ["true", "false", "yes", "no", "null", "~"].contains(text) { return true }
        if scalars.contains(where: \.isControl) { return true }
        if inline, scalars.contains(where: { ",[]{}".unicodeScalars.contains($0) }) { return true }
        return zip(scalars, scalars.dropFirst()).contains { $0 == (":", " ") || $0 == (" ", "#") }
    }

    static func read(_ scalars: Scalars) -> String? {
        var rest = scalars
        if rest.first == "\"" || rest.first == "'" {
            guard let text = readQuoted(&rest), isEnd(rest) else { return nil }
            return text
        }
        var previous: Unicode.Scalar = " "
        let comment = rest.indices.first { index in
            defer { previous = rest[index] }
            return rest[index] == "#" && previous.isBlank
        }
        return String(rest[..<(comment ?? rest.endIndex)].trimmed)
    }

    static func readBlockItem(_ scalars: Scalars) -> String? {
        if startsWithCheckBox(scalars) { return String(scalars) }
        guard scalars.first != "{", let text = read(scalars) else { return nil }
        let isQuoted = scalars.first == "\"" || scalars.first == "'"
        return !isQuoted && isKeyWithQuotes(text) ? nil : text
    }

    private static func startsWithCheckBox(_ scalars: Scalars) -> Bool {
        let boxes = ["[ ]", "[x]", "[X]"]
        return boxes.contains(String(scalars.prefix(3))) && [nil, " "].contains(scalars.dropFirst(3).first)
    }

    private static func isKeyWithQuotes(_ text: String) -> Bool {
        let scalars = text.unicodeScalars
        guard let colon = scalars.firstRange(of: ": ".unicodeScalars) else { return false }
        var rest = scalars[colon.upperBound...].drop(while: \.isBlank)
        guard let quote = rest.popFirst(), quote == "\"" || quote == "'" else { return false }
        while let scalar = rest.popFirst() {
            if scalar == "\\", quote == "\"" {
                rest = rest.dropFirst()
            } else if scalar == quote {
                guard quote == "'", rest.first == "'" else { return rest.isEmpty }
                rest.removeFirst()
            }
        }
        return true
    }

    static func readList(_ scalars: Scalars) -> [String]? {
        var rest = scalars.dropFirst().drop(while: \.isBlank)
        var items: [String] = []
        while let first = rest.first {
            switch first {
            case "]":
                return isEnd(rest.dropFirst()) ? items : nil
            case "\"", "'":
                guard let item = readQuoted(&rest) else { return nil }
                items.append(item)
            case ",", "[", "{":
                return nil
            default:
                let item = rest.prefix { $0 != "," && $0 != "]" }
                items.append(String(item.trimmed))
                rest = rest[item.endIndex...]
            }
            rest = rest.drop(while: \.isBlank)
            if rest.first == "," {
                rest = rest.dropFirst().drop(while: \.isBlank)
            } else if rest.first != "]" {
                return nil
            }
        }
        return nil
    }

    private static func readQuoted(_ rest: inout Scalars) -> String? {
        let quote = rest.removeFirst()
        var text = String.UnicodeScalarView()
        while let scalar = rest.popFirst() {
            if scalar == quote {
                guard quote == "'", rest.first == "'" else { return String(text) }
                rest.removeFirst()
                text.append("'")
            } else if scalar == "\\", quote == "\"" {
                guard let escaped = readEscape(&rest) else { return nil }
                text.append(escaped)
            } else {
                text.append(scalar)
            }
        }
        return nil
    }

    private static func readEscape(_ rest: inout Scalars) -> Unicode.Scalar? {
        guard let letter = rest.popFirst() else { return nil }
        switch letter {
        case "x":
            return readHex(&rest, digits: 2).flatMap(Unicode.Scalar.init)
        case "u":
            guard let unit = readHex(&rest, digits: 4) else { return nil }
            guard (0xD800..<0xDC00).contains(unit) else { return Unicode.Scalar(unit) }
            guard rest.popFirst() == "\\", rest.popFirst() == "u",
                  let low = readHex(&rest, digits: 4), (0xDC00..<0xE000).contains(low) else { return nil }
            return Unicode.Scalar(0x10000 + (unit - 0xD800) << 10 + (low - 0xDC00))
        case "U":
            return readHex(&rest, digits: 8).flatMap(Unicode.Scalar.init)
        default:
            return (escapes + readOnlyEscapes).first { $0.letter == letter }?.scalar
        }
    }

    private static func readHex(_ rest: inout Scalars, digits count: Int) -> UInt32? {
        let digits = rest.prefix(count)
        guard digits.count == count, digits.allSatisfy(\.properties.isASCIIHexDigit) else { return nil }
        rest = rest.dropFirst(count)
        return UInt32(String(digits), radix: 16)
    }

    private static func isEnd(_ rest: Scalars) -> Bool {
        rest.isEmpty || rest.first?.isBlank == true && [nil, "#"].contains(rest.trimmed.first)
    }
}

private extension Unicode.Scalar {
    var isBlank: Bool { self == " " || self == "\t" }
    var isControl: Bool { properties.generalCategory == .control }
}

private extension Substring.UnicodeScalarView {
    var trimmed: Self { drop(while: \.isBlank).trimmingEnd(where: \.isBlank) }

    func trimmingEnd(where isRemoved: (Unicode.Scalar) -> Bool) -> Self {
        guard let last = lastIndex(where: { !isRemoved($0) }) else { return self[endIndex...] }
        return self[...last]
    }
}
