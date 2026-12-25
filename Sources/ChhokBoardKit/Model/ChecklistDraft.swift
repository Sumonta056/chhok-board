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

    public mutating func update(from items: [ChecklistItem]) {
        guard items.cleaned != self.items else { return }
        let old = rows
        var unused = old.filter { !$0.isEmpty }
        var next = items.map { item in
            unused.firstIndex { $0.item == item.cleaned }.map { unused.remove(at: $0) }
        }
        for (index, item) in items.enumerated() where next[index] == nil {
            guard let match = unused.firstIndex(where: { $0.item.text == item.cleaned.text }) else { continue }
            next[index] = unused.remove(at: match)
            next[index]?.done = item.done
        }
        rows = zip(items, next).compactMap { item, row in item.isEmpty ? nil : row ?? Row(item) }
        putBackEmptyRows(of: old)
        if !old.contains(where: \.isEmpty) { putEmptyItems(of: items) }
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
