import Foundation

public struct ChecklistDraft: Equatable, Sendable {
    public struct Row: Equatable, Identifiable, Sendable {
        public let id: UUID
        public fileprivate(set) var text: String
        public fileprivate(set) var done: Bool
        fileprivate var removedText: String?

        fileprivate init(_ item: ChecklistItem) {
            id = UUID()
            text = item.text
            done = item.done
        }

        fileprivate var item: ChecklistItem { ChecklistItem(text: text.singleLine, done: done) }
        fileprivate var isEmpty: Bool { item.isEmpty }
        fileprivate var isRemoved: Bool { removedText.map { $0 == text.singleLine } ?? false }
    }

    public private(set) var rows: [Row]

    public init(_ items: [ChecklistItem]) {
        rows = items.map(Row.init)
    }

    public var items: [ChecklistItem] { rows.filter { !$0.isRemoved }.map(\.item).withoutEmptyItems }

    public mutating func setText(_ text: String, of id: UUID) {
        guard let index = index(of: id) else { return }
        rows[index].text = text
        if rows[index].removedText != text.singleLine { rows[index].removedText = nil }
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

    public mutating func finishText(of id: UUID) {
        guard let index = index(of: id), !rows[index].isRemoved else { return }
        rows[index].text = rows[index].text.singleLine
        rows[index].removedText = nil
    }

    public var hasRemovedItem: Bool { rows.contains(where: \.isRemoved) }

    public mutating func dropRemovedItems(except kept: UUID?) {
        rows.removeAll { $0.isRemoved && $0.id != kept }
    }

    public func hasDifferentItem(_ id: UUID, than seen: String) -> Bool {
        guard let index = index(of: id) else { return false }
        let old = Array(seen.singleLine), new = Array(rows[index].item.text)
        return old != new && 2 * old.likeness(to: new) < min(old.count, new.count)
    }

    public mutating func update(from items: [ChecklistItem], keeping kept: UUID? = nil) {
        let filled = items.filter { !$0.isEmpty }
        guard filled.map(\.cleaned) != self.items else { return }
        let old = self
        rows = Self.matched(filled, with: old.rows.filter { !$0.isEmpty })
        if old.rows.contains(where: \.isEmpty) {
            putBackEmptyRows(of: old.rows)
        } else if filled.count < items.count {
            var next = rows.makeIterator()
            rows = items.compactMap { $0.isEmpty ? Row($0) : next.next() }
        }
        if let kept { keep(kept, of: old) }
    }

    public mutating func keep(_ id: UUID, of old: ChecklistDraft) {
        guard index(of: id) == nil, let index = old.index(of: id) else { return }
        var row = old.rows[index]
        row.removedText = row.item.text
        let earlier = old.rows[..<index], later = old.rows[(index + 1)...]
        let places = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($1.id, $0) })
        let before = earlier.last { !$0.isEmpty && places[$0.id] != nil }.flatMap { places[$0.id] }
        let after = later.first { !$0.isEmpty && places[$0.id] != nil }.flatMap { places[$0.id] }
        var place = before.map { $0 + 1 } ?? after ?? 0
        let emptyRows = Set(earlier.filter(\.isEmpty).map(\.id))
        while place < rows.count, emptyRows.contains(rows[place].id) { place += 1 }
        rows.insert(row, at: place)
    }

    private static func matched(_ items: [ChecklistItem], with old: [Row]) -> [Row] {
        var match = ChecklistMatch(old: old.map(\.item), new: items.map(\.cleaned))
        match.pairEqualEnds()
        match.pairEqual(by: \.self)
        match.pairEqual(by: \.text)
        let sameText = match.oldPlaces
        match.pairSimilar()
        return items.indices.map { index in
            guard let place = match.oldPlaces[index] else { return Row(items[index]) }
            var row = old[place]
            row.done = items[index].done
            row.removedText = nil
            if sameText[index] == nil { row.text = items[index].text }
            return row
        }
    }

    private mutating func putBackEmptyRows(of old: [Row]) {
        let end = old.lastIndex { !$0.isEmpty } ?? -1
        let ids = Set(rows.map(\.id))
        var first: [Row] = [], last: [Row] = [], homeless: [Row] = [], following: [UUID: [Row]] = [:]
        var before: UUID?
        for (index, row) in old.enumerated() {
            if !row.isEmpty {
                before = row.id
            } else if index > end {
                last.append(row)
            } else if let before {
                if ids.contains(before) { following[before, default: []].append(row) } else { homeless.append(row) }
            } else {
                first.append(row)
            }
        }
        rows = first + rows.flatMap { [$0] + (following[$0.id] ?? []) } + homeless + last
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
