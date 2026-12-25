import Foundation

public struct ChecklistDraft: Equatable, Sendable {
    public struct Row: Equatable, Identifiable, Sendable {
        public let id: UUID
        public fileprivate(set) var text: String
        public fileprivate(set) var done: Bool

        fileprivate init(_ item: ChecklistItem) {
            id = UUID()
            text = item.text
            done = item.done
        }

        fileprivate var item: ChecklistItem { ChecklistItem(text: text.singleLine, done: done) }
        fileprivate var isEmpty: Bool { item.isEmpty }
    }

    public private(set) var rows: [Row]

    public init(_ items: [ChecklistItem]) {
        rows = items.map(Row.init)
    }

    public var items: [ChecklistItem] { rows.map(\.item).withoutEmptyItems }

    public mutating func setText(_ text: String, of id: UUID) {
        if let index = index(of: id) { rows[index].text = text }
    }

    public mutating func setDone(_ done: Bool, of id: UUID) {
        if let index = index(of: id) { rows[index].done = done }
    }

    public mutating func add() -> UUID {
        if let last = rows.last, last.isEmpty { return last.id }
        let row = Row(ChecklistItem(text: "", done: false))
        rows.append(row)
        return row.id
    }

    public mutating func pressReturn(in id: UUID) -> UUID? {
        guard let index = index(of: id) else { return nil }
        return index == rows.count - 1 ? add() : rows[index + 1].id
    }

    public mutating func pressDelete(in id: UUID) -> UUID? {
        guard let index = index(of: id), rows[index].text.isEmpty else { return nil }
        rows.remove(at: index)
        return rows.isEmpty ? nil : rows[max(index - 1, 0)].id
    }

    public mutating func remove(_ id: UUID) {
        rows.removeAll { $0.id == id }
    }

    public mutating func move(_ id: UUID, to place: Int) {
        guard let index = index(of: id) else { return }
        let row = rows.remove(at: index)
        rows.insert(row, at: min(max(place, 0), rows.count))
    }

    public mutating func drag(_ id: UUID, to y: Double, middles: [UUID: Double]) {
        guard let index = index(of: id) else { return }
        let row = rows.remove(at: index)
        let before = rows.lastIndex { middles[$0.id].map { $0 < y } ?? false }
        rows.insert(row, at: before.map { $0 + 1 } ?? 0)
    }

    public mutating func update(from items: [ChecklistItem], keeping kept: UUID? = nil) {
        guard items.cleaned != self.items else { return }
        let old = rows
        rows = Self.matched(items.filter { !$0.isEmpty }, with: old.filter { !$0.isEmpty })
        putBackEmptyRows(of: old)
        if !old.contains(where: \.isEmpty) { putEmptyItems(of: items) }
        if let kept, let index = old.firstIndex(where: { $0.id == kept }), self.index(of: kept) == nil {
            put(old[index], after: index > 0 ? old[index - 1].id : nil, isFirst: index == 0)
        }
    }

    private static func matched(_ items: [ChecklistItem], with old: [Row]) -> [Row] {
        let new = items.map(\.cleaned)
        var next = [Int?](repeating: nil, count: new.count)
        var unused = IndexSet(old.indices)
        func match(_ index: Int, _ row: Int) {
            next[index] = row
            unused.remove(row)
        }

        let shorter = min(old.count, new.count)
        let start = (0..<shorter).first { old[$0].item != new[$0] } ?? shorter
        let end = (0..<shorter - start).first { old[old.count - 1 - $0].item != new[new.count - 1 - $0] } ?? shorter - start
        for index in 0..<start { match(index, index) }
        for index in 0..<end { match(new.count - 1 - index, old.count - 1 - index) }
        for index in new.indices where next[index] == nil {
            if let row = unused.first(where: { old[$0].item == new[index] }) { match(index, row) }
        }
        for index in new.indices where next[index] == nil {
            if let row = unused.first(where: { old[$0].item.text == new[index].text }) { match(index, row) }
        }

        let sameText = next
        for pair in changedPairs(new, sameText, old, unused) where next[pair.index] == nil && unused.contains(pair.row) {
            match(pair.index, pair.row)
        }
        return new.indices.map { index in
            guard let place = next[index] else { return Row(items[index]) }
            var row = old[place]
            row.done = items[index].done
            if sameText[index] == nil { row.text = items[index].text }
            return row
        }
    }

    private static func changedPairs(
        _ new: [ChecklistItem], _ matches: [Int?], _ old: [Row], _ unused: IndexSet
    ) -> [(index: Int, row: Int)] {
        let places = Set(matches.compactMap(\.self))
        var rowsBetween: [[Int?]: [Int]] = [:]
        for row in unused {
            let neighbours = [(0..<row).last(where: places.contains), (row..<old.count).first(where: places.contains)]
            rowsBetween[neighbours, default: []].append(row)
        }
        var pairs: [(index: Int, row: Int, likeness: Int)] = []
        for index in new.indices where matches[index] == nil {
            let neighbours = [matches[..<index].last { $0 != nil } ?? nil, matches[index...].first { $0 != nil } ?? nil]
            for row in rowsBetween[neighbours] ?? [] {
                pairs.append((index, row, old[row].item.text.likeness(to: new[index].text)))
            }
        }
        return pairs
            .sorted { ($1.likeness, $0.row, $0.index) < ($0.likeness, $1.row, $1.index) }
            .map { ($0.index, $0.row) }
    }

    private mutating func putBackEmptyRows(of old: [Row]) {
        let end = old.lastIndex { !$0.isEmpty } ?? -1
        for (index, row) in old.enumerated() where row.isEmpty {
            let before = index > end ? rows.last?.id : old[..<index].last { !$0.isEmpty }?.id
            put(row, after: before, isFirst: before == nil && index < end)
        }
    }

    private mutating func putEmptyItems(of items: [ChecklistItem]) {
        for (index, item) in items.enumerated() where item.isEmpty { rows.insert(Row(item), at: min(index, rows.count)) }
    }

    private mutating func put(_ row: Row, after id: UUID?, isFirst: Bool) {
        var place = isFirst ? 0 : id.flatMap(index).map { $0 + 1 } ?? rows.count
        while place < rows.count, rows[place].isEmpty { place += 1 }
        rows.insert(row, at: place)
    }

    private func index(of id: UUID) -> Int? {
        rows.firstIndex { $0.id == id }
    }
}

extension [ChecklistItem] {
    var cleaned: [ChecklistItem] { map(\.cleaned).withoutEmptyItems }

    fileprivate var withoutEmptyItems: [ChecklistItem] { filter { !$0.isEmpty } }
}

private extension ChecklistItem {
    var cleaned: ChecklistItem { ChecklistItem(text: text.singleLine, done: done) }
    var isEmpty: Bool { text.singleLine.cleanName.isEmpty }
}

private extension String {
    func likeness(to other: String) -> Int {
        let start = zip(self, other).prefix { $0 == $1 }.count
        let end = zip(dropFirst(start).reversed(), other.dropFirst(start).reversed()).prefix { $0 == $1 }.count
        return start + end
    }
}
