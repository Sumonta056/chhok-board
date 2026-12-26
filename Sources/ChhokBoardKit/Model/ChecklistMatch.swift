struct ChecklistMatch {
    private struct Neighbours: Hashable {
        let before: Int?, after: Int?
    }

    private static let mostPairs = 2500

    private let old: [ChecklistItem]
    private let new: [ChecklistItem]
    private(set) var oldPlaces: [Int?]
    private var isUsed: [Bool]

    init(old: [ChecklistItem], new: [ChecklistItem]) {
        self.old = old
        self.new = new
        oldPlaces = Array(repeating: nil, count: new.count)
        isUsed = Array(repeating: false, count: old.count)
    }

    mutating func pairEqualEnds() {
        var start = 0, end = 0
        let shorter = min(old.count, new.count)
        while start < shorter, old[start] == new[start] {
            pair(start, with: start)
            start += 1
        }
        while end < shorter - start, old[old.count - 1 - end] == new[new.count - 1 - end] {
            pair(new.count - 1 - end, with: old.count - 1 - end)
            end += 1
        }
    }

    mutating func pairEqual<Key: Hashable>(by key: (ChecklistItem) -> Key) {
        var places: [Key: [Int]] = [:]
        for place in old.indices.reversed() where !isUsed[place] { places[key(old[place]), default: []].append(place) }
        for index in new.indices where oldPlaces[index] == nil {
            if let place = places[key(new[index])]?.popLast() { pair(index, with: place) }
        }
    }

    mutating func pairSimilar() {
        var groups: [Neighbours: (new: [Int], old: [Int])] = [:]
        for (index, neighbours) in Self.neighbours(oldPlaces).enumerated() where oldPlaces[index] == nil {
            groups[neighbours, default: ([], [])].new.append(index)
        }
        for (place, neighbours) in Self.neighbours(old.indices.map { isUsed[$0] ? $0 : nil }).enumerated() where !isUsed[place] {
            groups[neighbours, default: ([], [])].old.append(place)
        }
        for group in groups.values {
            if group.new.count * group.old.count > Self.mostPairs {
                for (index, place) in zip(group.new, group.old) { pair(index, with: place) }
            } else {
                pairMostSimilar(group.new, group.old)
            }
        }
    }

    private mutating func pairMostSimilar(_ indices: [Int], _ places: [Int]) {
        let texts = places.map { (place: $0, text: Array(old[$0].text)) }
        let pairs = indices.flatMap { index in
            let text = Array(new[index].text)
            return texts.map { (index: index, place: $0.place, likeness: $0.text.likeness(to: text)) }
        }
        for next in pairs.sorted(by: { ($1.likeness, $0.place, $0.index) < ($0.likeness, $1.place, $1.index) })
        where oldPlaces[next.index] == nil && !isUsed[next.place] {
            pair(next.index, with: next.place)
        }
    }

    private mutating func pair(_ index: Int, with place: Int) {
        oldPlaces[index] = place
        isUsed[place] = true
    }

    private static func neighbours(_ places: [Int?]) -> [Neighbours] {
        zip(lastPlaces(places), lastPlaces(places.reversed()).reversed()).map(Neighbours.init)
    }

    private static func lastPlaces(_ places: [Int?]) -> [Int?] {
        var last: Int?
        return places.map { place in
            defer { last = place ?? last }
            return last
        }
    }
}

extension [Character] {
    func likeness(to other: [Character]) -> Int {
        let start = zip(self, other).prefix { $0 == $1 }.count
        let end = zip(self[start...].reversed(), other[start...].reversed()).prefix { $0 == $1 }.count
        return start + end
    }
}
