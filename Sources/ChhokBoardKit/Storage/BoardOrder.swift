public enum BoardOrder {
    private static let step = 1000.0
    private static let smallestGap = 0.001
    private static let scrollEdge = 40.0

    public static func sorted(_ tasks: [BoardTask]) -> [BoardTask] {
        tasks.sorted(by: isBefore)
    }

    static func isBefore(_ left: BoardTask, _ right: BoardTask) -> Bool {
        switch (left.order, right.order) {
        case let (first?, second?) where first != second: first < second
        case (_?, nil): true
        case (nil, _?): false
        default: left.id < right.id
        }
    }

    public static func place(
        _ id: String, before next: String?, in column: [BoardTask], fixed: Set<String> = []
    ) -> [String: Double] {
        let current = sorted(column)
        let isMove = current.contains { $0.id == id }
        if isMove, next == id { return [:] }

        let others = current.filter { $0.id != id }
        let index = others.firstIndex { $0.id == next } ?? others.endIndex
        var ids = others.map(\.id)
        ids.insert(id, at: index)
        if isMove, ids == current.map(\.id) { return [:] }

        if let order = freeOrder(at: index, in: others) { return [id: order] }

        if others.contains(where: { fixed.contains($0.id) }) {
            let known = others.filter { !fixed.contains($0.id) }
            return ordersBetweenFixed(id, at: index, in: others, fixed: fixed)
                ?? place(
                    id, before: others[index...].first { !fixed.contains($0.id) }?.id,
                    in: known + current.filter { $0.id == id }
                )
        }

        let old = Dictionary(current.map { ($0.id, $0.order) }, uniquingKeysWith: { first, _ in first })
        var changes: [String: Double] = [:]
        for (position, taskID) in ids.enumerated() {
            let order = Double(position + 1) * step
            if old[taskID] != order { changes[taskID] = order }
        }
        return changes
    }

    public static func slot(
        at y: Double, frames: [(id: String, minY: Double, maxY: Double)], dragging: String
    ) -> String? {
        frames
            .sorted { $0.minY < $1.minY }
            .first { $0.id != dragging && y < ($0.minY + $0.maxY) / 2 }?
            .id
    }

    public static func slot(
        at y: Double, frames: [(id: String, minY: Double, maxY: Double)], dragging: String, in column: [String]
    ) -> String? {
        if let next = slot(at: y, frames: frames, dragging: dragging) { return next }
        guard let last = column.lastIndex(where: { id in frames.contains { $0.id == id } }) else { return nil }
        return column[(last + 1)...].first { $0 != dragging }
    }

    public static func scrollDirection(at y: Double, top: Double, bottom: Double) -> Double {
        if y < top + scrollEdge { return -1 }
        return y > bottom - scrollEdge ? 1 : 0
    }

    private static func ordersBetweenFixed(
        _ id: String, at index: Int, in others: [BoardTask], fixed: Set<String>
    ) -> [String: Double]? {
        let above = others[..<index].lastIndex { fixed.contains($0.id) }
        let below = others[index...].firstIndex { fixed.contains($0.id) }
        if let above, others[above].order == nil { return nil }
        let start = above.map { $0 + 1 } ?? 0
        let ids = others[start..<index].map(\.id) + [id] + others[index..<(below ?? others.endIndex)].map(\.id)
        let lower = above.flatMap { others[$0].order }, upper = below.flatMap { others[$0].order }
        guard let orders = orders(count: ids.count, above: lower, below: upper) else { return nil }
        return Dictionary(uniqueKeysWithValues: zip(ids, orders))
    }

    private static func orders(count: Int, above lower: Double?, below upper: Double?) -> [Double]? {
        let even = (1...count).map { position -> Double in
            switch (lower, upper) {
            case let (lower?, upper?):
                let share = Double(position) / Double(count + 1)
                return lower * (1 - share) + upper * share
            case let (lower?, nil): return lower + Double(position) * step
            case let (nil, upper?): return upper - Double(count + 1 - position) * step
            case (nil, nil): return Double(position) * step
            }
        }
        if isRising(even, above: lower, below: upper) { return even }
        let near: [Double]
        if let lower {
            near = Array(sequence(first: lower.nextUp, next: \.nextUp).prefix(count))
        } else if let upper {
            near = Array(sequence(first: upper.nextDown, next: \.nextDown).prefix(count)).reversed()
        } else {
            return nil
        }
        return isRising(near, above: lower, below: upper) ? near : nil
    }

    private static func isRising(_ orders: [Double], above lower: Double?, below upper: Double?) -> Bool {
        let all = [lower].compactMap(\.self) + orders + [upper].compactMap(\.self)
        return orders.allSatisfy(\.isFinite) && zip(all, all.dropFirst()).allSatisfy { $0 < $1 }
    }

    private static func freeOrder(at index: Int, in tasks: [BoardTask]) -> Double? {
        if tasks.isEmpty { return step }
        if index == tasks.startIndex {
            guard let first = tasks[index].order else { return nil }
            let order = first - step
            return order.isFinite && order < first ? order : nil
        }
        guard let previous = tasks[index - 1].order else { return nil }
        if index == tasks.endIndex {
            let order = previous + step
            return order.isFinite && order > previous ? order : nil
        }
        guard let next = tasks[index].order, next - previous >= smallestGap else { return nil }
        let middle = previous / 2 + next / 2
        return middle.isFinite && previous < middle && middle < next ? middle : nil
    }
}
