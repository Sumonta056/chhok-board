import Foundation
import Testing

let guideFiles = ["AGENTS.md", "CLAUDE.md"]

final class TemporaryBoard: Sendable {
    let root: URL

    init() {
        root = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-\(UUID().uuidString)")
        attempt { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    func write(_ path: String, _ text: String) {
        write(path, Data(text.utf8))
    }

    func write(_ path: String, _ data: Data) {
        attempt {
            try makeParent(of: path)
            try data.write(to: url(path), options: .atomic)
        }
    }

    func read(_ path: String) -> String {
        attempt { String(decoding: try Data(contentsOf: url(path)), as: UTF8.self) } ?? ""
    }

    func makeFolder(_ path: String) {
        attempt { try FileManager.default.createDirectory(at: url(path), withIntermediateDirectories: true) }
    }

    func link(_ path: String, to target: String) {
        attempt {
            try makeParent(of: path)
            try FileManager.default.createSymbolicLink(atPath: url(path).path, withDestinationPath: url(target).path)
        }
    }

    func setPermissions(_ permissions: Int, of path: String) {
        attempt {
            try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url(path).path)
        }
    }

    func names(in path: String) -> [String] {
        attempt { try FileManager.default.contentsOfDirectory(atPath: url(path).path).sorted() } ?? []
    }

    func items() -> [String: Item] {
        attempt {
            let files = FileManager.default
            var items = ["": try Item(root)]
            for path in try files.subpathsOfDirectory(atPath: root.path) {
                items[path] = try Item(url(path))
            }
            return items
        } ?? [:]
    }

    struct Item: Equatable {
        let type: FileAttributeType?
        let changed: Date?
        let permissions: Int?
        let content: Data?

        init(_ url: URL) throws {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            type = attributes[.type] as? FileAttributeType
            changed = attributes[.modificationDate] as? Date
            permissions = attributes[.posixPermissions] as? Int
            switch type {
            case .typeRegular:
                content = try Data(contentsOf: url)
            case .typeSymbolicLink:
                content = Data(try FileManager.default.destinationOfSymbolicLink(atPath: url.path).utf8)
            default:
                content = nil
            }
        }
    }

    private func url(_ path: String) -> URL {
        path.isEmpty ? root : root.appending(path: path)
    }

    private func makeParent(of path: String) throws {
        try FileManager.default.createDirectory(
            at: url(path).deletingLastPathComponent(), withIntermediateDirectories: true
        )
    }

    @discardableResult
    private func attempt<Result>(_ action: () throws -> Result) -> Result? {
        do {
            return try action()
        } catch {
            Issue.record(error, "The temporary folder cannot do this step")
            return nil
        }
    }
}
