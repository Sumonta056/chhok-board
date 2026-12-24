import Foundation

public enum StatusColor: String, CaseIterable, Sendable {
    case blue, amber, green, purple, teal, pink
}

public struct BoardStatus: Equatable, Identifiable, Sendable {
    public var name: String
    public var color: StatusColor
    public var closed: Bool

    public var id: String { name }
}

public enum StatusError: Error, Equatable, Sendable {
    case emptyName, duplicateName, badCharacter, lastOpen, lastClosed
}

extension StatusError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .emptyName: "The Status needs a name."
        case .duplicateName: "The Project already has a Status with this name."
        case .badCharacter: "The name of a Status cannot have the character | or a line break."
        case .lastOpen: "The Project needs one open Status."
        case .lastClosed: "The Project needs one closed Status."
        }
    }
}

public struct BoardProject: Equatable, Identifiable, Sendable {
    public let id: String
    public var name: String
    public var icon = "board"
    public var repository: String?
    public private(set) var statuses = [
        BoardStatus(name: "To Do", color: .blue, closed: false),
        BoardStatus(name: "In Progress", color: .amber, closed: false),
        BoardStatus(name: "Done", color: .green, closed: true),
    ]

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(id: String, name: String, statuses: [BoardStatus]) {
        self.init(id: id, name: name)
        self.statuses = statuses
    }

    public func status(named name: String) -> BoardStatus? {
        statuses.first { $0.name == name }
    }

    public mutating func addStatus(_ name: String) throws(StatusError) {
        let name = try Self.usableName(name, others: statuses)
        let colors = StatusColor.allCases
        let color = colors.first { color in !statuses.contains { $0.color == color } }
            ?? colors[statuses.count % colors.count]
        let index = statuses.firstIndex(where: \.closed) ?? statuses.endIndex
        statuses.insert(BoardStatus(name: name, color: color, closed: false), at: index)
    }

    public mutating func renameStatus(_ old: String, to new: String) throws(StatusError) {
        guard let index = index(of: old) else { return }
        statuses[index].name = try Self.usableName(new, others: others(than: index))
    }

    public mutating func removeStatus(_ name: String) throws(StatusError) {
        guard let index = index(of: name) else { return }
        try checkIsNotLast(index)
        statuses.remove(at: index)
    }

    public mutating func moveStatus(from: Int, to: Int) {
        guard statuses.indices.contains(from), statuses.indices.contains(to) else { return }
        statuses.insert(statuses.remove(at: from), at: to)
    }

    public mutating func setClosed(_ closed: Bool, for name: String) throws(StatusError) {
        guard let index = index(of: name), statuses[index].closed != closed else { return }
        try checkIsNotLast(index)
        statuses[index].closed = closed
    }

    public mutating func setColor(_ color: StatusColor, for name: String) {
        guard let index = index(of: name) else { return }
        statuses[index].color = color
    }

    public static func folderName(for name: String, avoiding used: Set<String>) -> String {
        let used = Set(used.map(withoutCase))
        let base = folderBase(for: name)
        var folder = base
        var number = 2
        while used.contains(withoutCase(folder)) {
            folder = "\(base)-\(number)"
            number += 1
        }
        return folder
    }

    private func index(of name: String) -> Int? {
        statuses.firstIndex { $0.name == name }
    }

    private func others(than index: Int) -> [BoardStatus] {
        Array(statuses[..<index] + statuses[(index + 1)...])
    }

    private func checkIsNotLast(_ index: Int) throws(StatusError) {
        let closed = statuses[index].closed
        guard others(than: index).contains(where: { $0.closed == closed }) else {
            throw closed ? .lastClosed : .lastOpen
        }
    }

    private static func usableName(_ text: String, others: [BoardStatus]) throws(StatusError) -> String {
        let name = text.trimmingCharacters(in: BoardStatus.blanks)
        if name.isEmpty { throw .emptyName }
        if name.unicodeScalars.contains(where: { $0 == "|" || CharacterSet.newlines.contains($0) }) {
            throw .badCharacter
        }
        if others.contains(where: { $0.hasSameName(as: name) }) { throw .duplicateName }
        return name
    }

    private static func withoutCase(_ name: String) -> String {
        name.uppercased().lowercased()
    }

    private static func folderBase(for name: String) -> String {
        var words = String.UnicodeScalarView()
        var isBetweenWords = true
        for scalar in name.lowercased().unicodeScalars where scalar != "\u{200C}" && scalar != "\u{200D}" {
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber:
                if isBetweenWords, !words.isEmpty { words.append("-") }
                words.append(scalar)
                isBetweenWords = false
            case .nonspacingMark, .spacingMark, .enclosingMark:
                if !isBetweenWords { words.append(scalar) }
            default:
                isBetweenWords = true
            }
        }

        var base = ""
        var length = 0
        for character in String(words).prefix(80) {
            length += String(character).decomposedStringWithCanonicalMapping.utf16.count
            if length > 240 { break }
            base.append(character)
        }
        if base.last == "-" { base.removeLast() }
        return base.isEmpty ? "project" : base
    }
}

extension BoardStatus {
    static let blanks = CharacterSet(charactersIn: " \t")

    func hasSameName(as other: String) -> Bool {
        name.lowercased() == other.lowercased()
    }
}
