import Foundation
import ObjectiveC
import Synchronization

final class AgentBetweenWrites: Sendable {
    private struct State {
        var writes = 0
        var hasWritten = false
    }

    private static let agents = Mutex<[AgentBetweenWrites]>([])

    private static let watchesFileManager: Void = {
        typealias Check = @convention(c) (AnyObject, Selector, NSString) -> Bool
        let selector = #selector(FileManager.isWritableFile(atPath:))
        guard let method = class_getInstanceMethod(FileManager.self, selector) else { return }
        let original = unsafeBitCast(method_getImplementation(method), to: Check.self)
        let check: @convention(block) (AnyObject, NSString) -> Bool = { manager, path in
            for agent in agents.withLock({ $0 }) { agent.appWrites(path as String) }
            return original(manager, selector, path)
        }
        method_setImplementation(method, imp_implementationWithBlock(check))
    }()

    private let folder: URL
    private let text: String
    private let state = Mutex(State())

    init(folder: URL, text: String) {
        self.folder = folder
        self.text = text
    }

    var hasWritten: Bool { state.withLock { $0.hasWritten } }

    func whileActive(_ action: () async throws -> Void) async throws {
        _ = Self.watchesFileManager
        Self.agents.withLock { $0.append(self) }
        defer { Self.agents.withLock { $0.removeAll { $0 === self } } }
        try await action()
    }

    private func appWrites(_ path: String) {
        guard path.hasPrefix(folder.path + "/t") else { return }
        state.withLock { state in
            state.writes += 1
            guard state.writes == 2 else { return }
            state.hasWritten = (try? Data(text.utf8).write(to: folder.appending(path: "project.md"), options: .atomic)) != nil
        }
    }
}
