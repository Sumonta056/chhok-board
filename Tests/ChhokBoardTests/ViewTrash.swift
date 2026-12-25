import Foundation
import ObjectiveC
import Synchronization
import Testing

nonisolated final class ViewTrash: Sendable {
    private struct State {
        var isHeld = false
        var isBusy = false
        var isRefused = false
        var items: [URL] = []
    }

    private typealias Move = @convention(c) (
        FileManager, Selector, NSURL, AutoreleasingUnsafeMutablePointer<NSURL?>?, NSErrorPointer
    ) -> Bool

    private static let current = Mutex<(root: String, trash: ViewTrash)?>(nil)

    private static let isInstalled: Bool = {
        let selector = #selector(FileManager.trashItem(at:resultingItemURL:))
        guard let method = class_getInstanceMethod(FileManager.self, selector) else { return false }
        let system = unsafeBitCast(method_getImplementation(method), to: Move.self)
        let move: @convention(block) (
            FileManager, NSURL, AutoreleasingUnsafeMutablePointer<NSURL?>?, NSErrorPointer
        ) -> Bool = { files, url, result, error in
            let trash = current.withLock { current in
                current.flatMap { url.path?.hasPrefix($0.root + "/") == true ? $0.trash : nil }
            }
            guard let trash else { return system(files, selector, url, result, error) }
            do {
                result?.pointee = try trash.take(url as URL) as NSURL
                return true
            } catch let failure {
                error?.pointee = failure as NSError
                return false
            }
        }
        let new = imp_implementationWithBlock(move)
        method_setImplementation(method, new)
        return method_getImplementation(method) == new
    }()

    private let folder = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-trash-\(UUID().uuidString)")
    private let state = Mutex(State())
    private let gate = DispatchSemaphore(value: 0)

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    func replaceSystemTrash(below root: URL) throws {
        try #require(Self.isInstalled, "The real Trash is not replaced")
        Self.current.withLock { $0 = (root.path, self) }
    }

    static func bringBackSystemTrash() {
        current.withLock { $0 = nil }
    }

    func take(_ url: URL) throws -> URL {
        let isHeld = state.withLock { state in
            state.isBusy = state.isHeld
            return state.isHeld
        }
        if isHeld { _ = gate.wait(timeout: .now() + 20) }
        guard !state.withLock({ $0.isRefused }) else { throw CocoaError(.featureUnsupported) }
        let parent = folder.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let item = parent.appending(component: url.lastPathComponent)
        try FileManager.default.moveItem(at: url, to: item)
        state.withLock { $0.items.append(item) }
        return item
    }

    func hold(thenRefuse isRefused: Bool = false) {
        state.withLock { state in
            state.isHeld = true
            state.isRefused = isRefused
        }
    }

    func release() {
        let wasBusy = state.withLock { state in
            let wasBusy = state.isBusy
            state.isHeld = false
            state.isBusy = false
            return wasBusy
        }
        if wasBusy { gate.signal() }
    }

    var isBusy: Bool { state.withLock { $0.isBusy } }

    var texts: [String: String] {
        let items = state.withLock { $0.items }.filter { FileManager.default.fileExists(atPath: $0.path) }
        return Dictionary(items.map { ($0.lastPathComponent, (try? String(contentsOf: $0, encoding: .utf8)) ?? "") }) { $1 }
    }
}
