import ChhokBoardKit
import Foundation
import Testing

private let projectCount = 5
private let tasksInAProject = 400
private let taskCount = projectCount * tasksInAProject
private let limit = Duration.seconds(2)

@MainActor
@Suite(.serialized, .mainActorLimit, .timeLimit(.minutes(5))) struct LargeBoardTests {
    private let board = TemporaryBoard()

    private func id(_ number: Int) -> String {
        let letters = Array("abcdefghijklmnopqrstuvwxyz")
        return "\(letters[number / 260])\(number / 26 % 10)\(letters[number % 26])\(number % 10)"
    }

    private func writeBoard() {
        for project in 1...projectCount {
            let folder = "project-\(project)"
            board.write("\(folder)/project.md", AgentGuide.exampleProject.replacingOccurrences(of: "Chhok Board", with: folder))
            for number in 0..<tasksInAProject {
                let id = id(number)
                let status = ["To Do", "In Progress", "Done"][number % 3]
                board.write("\(folder)/\(id).md", """
                ---
                id: \(id)
                title: Task \(number) of \(folder)
                status: \(status)
                priority: high
                tags: [Files, Design]
                due: 2026-12-25
                remind: 09:00
                order: \((number + 1) * 1000)
                checklist:
                  - "[ ] Find the original folder"
                  - "[x] Handle a folder that no longer exists"
                ---

                Put the file back in its **Project** folder.

                \(String(repeating: "This line makes the Description as long as in a real Task.\n", count: 10))
                """)
            }
        }
    }

    private func fastestStart(of root: URL) async throws -> Duration {
        var fastest = Duration.seconds(3600)
        for _ in 1...10 where fastest >= limit {
            let model = BoardModel(disk: BoardDisk(root: root))
            var shown = 0
            let time = await ContinuousClock().measure {
                await model.start()
                shown = model.projects.reduce(0) { $0 + model.columns(of: $1.id).reduce(0) { $0 + $1.tasks.count } }
            }
            try #require(model.loadError == nil)
            try #require(model.problems.isEmpty)
            try #require(model.projects.count == projectCount)
            try #require(shown == taskCount)
            fastest = min(fastest, time)
        }
        return fastest
    }

    @Test("T16-01 A Board with 2,000 Tasks in 5 Projects is ready in less than two seconds")
    func loadsInTwoSeconds() async throws {
        writeBoard()
        let fastest = try await fastestStart(of: board.root)
        #expect(fastest < limit)
    }

    @Test("T16-01 The board of tools/make-large-board.sh has 5 Projects with 400 correct Tasks each and is ready in less than two seconds")
    func largeBoardOfTheTool() async throws {
        let tool = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../tools/make-large-board.sh").standardizedFileURL
        try #require(FileManager.default.isExecutableFile(atPath: tool.path), "tools/make-large-board.sh is missing")
        board.makeFolder("home")
        let folder = board.root.appending(path: "large board")
        let process = Process()
        process.executableURL = tool
        process.arguments = [folder.path]
        process.currentDirectoryURL = board.root
        var environment = ProcessInfo.processInfo.environment
        environment["HOME"] = board.root.appending(path: "home").path
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
        #expect(board.names(in: "") == ["home", "large board"])
        #expect(board.names(in: "home") == [])

        let snapshot = try await BoardDisk(root: folder).load()
        #expect(snapshot.problems == [])
        #expect(snapshot.projects.count == projectCount)
        for project in snapshot.projects {
            let tasks = snapshot.tasks.filter { $0.key.project == project.id }.values
            #expect(tasks.count == tasksInAProject)
            #expect(tasks.allSatisfy { project.status(named: $0.status) != nil }, "A Task has an unknown Status")
            #expect(tasks.allSatisfy { $0.id.wholeMatch(of: /[a-z][0-9][a-z][0-9]/) != nil }, "An ID does not have the correct form")
        }
        let fastest = try await fastestStart(of: folder)
        #expect(fastest < limit)
    }
}
