import Foundation

public struct TaskKey: Hashable, Sendable {
    public let project: String, id: String

    public init(project: String, id: String) {
        self.project = project
        self.id = id
    }
}

public struct Attachment: Equatable, Identifiable, Sendable {
    public let name: String, url: URL

    public var id: String { name }

    public var link: String {
        url.pathComponents.suffix(3).joined(separator: "/").unicodeScalars
            .map { Self.encodedSigns[$0] ?? String($0) }
            .joined()
    }

    private static let encodedSigns: [Unicode.Scalar: String] = [
        " ": "%20", "(": "%28", ")": "%29", "%": "%25", "#": "%23",
    ]
}

public struct FileProblem: Equatable, Identifiable, Sendable {
    public let path: String, message: String

    public var id: String { path }

    public init(path: String, message: String) {
        self.path = path
        self.message = message
    }
}

public struct BoardSnapshot: Equatable, Sendable {
    public var projects: [BoardProject] = []
    public var tasks: [TaskKey: BoardTask] = [:]
    public var attachments: [TaskKey: [Attachment]] = [:]
    public var problems: [FileProblem] = []
    var tasksWithoutStatus: Set<TaskKey> = []

    public init() {}
}
