import Foundation

public struct Notice: Identifiable, Sendable {
    public let id: UUID
    public let text: String
    public let undo: (@MainActor @Sendable () async -> Void)?
    let task: TaskKey?
    let textAfterWait: String?

    public init(id: UUID = UUID(), text: String, undo: (@MainActor @Sendable () async -> Void)? = nil) {
        self.init(id: id, text: text, task: nil, undo: undo)
    }

    init(
        id: UUID = UUID(), text: String, task: TaskKey?, textAfterWait: String? = nil,
        undo: (@MainActor @Sendable () async -> Void)? = nil
    ) {
        self.id = id
        self.text = text
        self.undo = undo
        self.task = task
        self.textAfterWait = textAfterWait
    }

    var waited: Notice {
        Notice(id: id, text: textAfterWait ?? text, task: task, undo: undo)
    }
}
