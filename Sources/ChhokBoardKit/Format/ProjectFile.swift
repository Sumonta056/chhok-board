import Foundation

public enum ProjectFile {
    public static func decode(_ text: String, id: String) throws(FormatError) -> BoardProject {
        try decode(FrontMatter(text: text), id: id)
    }

    public static func encode(_ project: BoardProject, over text: String?) throws(FormatError) -> String {
        guard let text else { return newFile(project) }
        var header = try FrontMatter(text: text)
        let old = try decode(header, id: project.id)

        if project.name != old.name { header.set("name", to: .scalar(project.name)) }
        if project.icon != old.icon { header.set("icon", to: .scalar(project.icon)) }
        if project.repository != old.repository { header.set("repository", to: project.repository.map { .scalar($0) }) }
        if project.statuses != old.statuses {
            let oldEntries = Array(zip(old.statuses, try statusEntries(header)))
            header.set("statuses", to: .block(project.statuses.map { status in
                oldEntries.first { $0.0 == status }?.1 ?? status.entry
            }))
        }
        return header.text
    }

    private static func newFile(_ project: BoardProject) -> String {
        var header = FrontMatter()
        header.set("name", to: .scalar(project.name))
        header.set("icon", to: .scalar(project.icon))
        header.set("repository", to: project.repository.map { .scalar($0) })
        header.set("statuses", to: .block(project.statuses.map(\.entry)))
        return header.text
    }

    private static func decode(_ header: FrontMatter, id: String) throws(FormatError) -> BoardProject {
        guard let name = try header.text("name") else { throw .missingKey("name") }
        let statuses = try readStatuses(header)
        var project = statuses.isEmpty
            ? BoardProject(id: id, name: name)
            : BoardProject(id: id, name: name, statuses: statuses)
        project.icon = try header.text("icon") ?? project.icon
        project.repository = try header.text("repository")
        return project
    }

    private static func statusEntries(_ header: FrontMatter) throws(FormatError) -> [String] {
        try header.list("statuses") { [$0] }
    }

    private static func readStatuses(_ header: FrontMatter) throws(FormatError) -> [BoardStatus] {
        var statuses: [BoardStatus] = []
        for entry in try statusEntries(header) {
            guard let status = BoardStatus(entry: entry) else { throw .badValue(key: "statuses", value: entry) }
            if statuses.contains(where: { $0.hasSameName(as: status.name) }) {
                throw .badValue(key: "statuses", value: status.name)
            }
            statuses.append(status)
        }
        return statuses
    }
}

private extension BoardStatus {
    init?(entry: String) {
        let parts = entry.unicodeScalars.split(separator: "|", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: Self.blanks) }
        let options = parts.dropFirst().map { $0.lowercased() }
        guard !parts[0].isEmpty, options.count <= 2, options.count < 2 || options[1] == "closed" else { return nil }
        name = parts[0]
        color = options.first.flatMap(StatusColor.init) ?? .blue
        closed = options.contains("closed")
    }

    var entry: String {
        "\(name) | \(color.rawValue)\(closed ? " | closed" : "")"
    }
}
