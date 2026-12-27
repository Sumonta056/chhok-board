import ChhokBoardKit
import Foundation
import Observation
import Testing

private struct Shown: Equatable {
    let projects: [String]
    let page: Page
}

@MainActor
private final class PageViewer {
    private let model: BoardModel
    private(set) var shown: [Shown] = []

    init(_ model: BoardModel) {
        self.model = model
        look()
    }

    var pagesWithProjects: [Page] { shown.filter { !$0.projects.isEmpty }.map(\.page) }

    func finish() async {
        for _ in 0..<50 { await Task.yield() }
    }

    private func look() {
        let now = withObservationTracking {
            Shown(projects: model.projects.map(\.id), page: model.page)
        } onChange: { [weak self] in
            Task { @MainActor in self?.look() }
        }
        if shown.last != now { shown.append(now) }
    }
}

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct FirstPageTests {
    private let board = TemporaryBoard()

    private func writeProjects() {
        for (id, name) in [("a", "Work"), ("z", "Home")] {
            board.write("\(id)/project.md", "---\nname: \(name)\n---\n")
            for number in 1...100 { board.write("\(id)/t\(number).md", "---\ntitle: Task \(number)\n---\n") }
        }
    }

    private func model() -> BoardModel {
        BoardModel(disk: BoardDisk(root: board.root))
    }

    private func start(_ model: BoardModel, during action: () -> Void) async throws {
        let start = Task { await model.start() }
        await Task.yield()
        try #require(model.projects.isEmpty, "The start is already over")
        action()
        await start.value
    }

    @Test("T16-22 The first Project is the page as soon as the Projects are visible", arguments: [false, true])
    func firstProjectIsTheFirstPage(isSecondStartOfTheApp: Bool) async throws {
        writeProjects()
        if isSecondStartOfTheApp { await model().start() }
        let model = model(), viewer = PageViewer(model)
        await model.start()
        await viewer.finish()
        #expect(viewer.shown.last == Shown(projects: ["z", "a"], page: .project("z")))
        #expect(viewer.pagesWithProjects.allSatisfy { $0 == .project("z") }, "The app shows \(viewer.pagesWithProjects)")
    }

    @Test("T16-22 The first Project is the page as soon as the Projects are visible after a failed start")
    func firstPageAfterAFailedStart() async throws {
        try FileManager.default.removeItem(at: board.root)
        try Data("x".utf8).write(to: board.root)
        let model = model(), viewer = PageViewer(model)
        await model.start()
        try #require(model.loadError != nil)
        try FileManager.default.removeItem(at: board.root)
        writeProjects()
        await model.start()
        await viewer.finish()
        #expect(model.loadError == nil)
        #expect(viewer.shown.last == Shown(projects: ["z", "a"], page: .project("z")))
        #expect(viewer.pagesWithProjects.allSatisfy { $0 == .project("z") }, "The app shows \(viewer.pagesWithProjects)")
    }

    @Test("T16-22 A page that the person opens during the start stays", arguments: [Page.all, .project("a"), .project("z")])
    func pageOfThePersonStays(_ page: Page) async throws {
        writeProjects()
        let model = model(), viewer = PageViewer(model)
        try await start(model) { model.page = page }
        await viewer.finish()
        #expect(viewer.shown.last == Shown(projects: ["z", "a"], page: page))
        #expect(viewer.pagesWithProjects.allSatisfy { $0 == page }, "The app shows \(viewer.pagesWithProjects)")
        await model.reload()
        #expect(model.page == page)
    }

    @Test("T16-22 A Reminder that the person clicks during the start opens its Project and Task, and All Projects never shows")
    func reminderDuringTheStart() async throws {
        writeProjects()
        let model = model(), viewer = PageViewer(model)
        try await start(model) { model.openReminder("a/t7") }
        await viewer.finish()
        #expect(model.openTask == TaskKey(project: "a", id: "t7"))
        #expect(viewer.shown.last == Shown(projects: ["z", "a"], page: .project("a")))
        #expect(!viewer.pagesWithProjects.contains(.all), "The app shows \(viewer.pagesWithProjects)")
    }

    @Test("T16-22 A Board without Projects starts with All Projects")
    func boardWithoutProjects() async {
        let model = model(), viewer = PageViewer(model)
        await model.start()
        await viewer.finish()
        #expect(model.isStarted)
        #expect(model.loadError == nil)
        #expect(viewer.shown == [Shown(projects: [], page: .all)])
    }
}
