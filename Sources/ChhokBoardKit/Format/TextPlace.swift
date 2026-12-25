public enum TextPlace {
    public static func moved(_ selection: Range<Int>, from old: String, to new: String) -> Range<Int> {
        let old = TextUnits(old)
        let new = TextUnits(new)
        let start = old.edge(atOrBefore: selection.lowerBound)
        let end = selection.isEmpty ? start : old.edge(atOrBefore: selection.upperBound)
        guard old.units != new.units else { return start..<end }
        let change = TextChange(from: old, to: new, near: [start, end])
        let first = change.place(of: start, besideNext: start < end || start == 0)
        let last = start < end ? change.place(of: end, besideNext: false) : first
        guard first != nil || last != nil else {
            let place = change.nearestPlace(to: start)
            return place..<place
        }
        let lower = first ?? change.nearestPlace(to: start)
        return lower..<max(lower, last ?? change.nearestPlace(to: end))
    }

    public static func merged(_ typed: String, over old: String, into new: String) -> (text: String, end: Int) {
        let before = TextUnits(old)
        let after = TextUnits(typed)
        var start = zip(before.units, after.units).prefix { $0 == $1 }.count
        while !before.isEdge(start) || !after.isEdge(start) { start -= 1 }
        var end = zip(before.units[start...].reversed(), after.units[start...].reversed()).prefix { $0 == $1 }.count
        while !before.isEdge(before.units.count - end) || !after.isEdge(after.units.count - end) { end -= 1 }
        let letters = after.units[start..<after.units.count - end]
        let place = moved(start..<before.units.count - end, from: old, to: new)
        let units = Array(new.utf16)
        let text = units[..<place.lowerBound] + letters + units[place.upperBound...]
        return (String(decoding: text, as: UTF16.self), place.lowerBound + letters.count)
    }
}

private struct TextUnits {
    let units: [UInt16]
    private let text: String

    init(_ text: String) {
        self.text = text
        units = Array(text.utf16)
    }

    func isEdge(_ offset: Int) -> Bool {
        String.Index(text.utf16.index(text.startIndex, offsetBy: offset), within: text) != nil
    }

    func edge(atOrBefore offset: Int) -> Int {
        var offset = min(max(offset, 0), units.count)
        while !isEdge(offset) { offset -= 1 }
        return offset
    }

    func edge(after offset: Int) -> Int {
        var offset = offset + 1
        while !isEdge(offset) { offset += 1 }
        return offset
    }
}

private struct TextChange {
    private enum Step {
        case lines, words, units

        var next: Step? {
            switch self {
            case .lines: .words
            case .words: .units
            case .units: nil
            }
        }

        func isEdge(between first: UInt16, and second: UInt16) -> Bool {
            let newline: UInt16 = 10
            let blanks: ClosedRange<UInt16> = 9...32
            return switch self {
            case .lines: first == newline
            case .words: blanks.contains(first) || blanks.contains(second)
            case .units: true
            }
        }
    }

    private let old: TextUnits
    private let new: TextUnits
    private let places: [Int]
    private var partners: [Int?]

    init(from old: TextUnits, to new: TextUnits, near places: [Int]) {
        self.old = old
        self.new = new
        self.places = places
        partners = Array(repeating: nil, count: old.units.count)
        compare(old.units.indices, new.units.indices, by: .lines)
    }

    func place(of offset: Int, besideNext: Bool) -> Int? {
        let count = old.units.count
        let previous = offset == 0 ? 0 : partner(of: old.edge(atOrBefore: offset - 1)..<offset)?.upperBound
        let next = offset == count ? new.units.count : partner(of: offset..<old.edge(after: offset))?.lowerBound
        return besideNext ? next ?? previous : previous ?? next
    }

    func nearestPlace(to offset: Int) -> Int {
        let before = partners[..<offset].lastIndex { $0 != nil }
        let after = partners[offset...].firstIndex { $0 != nil }
        let start = before.flatMap { partners[$0] }.map { $0 + 1 } ?? 0
        let end = after.flatMap { partners[$0] } ?? new.units.count
        let isNearStart = offset - (before.map { $0 + 1 } ?? 0) <= (after ?? old.units.count) - offset
        return new.edge(atOrBefore: isNearStart ? start : end)
    }

    private func partner(of letter: Range<Int>) -> Range<Int>? {
        guard let start = partners[letter.lowerBound],
              letter.allSatisfy({ partners[$0] == start + $0 - letter.lowerBound }),
              new.isEdge(start), new.isEdge(start + letter.count) else { return nil }
        return start..<start + letter.count
    }

    private mutating func compare(_ oldRange: Range<Int>, _ newRange: Range<Int>, by step: Step) {
        guard !oldRange.isEmpty, !newRange.isEmpty else { return }
        let oldParts = parts(of: old.units, in: oldRange, by: step)
        let newParts = parts(of: new.units, in: newRange, by: step)
        let pairs = old.units.withUnsafeBufferPointer { old in
            new.units.withUnsafeBufferPointer { new in
                equalPairs(oldParts.count - 1, newParts.count - 1) { first, second in
                    let start = oldParts[first]
                    let other = newParts[second]
                    let count = oldParts[first + 1] - start
                    guard count == newParts[second + 1] - other else { return false }
                    return (0..<count).allSatisfy { old[start + $0] == new[other + $0] }
                }
            }
        }
        var oldStart = oldRange.lowerBound
        var newStart = newRange.lowerBound
        for (first, second) in pairs + [(oldParts.count - 1, newParts.count - 1)] {
            let changed = oldStart..<oldParts[first]
            if let next = step.next, places.contains(where: { changed.lowerBound <= $0 && $0 <= changed.upperBound }) {
                compare(changed, newStart..<newParts[second], by: next)
            }
            guard first < oldParts.count - 1 else { break }
            for offset in 0..<oldParts[first + 1] - oldParts[first] {
                partners[oldParts[first] + offset] = newParts[second] + offset
            }
            oldStart = oldParts[first + 1]
            newStart = newParts[second + 1]
        }
    }

    private func parts(of units: [UInt16], in range: Range<Int>, by step: Step) -> [Int] {
        var starts = [range.lowerBound]
        for index in range.dropFirst() where step.isEdge(between: units[index - 1], and: units[index]) { starts.append(index) }
        return starts + [range.upperBound]
    }
}

private func equalPairs(_ oldCount: Int, _ newCount: Int, isSame: (Int, Int) -> Bool) -> [(Int, Int)] {
    let shortest = min(oldCount, newCount)
    var start = 0
    while start < shortest, isSame(start, start) { start += 1 }
    var end = 0
    while end < shortest - start, isSame(oldCount - 1 - end, newCount - 1 - end) { end += 1 }
    let middle = shortestChange(oldCount - start - end, newCount - start - end) { isSame(start + $0, start + $1) }
    return (0..<start).map { ($0, $0) }
        + middle.map { (start + $0, start + $1) }
        + (0..<end).reversed().map { (oldCount - 1 - $0, newCount - 1 - $0) }
}

private func shortestChange(_ oldCount: Int, _ newCount: Int, isSame: (Int, Int) -> Bool) -> [(Int, Int)] {
    guard oldCount > 0, newCount > 0 else { return [] }
    let limit = min(oldCount + newCount, 800)
    var reached = Array(repeating: 0, count: 2 * limit + 3)
    let center = limit + 1
    var steps: [[Int]] = []

    func isAdded(_ line: Int, _ changes: Int, _ reached: (Int) -> Int) -> Bool {
        line == -changes || (line != changes && reached(line - 1) < reached(line + 1))
    }

    for changes in 0...limit {
        steps.append(Array(reached[center - changes...center + changes]))
        for line in stride(from: -changes, through: changes, by: 2) {
            var first = isAdded(line, changes) { reached[center + $0] } ? reached[center + line + 1] : reached[center + line - 1] + 1
            while first < oldCount, first - line < newCount, isSame(first, first - line) { first += 1 }
            reached[center + line] = first
            guard first >= oldCount, first - line >= newCount else { continue }
            return path(to: (oldCount, newCount), through: steps)
        }
    }
    return []

    func path(to end: (Int, Int), through steps: [[Int]]) -> [(Int, Int)] {
        var pairs: [(Int, Int)] = []
        var (first, second) = end
        for changes in steps.indices.reversed() where changes > 0 {
            let line = first - second
            let last = { (line: Int) in steps[changes][line + changes] }
            let from = isAdded(line, changes, last) ? line + 1 : line - 1
            let start = last(from)
            while first > start, second > start - from {
                first -= 1
                second -= 1
                pairs.append((first, second))
            }
            (first, second) = (start, start - from)
        }
        while first > 0, second > 0 {
            first -= 1
            second -= 1
            pairs.append((first, second))
        }
        return pairs.reversed()
    }
}
