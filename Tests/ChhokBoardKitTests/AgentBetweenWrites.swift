import Foundation
import ObjectiveC
import Synchronization

final class AgentBetweenWrites: Sendable {
    enum Removal: CaseIterable, Sendable { case beforeTheCheck, afterTheCheck }

    private struct State {
        var writes = 0
        var written = 0
    }

    private static let agents = Mutex<[AgentBetweenWrites]>([])

    private static let watchesFileManager: Void = {
        typealias Check = @convention(c) (AnyObject, Selector, NSString) -> Bool
        let selector = #selector(FileManager.isWritableFile(atPath:))
        guard let method = class_getInstanceMethod(FileManager.self, selector) else { return }
        let original = unsafeBitCast(method_getImplementation(method), to: Check.self)
        let check: @convention(block) (AnyObject, NSString) -> Bool = { manager, path in
            let active = agents.withLock { $0 }
            for agent in active { agent.appWrites(path as String) }
            let isWritable = original(manager, selector, path)
            for agent in active { agent.appHasChecked(path as String) }
            return isWritable
        }
        method_setImplementation(method, imp_implementationWithBlock(check))
    }()

    private let watched: @Sendable (String) -> Bool
    private let target: URL
    private let texts: [Int: String]
    private let removal: Removal?
    private let state = Mutex(State())

    init(folder: URL, text: String) {
        let start = folder.path + "/t"
        watched = { $0.hasPrefix(start) }
        target = folder.appending(path: "project.md")
        texts = [2: text]
        removal = nil
    }

    init(file: URL, texts: [String]) {
        let path = file.path
        watched = { $0 == path }
        target = file
        self.texts = Dictionary(uniqueKeysWithValues: texts.enumerated().map { ($0.offset + 1, $0.element) })
        removal = nil
    }

    init(file: URL, removing removal: Removal) {
        let path = file.path
        watched = { $0 == path }
        target = file
        texts = [:]
        self.removal = removal
    }

    var hasWritten: Bool { state.withLock { $0.written == texts.count + (removal == nil ? 0 : 1) } }

    func whileActive(
        isolation: isolated (any Actor)? = #isolation, _ action: () async throws -> Void
    ) async throws {
        _ = Self.watchesFileManager
        Self.agents.withLock { $0.append(self) }
        defer { Self.agents.withLock { $0.removeAll { $0 === self } } }
        try await action()
    }

    private func appWrites(_ path: String) {
        guard watched(path) else { return }
        state.withLock { state in
            state.writes += 1
            if removal == .beforeTheCheck { remove(&state) }
            guard let text = texts[state.writes] else { return }
            if (try? Data(text.utf8).write(to: target, options: .atomic)) != nil { state.written += 1 }
        }
    }

    private func appHasChecked(_ path: String) {
        guard watched(path), removal == .afterTheCheck else { return }
        state.withLock { remove(&$0) }
    }

    private func remove(_ state: inout State) {
        guard state.written == 0 else { return }
        if (try? FileManager.default.removeItem(at: target)) != nil { state.written = 1 }
    }
}
