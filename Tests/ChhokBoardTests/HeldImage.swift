import AppKit
import ObjectiveC
import Synchronization
import Testing

final class HeldImage {
    private typealias Read = @convention(c) (AnyClass, Selector, NSData) -> NSArray

    private nonisolated static let gate = Mutex<DispatchSemaphore?>(nil)

    private static let isInstalled: Bool = {
        let selector = NSSelectorFromString("imageRepsWithData:")
        guard let method = class_getClassMethod(NSBitmapImageRep.self, selector) else { return false }
        let system = unsafeBitCast(method_getImplementation(method), to: Read.self)
        let read: @convention(block) @Sendable (AnyClass, NSData) -> NSArray = { type, data in
            if !Thread.isMainThread, let gate = gate.withLock({ $0 }) {
                _ = gate.wait(timeout: .now() + 30)
                gate.signal()
            }
            return system(type, selector, data)
        }
        let new = imp_implementationWithBlock(read)
        method_setImplementation(method, new)
        return method_getImplementation(method) == new
    }()

    private let gate = DispatchSemaphore(value: 0)

    init() throws {
        try #require(Self.isInstalled)
        Self.gate.withLock { $0 = gate }
    }

    func release() {
        Self.gate.withLock { $0 = nil }
        gate.signal()
    }
}
