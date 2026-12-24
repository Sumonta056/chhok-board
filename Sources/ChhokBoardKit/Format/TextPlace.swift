public enum TextPlace {
    public static func moved(_ selection: Range<Int>, from old: String, to new: String) -> Range<Int> {
        let start = edge(at: selection.lowerBound, in: old)
        let end = selection.isEmpty ? start : edge(at: selection.upperBound, in: old)
        guard !old.utf16.elementsEqual(new.utf16) else { return start..<end }
        var change = TextChange(from: old, to: new)
        if start == end {
            let place = change.place(of: start, besideNext: start == 0)
            return place..<place
        }
        let first = change.place(of: start, besideNext: true)
        return first..<max(first, change.place(of: end, besideNext: false))
    }

    public static func merged(_ typed: String, over old: String, into new: String) -> (text: String, end: Int) {
        let before = Array(old)
        let after = Array(typed)
        let start = zip(before, after).prefix { $0 == $1 }.count
        let end = zip(before[start...].reversed(), after[start...].reversed()).prefix { $0 == $1 }.count
        let first = String(before[..<start]).utf16.count
        let removed = String(before[start..<before.count - end]).utf16.count
        let letters = Array(String(after[start..<after.count - end]).utf16)
        let place = moved(first..<first + removed, from: old, to: new)
        let units = Array(new.utf16)
        let text = units[..<place.lowerBound] + letters + units[place.upperBound...]
        return (String(decoding: text, as: UTF16.self), place.lowerBound + letters.count)
    }

    private static func edge(at offset: Int, in text: String) -> Int {
        var offset = min(max(offset, 0), text.utf16.count)
        while String.Index(text.utf16.index(text.startIndex, offsetBy: offset), within: text) == nil { offset -= 1 }
        return offset
    }
}

private struct TextChange {
    private let old: Lines
    private let new: Lines
    private let partners: [Int?]
    private var lastPart: ChangedPart?

    init(from old: String, to new: String) {
        self.old = Lines(old)
        self.new = Lines(new)
        partners = matches(of: self.old.texts, in: self.new.texts)
    }

    mutating func place(of offset: Int, besideNext: Bool) -> Int {
        let line = old.index(at: besideNext ? offset : offset - 1) ?? 0
        if partners.indices.contains(line), let partner = partners[line] {
            return new.starts[partner] + offset - old.starts[line]
        }
        let before = partners[..<line].lastIndex { $0 != nil }
        let after = partners[line...].firstIndex { $0 != nil }
        let oldLines = (before.map { $0 + 1 } ?? 0)..<(after ?? partners.count)
        let newLines = (before.flatMap { partners[$0] }.map { $0 + 1 } ?? 0)..<(after.flatMap { partners[$0] } ?? new.texts.count)
        if lastPart?.lines != oldLines {
            lastPart = ChangedPart(lines: oldLines, old: old.characters(in: oldLines), new: new.characters(in: newLines))
        }
        let place = lastPart?.place(of: offset - old.starts[oldLines.lowerBound], besideNext: besideNext) ?? 0
        return new.starts[newLines.lowerBound] + place
    }
}

private struct ChangedPart {
    let lines: Range<Int>
    private let old: [Character]
    private let new: [Character]
    private let partners: [Int?]

    init(lines: Range<Int>, old: [Character], new: [Character]) {
        self.lines = lines
        self.old = old
        self.new = new
        partners = matches(of: old, in: new)
    }

    func place(of offset: Int, besideNext: Bool) -> Int {
        var length = 0
        var index = 0
        while index < old.count, length < offset {
            length += old[index].utf16.count
            index += 1
        }
        let previous = index == 0 ? 0 : partners[index - 1].map { $0 + 1 }
        let next = index == old.count ? new.count : partners[index]
        let nearest = partners[..<index].last { $0 != nil }.flatMap { $0 }.map { $0 + 1 } ?? 0
        let place = (besideNext ? next ?? previous : previous ?? next) ?? nearest
        return new[..<place].reduce(0) { $0 + $1.utf16.count }
    }
}

private struct Lines {
    let texts: [ArraySlice<UInt16>]
    let starts: [Int]
    private let units: [UInt16]

    init(_ text: String) {
        units = Array(text.utf16)
        let newline = UInt16(UnicodeScalar("\n").value)
        var texts: [ArraySlice<UInt16>] = []
        var start = 0
        for index in units.indices where units[index] == newline {
            texts.append(units[start...index])
            start = index + 1
        }
        if start < units.count { texts.append(units[start...]) }
        self.texts = texts
        starts = texts.map(\.startIndex) + [units.count]
    }

    func index(at offset: Int) -> Int? {
        guard units.indices.contains(offset) else { return nil }
        return texts.firstIndex { $0.endIndex > offset }
    }

    func characters(in lines: Range<Int>) -> [Character] {
        Array(String(decoding: units[starts[lines.lowerBound]..<starts[lines.upperBound]], as: UTF16.self))
    }
}

private func matches<Item: Equatable>(of old: [Item], in new: [Item]) -> [Int?] {
    let limit = 500
    let start = zip(old, new).prefix { $0 == $1 }.count
    let end = zip(old[start...].reversed(), new[start...].reversed()).prefix { $0 == $1 }.count
    var partners: [Int?] = Array(repeating: nil, count: old.count)
    for index in 0..<start { partners[index] = index }
    for index in 0..<end { partners[old.count - 1 - index] = new.count - 1 - index }

    let oldMiddle = Array(old[start..<old.count - end])
    let newMiddle = Array(new[start..<new.count - end])
    guard !oldMiddle.isEmpty, !newMiddle.isEmpty, oldMiddle.count + newMiddle.count <= limit else { return partners }
    let difference = newMiddle.difference(from: oldMiddle)
    let removed = Set(difference.removals.map(\.offset))
    let inserted = Set(difference.insertions.map(\.offset))
    let stays = zip(oldMiddle.indices.filter { !removed.contains($0) }, newMiddle.indices.filter { !inserted.contains($0) })
    for (from, to) in stays { partners[start + from] = start + to }
    return partners
}

private extension CollectionDifference.Change {
    var offset: Int {
        switch self {
        case .insert(let offset, _, _), .remove(let offset, _, _): offset
        }
    }
}
