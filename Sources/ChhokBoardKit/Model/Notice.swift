import Foundation

public struct Notice: Identifiable, Sendable {
    public let id: UUID
    public let text: String
    public let undo: (@MainActor @Sendable () async -> Void)?
}
