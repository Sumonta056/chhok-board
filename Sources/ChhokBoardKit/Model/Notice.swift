import Foundation

public struct Notice: Identifiable, Sendable {
    public let id: UUID
    public let text: String
    public let undo: (@MainActor @Sendable () async -> Void)?

    public init(id: UUID = UUID(), text: String, undo: (@MainActor @Sendable () async -> Void)? = nil) {
        self.id = id
        self.text = text
        self.undo = undo
    }
}
