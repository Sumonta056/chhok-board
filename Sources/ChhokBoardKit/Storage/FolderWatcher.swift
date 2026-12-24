import CoreServices
import Foundation

public enum FolderWatcher {
    private static let latency = 0.2

    public static func changes(in root: URL) -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let path = realPath(of: root)
            let watch = Watch(root: URL(filePath: path).pathComponents, continuation: continuation)
            guard let stream = makeStream(path, watch) else {
                continuation.finish()
                return
            }
            let queue = DispatchQueue(label: "ChhokBoard.FolderWatcher")
            FSEventStreamSetDispatchQueue(stream, queue)
            guard FSEventStreamStart(stream) else {
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
                continuation.finish()
                return
            }
            nonisolated(unsafe) let started = stream
            continuation.onTermination = { _ in
                queue.async {
                    FSEventStreamStop(started)
                    FSEventStreamInvalidate(started)
                    FSEventStreamRelease(started)
                }
            }
        }
    }

    private static func realPath(of root: URL) -> String {
        guard let path = realpath(root.path, nil) else { return root.path }
        defer { free(path) }
        return String(cString: path)
    }

    private static func makeStream(_ path: String, _ watch: Watch) -> FSEventStreamRef? {
        withExtendedLifetime(watch) {
            var context = FSEventStreamContext(
                version: 0,
                info: Unmanaged.passUnretained(watch).toOpaque(),
                retain: { info in
                    guard let info else { return nil }
                    return UnsafeRawPointer(Unmanaged<Watch>.fromOpaque(info).retain().toOpaque())
                },
                release: { info in
                    guard let info else { return }
                    Unmanaged<Watch>.fromOpaque(info).release()
                },
                copyDescription: nil
            )
            return FSEventStreamCreate(
                nil,
                { _, info, count, paths, _, _ in
                    guard let info else { return }
                    let watch = Unmanaged<Watch>.fromOpaque(info).takeUnretainedValue()
                    let names = paths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
                    watch.report(UnsafeBufferPointer(start: names, count: count).lazy.map { String(cString: $0) })
                },
                &context,
                [path] as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                latency,
                FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagNoDefer)
            )
        }
    }
}

private final class Watch: Sendable {
    private let root: [String]
    private let continuation: AsyncStream<Void>.Continuation

    init(root: [String], continuation: AsyncStream<Void>.Continuation) {
        self.root = root
        self.continuation = continuation
    }

    func report(_ paths: some Sequence<String>) {
        if paths.contains(where: { !isInGit($0) }) {
            continuation.yield()
        }
    }

    private func isInGit(_ path: String) -> Bool {
        let parts = URL(filePath: path).pathComponents
        return parts.starts(with: root) && parts.dropFirst(root.count).contains(".git")
    }
}
