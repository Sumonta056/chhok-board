import ChhokBoardKit
import Foundation
import Testing

@Suite struct BoardFilterTests {
    private func task(
        _ title: String, description: String = "", tags: [String] = [], priority: Priority = Priority.none
    ) -> BoardTask {
        var task = BoardTask(id: "t1", title: title, status: "To Do")
        task.description = description
        task.tags = tags
        task.priority = priority
        return task
    }

    @Test("A new filter has no text, Priority or Tag, and matches each Task")
    func newFilterMatchesAll() {
        let filter = BoardFilter()
        #expect(filter.search.isEmpty)
        #expect(filter.priority == nil)
        #expect(filter.tag == nil)
        #expect(filter.matches(task("Buy milk")))
        #expect(filter.matches(task("Buy milk", description: "Two", tags: ["Shop"], priority: .urgent)))
    }

    @Test("T08-01 Search finds a word in the title, the Description or a Tag", arguments: ["milk", "bottles", "Shop"])
    func searchLooksInThreeFields(search: String) {
        let milk = task("Buy milk", description: "First line\n\nTwo bottles", tags: ["Home", "Shop"])
        #expect(BoardFilter(search: search).matches(milk))
        #expect(!BoardFilter(search: search).matches(task("Call mom", description: "At noon", tags: ["Family"])))
    }

    @Test("T08-01 Search does not look in the ID, the Status or the Checklist Items", arguments: ["t1", "To Do", "receipt"])
    func searchIgnoresOtherFields(search: String) {
        var milk = task("Buy milk")
        milk.checklist = [ChecklistItem(text: "Keep the receipt", done: false)]
        #expect(!BoardFilter(search: search).matches(milk))
    }

    @Test("T08-02 Search ignores case and accents in both directions", arguments: [
        ("CAFE", "Café list"),
        ("café", "CAFE list"),
        ("CAFÉ", "Cafe\u{301} list"),
        ("cafe\u{301}", "Café list"),
        ("LIST", "Café list"),
    ])
    func searchIgnoresCaseAndAccents(search: String, text: String) {
        #expect(BoardFilter(search: search).matches(task(text)))
        #expect(BoardFilter(search: search).matches(task("A", description: text)))
        #expect(BoardFilter(search: search).matches(task("A", tags: [text])))
    }

    @Test("T08-02 Search finds Bangla text, also when the same letter has another encoding", arguments: [
        ("বাজার", "আজ বাজার করা"),
        ("করা", "আজ বাজার করা"),
        ("বা\u{09DC}ি", "বা\u{09A1}\u{09BC}ি যাওয়া"),
        ("বা\u{09A1}\u{09BC}ি", "বা\u{09DC}ি যাওয়া"),
    ])
    func searchFindsBangla(search: String, text: String) {
        #expect(BoardFilter(search: search).matches(task(text)))
        #expect(BoardFilter(search: search).matches(task("A", description: text)))
        #expect(BoardFilter(search: search).matches(task("A", tags: [text])))
        #expect(!BoardFilter(search: search).matches(task("রান্না")))
    }

    @Test("T08-20 A Bangla vowel sign is a part of the word", arguments: [("কল", "কুল"), ("কুল", "কল")])
    func banglaVowelSignsCount(search: String, text: String) {
        #expect(!BoardFilter(search: search).matches(task(text)))
        #expect(!BoardFilter(search: search).matches(task("A", description: text)))
        #expect(!BoardFilter(search: search).matches(task("A", tags: [text])))
        #expect(BoardFilter(search: text).matches(task(text)))
    }

    @Test("T08-03 A search with only spaces matches each Task", arguments: ["", " ", "    "])
    func searchWithOnlySpaces(search: String) {
        #expect(BoardFilter(search: search).matches(task("Milk")))
        #expect(BoardFilter(search: search).matches(task("Call mom", tags: ["Family"], priority: .high)))
    }

    @Test("T08-03 Spaces around the search text do not count")
    func spacesAroundTheSearch() {
        #expect(BoardFilter(search: "  milk ").matches(task("Milk")))
        #expect(!BoardFilter(search: "  milk ").matches(task("Call mom")))
    }

    @Test("T08-24 A line break at an end of the search text does not count", arguments: [
        "milk\n", "\nmilk", "milk\r\n", "\r\nmilk", " \n milk \n ",
    ])
    func lineBreakAroundTheSearch(search: String) {
        #expect(BoardFilter(search: search).matches(task("Milk")))
        #expect(BoardFilter(search: search).matches(task("A", description: "Buy milk today")))
        #expect(BoardFilter(search: search).matches(task("A", tags: ["Milk"])))
        #expect(!BoardFilter(search: search).matches(task("Call mom", description: "First\nSecond")))
    }

    @Test("T08-24 A search with only line breaks matches each Task", arguments: ["\n", "\r\n", "\n\n", " \n "])
    func searchWithOnlyLineBreaks(search: String) {
        #expect(BoardFilter(search: search).matches(task("Milk")))
        #expect(BoardFilter(search: search).matches(task("Call mom", tags: ["Family"], priority: .high)))
    }

    @Test("T08-04 A Task matches only when the text, the Priority and the Tag match")
    func allPartsMustMatch() {
        let filter = BoardFilter(search: "milk", priority: .high, tag: "Shop")
        #expect(filter.matches(task("Buy milk", tags: ["Shop"], priority: .high)))
        #expect(!filter.matches(task("Buy bread", tags: ["Shop"], priority: .high)))
        #expect(!filter.matches(task("Buy milk", tags: ["Shop"], priority: .low)))
        #expect(!filter.matches(task("Buy milk", tags: ["Home"], priority: .high)))
    }

    @Test("T08-04 The Tag filter compares the full Tag")
    func tagFilterComparesTheFullTag() {
        #expect(BoardFilter(tag: "Shop").matches(task("A", tags: ["Home", "Shop"])))
        #expect(!BoardFilter(tag: "Shop").matches(task("Shop", tags: ["Shopping"])))
    }

    @Test("T08-05 Priority none matches only a Task without a Priority")
    func priorityNoneIsAFilter() {
        let filter = BoardFilter(priority: Priority.none)
        #expect(filter.matches(task("A")))
        for priority in Priority.allCases where priority != Priority.none {
            #expect(!filter.matches(task("A", priority: priority)))
        }
    }

    @Test("T08-07 The Tag filter ignores case", arguments: ["bug", "Bug", "BUG"])
    func tagFilterIgnoresCase(tag: String) {
        #expect(BoardFilter(tag: "Bug").matches(task("A", tags: [tag])))
    }
}

@MainActor
@Suite(.mainActorLimit) struct BoardSectionsTests {
    private let board = TemporaryBoard()

    private func started() async throws -> BoardModel {
        let model = BoardModel(disk: BoardDisk(root: board.root))
        await model.start()
        try #require(model.loadError == nil)
        try #require(model.problems.isEmpty)
        return model
    }

    private func project(_ id: String, name: String, statuses: [String] = []) {
        let list = statuses.isEmpty ? "" : "statuses:\n" + statuses.map { "  - \($0)\n" }.joined()
        board.write("\(id)/project.md", "---\nname: \(name)\n\(list)---\n")
    }

    private func task(
        _ path: String, title: String = "A", status: String = "To Do", priority: String? = nil,
        tags: String? = nil, due: String? = nil, order: Int? = nil
    ) {
        var lines = ["title: \(title)", "status: \(status)"]
        if let priority { lines.append("priority: \(priority)") }
        if let tags { lines.append("tags: [\(tags)]") }
        if let due { lines.append("due: \(due)") }
        if let order { lines.append("order: \(order)") }
        board.write("\(path).md", "---\n\(lines.joined(separator: "\n"))\n---\n")
    }

    private func key(_ id: String, in project: String = "home") -> TaskKey {
        TaskKey(project: project, id: id)
    }

    private func cards(_ model: BoardModel, in project: String = "home") -> [[String]] {
        model.columns(of: project).map { $0.tasks.map(\.id) }
    }

    private func rows(_ model: BoardModel) -> [String] {
        model.sections().flatMap { section in section.tasks.map { "\(section.id)/\($0.id)" } }
    }

    private func makeTwoProjects() {
        project("home", name: "Home")
        project("work", name: "Work")
        task("home/a1", title: "Buy milk", priority: "high", tags: "Shop", order: 1000)
        task("home/b2", title: "Buy milk", priority: "low", tags: "Shop", order: 2000)
        task("home/c3", title: "Buy milk", priority: "high", tags: "Family", order: 3000)
        task("home/d4", title: "Buy bread", priority: "high", tags: "Shop", order: 4000)
        task("home/e5", title: "Milk again", status: "Done", priority: "high", tags: "Shop")
        task("work/a1", title: "Milk for the office", priority: "high", tags: "Shop")
        task("work/b2", title: "Write the report")
    }

    @Test("T08-03 A search with only spaces keeps all cards and sections")
    func spacesKeepAllTasks() async throws {
        makeTwoProjects()
        let model = try await started()
        model.filter.search = "   "
        #expect(cards(model) == [["a1", "b2", "c3", "d4"], [], ["e5"]])
        #expect(Set(rows(model)) == ["home/a1", "home/b2", "home/c3", "home/d4", "work/a1", "work/b2"])
    }

    @Test("T08-04 The columns and the sections use the text, the Priority and the Tag together, and all columns stay")
    func modelUsesTheFilter() async throws {
        makeTwoProjects()
        let model = try await started()
        #expect(model.filter == BoardFilter())
        model.filter = BoardFilter(search: "milk", priority: .high, tag: "Shop")
        #expect(model.columns(of: "home").map(\.status.name) == ["To Do", "In Progress", "Done"])
        #expect(cards(model) == [["a1"], [], ["e5"]])
        #expect(rows(model) == ["home/a1", "work/a1"])

        model.filter = BoardFilter()
        #expect(cards(model) == [["a1", "b2", "c3", "d4"], [], ["e5"]])
    }

    @Test("T08-04 The filter stays when the Project changes")
    func filterStaysOnAnotherPage() async throws {
        makeTwoProjects()
        let model = try await started()
        let filter = BoardFilter(search: "milk", priority: .high, tag: "Shop")
        model.filter = filter
        model.page = .project("work")
        #expect(model.filter == filter)
        #expect(cards(model, in: "work") == [["a1"], [], []])
    }

    @Test("T08-05 Priority none shows only the Tasks without a Priority")
    func priorityNoneInTheModel() async throws {
        makeTwoProjects()
        let model = try await started()
        model.filter.priority = Priority.none
        #expect(cards(model) == [[], [], []])
        #expect(rows(model) == ["work/b2"])
    }

    @Test("T08-06 The Tag filter goes back to all Tags when a reload has no Task with the Tag, and the rest stays")
    func missingTagLeavesTheFilter() async throws {
        project("home", name: "Home")
        task("home/a1", title: "Milk", tags: "Shop", order: 1000)
        task("home/b2", title: "Milk", tags: "Family", order: 2000)
        let model = try await started()
        model.filter = BoardFilter(search: "milk", priority: Priority.none, tag: "Shop")
        try #require(cards(model) == [["a1"], [], []])

        task("home/a1", title: "Milk", tags: "Family", order: 1000)
        await model.reload()
        #expect(model.allTags == ["Family"])
        #expect(model.filter == BoardFilter(search: "milk", priority: Priority.none, tag: nil))
        #expect(cards(model) == [["a1", "b2"], [], []])
    }

    @Test("T08-06 The Tag filter stays while one Task of any Project or Status has the Tag")
    func tagOfAnotherProjectKeepsTheFilter() async throws {
        project("home", name: "Home")
        project("work", name: "Work")
        task("home/a1", tags: "Shop")
        task("work/a1", status: "Done", tags: "Shop")
        let model = try await started()
        model.filter.tag = "Shop"
        task("home/a1")
        await model.reload()
        #expect(model.filter.tag == "Shop")
        #expect(cards(model) == [[], [], []])
        #expect(cards(model, in: "work") == [[], [], ["a1"]])
    }

    @Test("T08-07 Tags that differ only by case have one entry, and the entry finds each of their Tasks")
    func tagsWithAnotherCaseAreOneEntry() async throws {
        project("home", name: "Home")
        project("work", name: "Work")
        task("home/a1", tags: "Bug, Design", order: 1000)
        task("home/b2", tags: "bug", order: 2000)
        task("work/a1", tags: "BUG")
        let model = try await started()
        #expect(model.allTags.map { $0.lowercased() } == ["bug", "design"])

        model.filter.tag = try #require(model.allTags.first)
        #expect(cards(model) == [["a1", "b2"], [], []])
        #expect(rows(model).count == 3)
    }

    @Test("T08-07 The entry is the spelling that sorts first by character value")
    func entryIsTheFirstSpelling() async throws {
        project("home", name: "Home")
        let upper = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { "\($0)UG" }
        task("home/a1", tags: upper.map { $0.lowercased() }.joined(separator: ", "))
        task("home/b2", tags: upper.map { $0.capitalized }.joined(separator: ", "))
        task("home/c3", tags: upper.joined(separator: ", "))
        #expect(try await started().allTags == upper)
    }

    @Test("T08-07 The list has the Tags of all Projects and Statuses in alphabetical order, also with a filter")
    func allTagsAreSorted() async throws {
        project("home", name: "Home")
        project("work", name: "Work")
        task("home/a1", tags: "Files, Design")
        task("home/b2", status: "Done", tags: "Agents, Design")
        task("work/a1", tags: "Backup")
        let model = try await started()
        #expect(model.allTags == ["Agents", "Backup", "Design", "Files"])
        model.filter = BoardFilter(search: "nothing", tag: "Files")
        #expect(model.allTags == ["Agents", "Backup", "Design", "Files"])
    }

    @Test("T08-08 The sections have no closed Task, for each closed Status")
    func closedTasksAreAbsent() async throws {
        project("home", name: "Home")
        project("work", name: "Work", statuses: ["Next | blue", "Shipped | green | closed", "Dropped | pink | closed"])
        task("home/a1")
        task("home/b2", status: "In Progress")
        task("home/c3", status: "Done", priority: "urgent")
        task("work/a1", status: "Next")
        task("work/b2", status: "Shipped")
        task("work/c3", status: "Dropped")
        let model = try await started()
        #expect(Set(rows(model)) == ["home/a1", "home/b2", "work/a1"])
    }

    @Test("T08-08 A Task with an unknown Status is open or closed like the first column where it shows")
    func unknownStatusFollowsTheFirstColumn() async throws {
        project("home", name: "Home")
        project("work", name: "Work", statuses: ["Shipped | green | closed", "Next | blue"])
        task("home/a1", status: "Blocked")
        task("work/a1", status: "Blocked")
        task("work/b2", status: "Next")
        #expect(rows(try await started()) == ["home/a1", "work/b2"])
    }

    @Test("T08-09 A section starts with the most urgent Task")
    func sectionsSortByUrgency() async throws {
        project("home", name: "Home")
        task("home/a1", priority: "low", due: "2026-01-01", order: 1)
        task("home/b2", due: "2025-01-01", order: 2)
        task("home/c3", priority: "normal", order: 3)
        task("home/d4", priority: "urgent", order: 5)
        task("home/e5", status: "In Progress", priority: "high", order: 4)
        #expect(rows(try await started()) == ["home/d4", "home/e5", "home/c3", "home/a1", "home/b2"])
    }

    @Test("T08-09 With an equal Priority the earlier Due Date is first, and no Due Date is last")
    func equalPrioritySortsByDueDate() async throws {
        project("home", name: "Home")
        task("home/a1", priority: "high", order: 1)
        task("home/b2", priority: "high", due: "2027-01-02", order: 2)
        task("home/c3", priority: "high", due: "2026-12-31", order: 3)
        task("home/d4", priority: "high", due: "2026-02-10", order: 4)
        task("home/e5", priority: "urgent", order: 5)
        #expect(rows(try await started()) == ["home/e5", "home/d4", "home/c3", "home/b2", "home/a1"])
    }

    @Test("T08-10 A Project without an open Task has no section, and the sections have the order of the sidebar")
    func projectWithoutOpenTasksHasNoSection() async throws {
        project("a", name: "Work")
        project("b", name: "Closed")
        project("c", name: "Empty")
        project("z", name: "Home")
        task("a/a1")
        task("b/a1", status: "Done")
        task("z/a1")
        let model = try await started()
        #expect(model.sections().map(\.id) == ["z", "a"])
        #expect(model.sections().map(\.project.name) == ["Home", "Work"])
    }

    @Test("T08-10 A Project without a match has no section, and without any match there are no sections")
    func projectWithoutAMatchHasNoSection() async throws {
        makeTwoProjects()
        let model = try await started()
        model.filter.search = "report"
        #expect(rows(model) == ["work/b2"])
        #expect(model.sections().count == 1)
        model.filter.search = "nothing"
        #expect(model.sections().isEmpty)
    }

    @Test("T08-11 The open counts ignore the text, the Priority and the Tag of the filter")
    func openCountIgnoresTheFilter() async throws {
        makeTwoProjects()
        let model = try await started()
        let filters = [
            BoardFilter(), BoardFilter(search: "nothing"), BoardFilter(priority: .urgent), BoardFilter(tag: "Family"),
        ]
        for filter in filters {
            model.filter = filter
            #expect(model.openCount(of: "home") == 4)
            #expect(model.openCount(of: "work") == 2)
            #expect(model.openCount(of: nil) == 6)
        }
    }

    @Test("T08-12 A change to another Project closes the open Task")
    func anotherProjectClosesTheTask() async throws {
        makeTwoProjects()
        let model = try await started()
        try #require(model.page == .project("home"))
        model.openTask = key("a1")
        model.page = .project("work")
        #expect(model.openTask == nil)
    }

    @Test("T08-12 The open Task stays on its own Project and on All Projects")
    func ownProjectKeepsTheTask() async throws {
        makeTwoProjects()
        let model = try await started()
        model.openTask = key("a1")
        model.page = .project("home")
        #expect(model.openTask == key("a1"))
        model.page = .all
        #expect(model.openTask == key("a1"))
        model.page = .project("home")
        #expect(model.openTask == key("a1"))
    }

    @Test("T08-12 A Task that is open on All Projects closes when the person selects another Project")
    func allProjectsToAnotherProjectClosesTheTask() async throws {
        makeTwoProjects()
        let model = try await started()
        model.page = .all
        model.openTask = key("a1")
        model.page = .project("work")
        #expect(model.openTask == nil)
    }

    @Test("T08-19 With an equal Priority and Due Date the order is first, then the ID, also after a reload")
    func equalTasksHaveAFixedOrder() async throws {
        project("home", name: "Home")
        task("home/a1")
        task("home/b2", status: "In Progress")
        task("home/c3", order: 3000)
        task("home/d4", order: 2000)
        task("home/e5", status: "In Progress", order: 2000)
        task("home/f6", status: "In Progress", order: 1000)
        task("home/g7", due: "2026-12-25")
        task("home/h8", due: "2026-12-25", order: 9000)
        task("home/i9", status: "In Progress", due: "2026-12-25", order: 8000)
        let expected = ["i9", "h8", "g7", "f6", "d4", "e5", "c3", "a1", "b2"].map { "home/\($0)" }
        let model = try await started()
        #expect(rows(model) == expected)
        await model.reload()
        #expect(rows(model) == expected)
    }

    @Test("T08-21 The Tag filter takes the new spelling when a reload changes only the case of the Tag")
    func tagFilterTakesTheNewSpelling() async throws {
        project("home", name: "Home")
        task("home/a1", tags: "Bug", order: 1000)
        task("home/b2", tags: "Design", order: 2000)
        let model = try await started()
        model.filter.tag = "Bug"
        task("home/a1", tags: "bug", order: 1000)
        await model.reload()
        #expect(model.filter.tag == "bug")
        #expect(model.allTags.contains("bug"))
        #expect(cards(model) == [["a1"], [], []])
    }

    @Test("T08-22 The filter stays when a reload fails, and also after the next correct reload")
    func failedReloadKeepsTheFilter() async throws {
        project("board/home", name: "Home")
        task("board/home/a1", title: "Milk", priority: "high", tags: "Shop")
        task("board/home/b2", title: "Milk", priority: "high", tags: "Family")
        let model = BoardModel(disk: BoardDisk(root: board.root.appending(path: "board")))
        await model.start()
        let filter = BoardFilter(search: "milk", priority: .high, tag: "Shop")
        model.filter = filter
        try #require(cards(model) == [["a1"], [], []])

        board.setPermissions(0o000, of: "board")
        defer { board.setPermissions(0o755, of: "board") }
        await model.reload()
        try #require(model.loadError != nil)
        #expect(model.filter == filter)

        board.setPermissions(0o755, of: "board")
        await model.reload()
        try #require(model.loadError == nil)
        #expect(model.filter == filter)
        #expect(cards(model) == [["a1"], [], []])
    }

    @Test("T08-23 The list of Tags is sorted without case")
    func allTagsAreSortedWithoutCase() async throws {
        project("home", name: "Home")
        task("home/a1", tags: "cat, Bug")
        task("home/b2", tags: "Dog, apple")
        #expect(try await started().allTags == ["apple", "Bug", "cat", "Dog"])
    }
}
