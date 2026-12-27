@testable import ChhokBoardKit
import Foundation
import Testing

private let fixtures = URL(filePath: #filePath).deletingLastPathComponent()
    .appending(path: "../Fixtures").standardizedFileURL

private struct Change: Sendable {
    let field: TaskField
    let make: @Sendable (inout BoardTask) -> Void
}

private let changes = [
    Change(field: .title) { $0.title = "A different title" },
    Change(field: .status) { $0.status = $0.status == "Done" ? "To Do" : "Done" },
    Change(field: .order) { $0.order = 123.5 },
    Change(field: .description) { $0.description += "\nOne more line\n" },
]

@Suite(.timeLimit(.minutes(2))) struct ExampleFilesTests {
    private let folder = TemporaryBoard()

    private func copy(_ name: String) throws -> URL {
        let root = folder.root.appending(path: name)
        try FileManager.default.copyItem(at: fixtures.appending(path: name), to: root)
        return root
    }

    private func contents(of root: URL) throws -> [String: Data] {
        var contents: [String: Data] = [:]
        for path in try FileManager.default.subpathsOfDirectory(atPath: root.path) {
            let file = root.appending(path: path)
            if try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                contents[path] = try Data(contentsOf: file)
            }
        }
        return contents
    }

    private func load(_ disk: BoardDisk, _ contents: [String: Data]) async throws -> BoardSnapshot {
        let snapshot = try await disk.load()
        try #require(snapshot.problems == [])
        let files = contents.keys.filter { $0.hasSuffix(".md") }
        try #require(!snapshot.tasks.isEmpty)
        try #require(snapshot.tasks.count + snapshot.projects.count == files.count)
        return snapshot
    }

    @Test("T16-03 Load and save of each example file makes no difference", arguments: ["board", "edge"])
    func loadAndSave(_ name: String) async throws {
        let root = try copy(name), disk = BoardDisk(root: root)
        let before = try contents(of: root)
        let snapshot = try await load(disk, before)
        for (key, task) in snapshot.tasks {
            let outcome = try await disk.save(task, base: task, in: key.project)
            #expect(outcome == SaveOutcome(task: task, conflict: nil))
            let text = String(decoding: try #require(before["\(key.project)/\(key.id).md"]), as: UTF8.self)
            #expect(try TaskFile.encode(task, over: text) == text)
            let new = try TaskFile.encode(task, over: nil)
            #expect(try TaskFile.decode(new, id: key.id, defaultStatus: "None") == task)
        }
        for project in snapshot.projects {
            let text = String(decoding: try #require(before["\(project.id)/project.md"]), as: UTF8.self)
            #expect(try ProjectFile.encode(project, over: text) == text)
            #expect(try ProjectFile.decode(ProjectFile.encode(project, over: nil), id: project.id) == project)
        }
        #expect(try contents(of: root) == before)
        #expect(try await disk.load() == snapshot)
    }

    @Test("T16-03 A change that is saved and then taken back makes no difference in each example file", arguments: ["board", "edge"])
    func changeAndBack(_ name: String) async throws {
        let root = try copy(name), disk = BoardDisk(root: root)
        let before = try contents(of: root)
        let snapshot = try await load(disk, before)
        for (key, task) in snapshot.tasks {
            for change in changes where change.field != .description || !task.description.isEmpty {
                var changed = task
                change.make(&changed)
                let saved = try await disk.save(changed, base: task, in: key.project)
                #expect(saved == SaveOutcome(task: changed, conflict: nil))
                #expect(try contents(of: root) != before, "The save of \(change.field) did not write \(key.id)")
                _ = try await disk.save(task, base: changed, in: key.project)
                #expect(try contents(of: root) == before, "\(change.field) of \(key.id) is different")
            }
        }
    }

    @MainActor
    @Test("T16-03 The app opens and closes each example board, and only the Agent Guide is new", arguments: ["board", "edge"])
    func openAndClose(_ name: String) async throws {
        let root = try copy(name)
        let before = try contents(of: root)
        let model = BoardModel(disk: BoardDisk(root: root), saveDelay: .seconds(60), changes: silentWatch)
        await model.start()
        for key in model.tasks.keys {
            model.openTask = key
            await model.flush()
        }
        await model.finishWork()
        var after = try contents(of: root)
        for file in guideFiles { #expect(after.removeValue(forKey: file) != nil) }
        #expect(after == before)
        #expect(!model.hasUnsavedEdits)
    }
}
