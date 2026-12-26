import ChhokBoardKit
import Foundation
import Testing

private let original = "---\ntitle: Task t1\nstatus: To Do\norder: 1000\n---\n"

private func fileText(_ entries: [String]) -> String {
    let lines = entries.map { "  - \"\($0)\"\n" }.joined()
    return original.replacingOccurrences(of: "order: 1000\n", with: "order: 1000\nchecklist:\n\(lines)")
}

private func item(_ text: String, done: Bool = false) -> ChecklistItem {
    ChecklistItem(text: text, done: done)
}

private enum LongChange: String, CaseIterable, CustomTestStringConvertible {
    case oneText, allTexts, everySecondText, allTicks, order, allNew

    var testDescription: String { rawValue }

    func applied(to items: [ChecklistItem]) -> [ChecklistItem] {
        switch self {
        case .oneText: items.enumerated().map { $0 == items.count / 2 ? item($1.text + ", see log") : $1 }
        case .allTexts: items.map { item($0.text + ", see log") }
        case .everySecondText: items.enumerated().map { $0.isMultiple(of: 2) ? item($1.text + ", see log") : $1 }
        case .allTicks: items.map { item($0.text, done: true) }
        case .order: items.reversed()
        case .allNew: items.indices.map { item("Agent \($0)") }
        }
    }
}

private func longList(_ count: Int) -> [ChecklistItem] {
    (0..<count).map { item("Step \($0) of the plan") }
}

@Suite struct ChecklistDraftTests {
    private let three = [item("One"), item("Two", done: true), item("Three")]

    private func texts(_ draft: ChecklistDraft) -> [String] {
        draft.rows.map(\.text)
    }

    @Test("T11-01 A draft shows the items of the file in their order")
    func showsTheItems() {
        let draft = ChecklistDraft(three)
        #expect(texts(draft) == ["One", "Two", "Three"])
        #expect(draft.rows.map(\.done) == [false, true, false])
        #expect(Set(draft.rows.map(\.id)).count == 3)
        #expect(draft.items == three)
    }

    @Test("T11-01 Return in the last field adds an empty item and gives its ID")
    func returnInTheLastField() throws {
        var draft = ChecklistDraft(three)
        let ids = draft.rows.map(\.id)
        let new = draft.pressReturn(in: ids[2])
        #expect(texts(draft) == ["One", "Two", "Three", ""])
        #expect(draft.rows.map(\.id) == ids + [try #require(new)])
        #expect(draft.rows.last?.done == false)
    }

    @Test("T11-01 Return in a different field adds nothing and goes to the next item")
    func returnInTheMiddle() {
        var draft = ChecklistDraft(three)
        let before = draft
        let next = draft.pressReturn(in: before.rows[0].id)
        #expect(next == before.rows[1].id)
        #expect(draft == before)
    }

    @Test("T11-01 The first item can be added to an empty checklist")
    func firstItem() {
        var draft = ChecklistDraft([])
        let id = draft.add()
        #expect(draft.rows.map(\.id) == [id])
        draft.setText("One", of: id)
        #expect(draft.items == [item("One")])
    }

    @Test("T11-01 Delete in an empty item removes it and goes to the item before it", arguments: [
        (0, 0), (1, 0), (2, 1),
    ])
    func deleteInAnEmptyItem(index: Int, next: Int) {
        var draft = ChecklistDraft(three)
        let id = draft.rows[index].id
        draft.setText("", of: id)
        let others = draft.rows.filter { $0.id != id }
        let focused = draft.pressDelete(in: id)
        #expect(focused == others[next].id)
        #expect(draft.rows == others)
    }

    @Test("T11-01 Delete in the only item leaves an empty checklist")
    func deleteTheOnlyItem() {
        var draft = ChecklistDraft([])
        let id = draft.add()
        let next = draft.pressDelete(in: id)
        #expect(next == nil)
        #expect(draft.rows.isEmpty)
    }

    @Test("T11-01 Delete in an item with text does not remove it", arguments: ["One", " "])
    func deleteInAnItemWithText(text: String) {
        var draft = ChecklistDraft(three)
        draft.setText(text, of: draft.rows[0].id)
        let before = draft
        let next = draft.pressDelete(in: before.rows[0].id)
        #expect(next == nil)
        #expect(draft == before)
    }

    @Test("T11-01 An item moves to a new position and keeps its ID and its tick", arguments: [
        (0, 2, ["Two", "Three", "One"]), (2, 0, ["Three", "One", "Two"]), (0, 1, ["Two", "One", "Three"]),
        (1, 1, ["One", "Two", "Three"]),
    ])
    func moves(from: Int, to: Int, expected: [String]) {
        var draft = ChecklistDraft(three)
        let row = draft.rows[from]
        draft.move(row.id, to: to)
        #expect(texts(draft) == expected)
        #expect(draft.rows[to] == row)
        #expect(draft.items.first { $0.text == "Two" }?.done == true)
    }

    @Test("T11-01 An action on an item that is gone changes nothing")
    func unknownItem() {
        var draft = ChecklistDraft(three)
        let before = draft
        let id = UUID()
        draft.setText("Late", of: id)
        draft.setDone(true, of: id)
        draft.move(id, to: 0)
        draft.remove(id)
        let afterReturn = draft.pressReturn(in: id)
        let afterDelete = draft.pressDelete(in: id)
        #expect(afterReturn == nil && afterDelete == nil)
        #expect(draft == before)
    }

    @Test("T11-03 An empty item shows, but it is not in the items to save", arguments: ["", " ", "\n", " \t "])
    func emptyItemIsNotInTheItems(text: String) {
        var draft = ChecklistDraft(three)
        draft.setText(text, of: draft.add())
        #expect(draft.rows.count == 4)
        #expect(draft.items == three)
    }

    @Test("T11-03 An empty item stays visible after a save, with the same ID and position")
    func emptyItemStaysAfterASave() {
        var draft = ChecklistDraft(three)
        _ = draft.add()
        draft.setText("", of: draft.rows[1].id)
        let before = draft
        draft.update(from: draft.items)
        #expect(draft == before)
    }

    @Test("T11-03 A space at the end stays while the person types")
    func typedSpaceStays() {
        var draft = ChecklistDraft(three)
        draft.setText("One and ", of: draft.rows[0].id)
        let before = draft
        #expect(draft.items.first == item("One and"))
        draft.update(from: draft.items)
        #expect(draft == before)
    }

    @Test("T11-03 An empty last item stays when an Agent changes the checklist")
    func emptyItemStaysAfterAChangeOfAnAgent() {
        var draft = ChecklistDraft(three)
        let id = draft.add()
        let first = draft.rows[0].id
        let changed = [item("One"), item("Two"), item("Three"), item("Four")]
        draft.update(from: changed)
        #expect(texts(draft) == ["One", "Two", "Three", "Four", ""])
        #expect(draft.rows.first?.id == first)
        #expect(draft.rows.last?.id == id)
        #expect(draft.items == changed)
        draft.setText("Five", of: id)
        #expect(draft.items == changed + [item("Five")])
    }

    @Test("T11-01 Two items with the same text are two items")
    func equalItems() {
        var draft = ChecklistDraft([item("Same"), item("Same")])
        draft.setDone(true, of: draft.rows[1].id)
        #expect(draft.items == [item("Same"), item("Same", done: true)])
        let before = draft
        draft.update(from: draft.items)
        #expect(draft == before)
        draft.remove(draft.rows[0].id)
        #expect(draft.items == [item("Same", done: true)])
    }

    @Test("T11-33 Return in an empty last item adds no second empty item", arguments: ["", " ", "\u{200B}"])
    func returnInAnEmptyLastItem(text: String) {
        var draft = ChecklistDraft(three)
        let id = draft.add()
        draft.setText(text, of: id)
        let before = draft
        let next = draft.pressReturn(in: id)
        #expect(next == id)
        #expect(draft == before)
    }

    @Test("T11-34 An empty item in the middle stays after the same item when an Agent changes the checklist", arguments: [
        ([item("One"), item("Agent"), item("Two", done: true), item("Three")], ["One", "", "Agent", "Two", "Three"]),
        ([item("Agent"), item("One"), item("Two", done: true), item("Three")], ["Agent", "One", "", "Two", "Three"]),
        ([item("Two", done: true), item("Three"), item("One")], ["Two", "Three", "One", ""]),
        ([item("One", done: true), item("Two", done: true), item("Three")], ["One", "", "Two", "Three"]),
        ([item("One")], ["One", ""]),
        ([item("Two", done: true), item("Three")], ["Two", "Three", ""]),
        ([], [""]),
    ])
    func emptyItemInTheMiddle(changed: [ChecklistItem], expected: [String]) throws {
        var draft = ChecklistDraft([three[0], item(""), three[1], three[2]])
        let id = draft.rows[1].id
        draft.update(from: changed)
        #expect(texts(draft) == expected)
        #expect(draft.rows.first { $0.text.isEmpty }?.id == id)
        #expect(draft.items == changed)
    }

    @Test("T11-34 An empty item in the middle and an empty last item both stay")
    func twoEmptyItems() {
        var draft = ChecklistDraft([three[0], item(""), three[1]])
        let last = draft.add()
        let middle = draft.rows[1].id
        draft.update(from: [three[0], three[1], item("Agent")])
        #expect(texts(draft) == ["One", "", "Two", "Agent", ""])
        #expect(draft.rows[1].id == middle)
        #expect(draft.rows.last?.id == last)
    }

    @Test("T11-41 An empty item at the top stays at the top when an Agent changes the checklist", arguments: [
        ([item("One"), item("Two", done: true), item("Three"), item("Agent")], ["", "One", "Two", "Three", "Agent"]),
        ([item("Agent"), item("One"), item("Two", done: true), item("Three")], ["", "Agent", "One", "Two", "Three"]),
        ([item("Three"), item("Two", done: true), item("One")], ["", "Three", "Two", "One"]),
        ([item("Two", done: true), item("Three")], ["", "Two", "Three"]),
        ([item("One", done: true), item("Two", done: true), item("Three")], ["", "One", "Two", "Three"]),
        ([item("Agent")], ["", "Agent"]),
        ([], [""]),
    ])
    func emptyItemAtTheTop(changed: [ChecklistItem], expected: [String]) {
        var draft = ChecklistDraft([item("")] + three)
        let id = draft.rows[0].id
        draft.update(from: changed)
        #expect(texts(draft) == expected)
        #expect(draft.rows.first?.id == id)
        #expect(draft.items == changed)
    }

    @Test("T11-41 An empty item at the top and an empty last item both stay at their places")
    func emptyItemsAtBothEnds() {
        var draft = ChecklistDraft([item("")] + three)
        let first = draft.rows[0].id
        let last = draft.add()
        draft.update(from: [item("Agent")] + three + [item("Late")])
        #expect(texts(draft) == ["", "Agent", "One", "Two", "Three", "Late", ""])
        #expect(draft.rows.first?.id == first)
        #expect(draft.rows.last?.id == last)
    }

    @Test("T11-44 An item keeps its ID when an Agent changes its text at the same place", arguments: [
        ([item("One, see log"), item("Two", done: true), item("Three")], [0, 1, 2]),
        ([item("One"), item("Two, see log", done: true), item("Three")], [0, 1, 2]),
        ([item("One"), item("Two", done: true), item("Different")], [0, 1, 2]),
        ([item("One"), item("Two, see log"), item("Three")], [0, 1, 2]),
        ([item("One, see log"), item("Two"), item("Three", done: true)], [0, 1, 2]),
        ([item("One a"), item("Two b", done: true), item("Three c")], [0, 1, 2]),
        ([item("One"), item("Two, see log", done: true), item("Three"), item("New")], [0, 1, 2, nil]),
        ([item("New"), item("One"), item("Two, see log", done: true), item("Three")], [nil, 0, 1, 2]),
    ] as [([ChecklistItem], [Int?])])
    func changedTextKeepsTheID(changed: [ChecklistItem], from: [Int?]) {
        expectRows(from, after: changed)
    }

    @Test("T11-44 A new, moved, ticked or removed item of an Agent gives the correct rows", arguments: [
        ([item("New"), item("One"), item("Two", done: true), item("Three")], [nil, 0, 1, 2]),
        ([item("One"), item("New"), item("Two", done: true), item("Three")], [0, nil, 1, 2]),
        ([item("One"), item("Two", done: true), item("Three"), item("New")], [0, 1, 2, nil]),
        ([item("Three"), item("One"), item("Two", done: true)], [2, 0, 1]),
        ([item("Three"), item("Two", done: true), item("One")], [2, 1, 0]),
        ([item("One", done: true), item("Two"), item("Three")], [0, 1, 2]),
        ([item("Two"), item("One", done: true), item("Three")], [1, 0, 2]),
        ([item("Two", done: true), item("Three")], [1, 2]),
        ([item("One"), item("Three")], [0, 2]),
        ([item("Two", done: true), item("Three"), item("New")], [1, 2, nil]),
        ([item("New"), item("One"), item("Two", done: true)], [nil, 0, 1]),
        ([], []),
    ] as [([ChecklistItem], [Int?])])
    func otherChangesOfAnAgent(changed: [ChecklistItem], from: [Int?]) {
        expectRows(from, after: changed)
    }

    private func expectRows(_ from: [Int?], after changed: [ChecklistItem]) {
        var draft = ChecklistDraft(three)
        let ids = draft.rows.map(\.id)
        draft.update(from: changed)
        #expect(texts(draft) == changed.map(\.text))
        #expect(draft.items == changed)
        #expect(Set(draft.rows.map(\.id)).count == changed.count)
        #expect(draft.rows.map { ids.firstIndex(of: $0.id) } == from)
    }

    @Test("T11-44 One of two equal items keeps its ID when an Agent changes its text", arguments: [0, 1])
    func oneOfTwoEqualItemsChanges(index: Int) {
        var items = [item("Same"), item("Same")]
        var draft = ChecklistDraft(items)
        let ids = draft.rows.map(\.id)
        items[index] = item("Same, see log")
        draft.update(from: items)
        #expect(draft.rows.map(\.id) == ids)
        #expect(draft.items == items)
    }

    @Test("T11-44 An empty item stays after the item whose text an Agent changed")
    func emptyItemAfterAChangedItem() {
        var draft = ChecklistDraft([three[0], item(""), three[1]])
        let ids = draft.rows.map(\.id)
        draft.update(from: [item("One, see log"), three[1]])
        #expect(texts(draft) == ["One, see log", "", "Two"])
        #expect(draft.rows.map(\.id) == ids)
    }

    @Test("T11-51 The item with the most similar text keeps the ID when an Agent also adds items", arguments: [
        (["One", "Two"], ["New", "One, see log", "Two"], [nil, 0, 1]),
        (["One", "Two"], ["One, see log", "New", "Two"], [0, nil, 1]),
        (["One", "Two"], ["New", "Agent: One", "Two"], [nil, 0, 1]),
        (["One", "Two"], ["One", "New", "Agent", "Two, see log"], [0, nil, nil, 1]),
        (["Zero", "One", "Two"], ["Zero", "New", "One, see log", "Two"], [0, nil, 1, 2]),
        (["One", "Two"], ["New", "One, see log", "Two, see log"], [nil, 0, 1]),
        (["abcdef"], ["abcxyz", "abxyef"], [nil, 0]),
        (["abcdef"], ["abxyef", "abcxyz"], [0, nil]),
        (["abcdef"], ["abcxyz", "xycdef"], [nil, 0]),
        (["কাজ শেষ"], ["নতুন", "কাজ শেষ, লগ"], [nil, 0]),
        (["One"], ["One a", "One b"], [0, nil]),
        (["One"], ["Task", "Plan"], [0, nil]),
    ] as [([String], [String], [Int?])])
    func mostSimilarTextKeepsTheID(old: [String], new: [String], from: [Int?]) {
        var draft = ChecklistDraft(old.map { item($0) })
        let ids = draft.rows.map(\.id)
        draft.update(from: new.map { item($0) })
        #expect(texts(draft) == new)
        #expect(Set(draft.rows.map(\.id)).count == new.count)
        #expect(draft.rows.map { ids.firstIndex(of: $0.id) } == from)
    }

    @Test("T11-54 A dragged item goes to the place of the pointer, also when an Agent changed the checklist", arguments: [
        (["One", "Two", "Three"], 0, 80, ["Two", "Three", "One"]),
        (["One", "Two", "Three"], 2, 0, ["Three", "One", "Two"]),
        (["One", "Two", "Three"], 1, 45, ["One", "Two", "Three"]),
        (["Agent", "One", "Two", "Three"], 0, 80, ["Agent", "Two", "Three", "One"]),
        (["Agent", "One", "Two", "Three"], 0, 50, ["Agent", "Two", "One", "Three"]),
        (["Agent", "One", "Two", "Three"], 1, 45, ["Agent", "One", "Two", "Three"]),
        (["Agent", "One", "Two", "Three"], 2, 20, ["Agent", "One", "Three", "Two"]),
        (["Agent", "Late", "One", "Two", "Three"], 0, 80, ["Agent", "Late", "Two", "Three", "One"]),
        (["One", "Two", "Three", "Agent"], 0, 80, ["Two", "Three", "One", "Agent"]),
        (["One", "Three"], 0, 80, ["Three", "One"]),
        (["Two", "Three"], 0, 80, ["Two", "Three"]),
    ] as [([String], Int, Double, [String])])
    func dragDuringAChange(changed: [String], dragged: Int, pointer: Double, expected: [String]) {
        var draft = ChecklistDraft(["One", "Two", "Three"].map { item($0) })
        let ids = draft.rows.map(\.id)
        let middles = Dictionary(uniqueKeysWithValues: zip(ids, [10.0, 40, 70]))
        draft.update(from: changed.map { item($0) })
        draft.drag(ids[dragged], to: pointer, middles: middles)
        #expect(texts(draft) == expected)
        #expect(Set(draft.rows.map(\.id)).count == expected.count)
    }

    @Test("T11-56 The time of the match grows in line with the number of items", .serialized, arguments: LongChange.allCases)
    private func timeOfTheMatch(change: LongChange) {
        func time(_ count: Int) -> Double {
            let items = longList(count)
            let changed = change.applied(to: items)
            var draft = ChecklistDraft(items)
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            draft.update(from: changed)
            let end = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            #expect(draft.items == changed)
            return Double(end - start)
        }
        var small = Double.infinity, large = Double.infinity, rounds = 0
        repeat {
            small = min(small, (0..<5).map { _ in time(100) }.min() ?? small)
            large = min(large, time(600))
            rounds += 1
        } while large / small >= 15 && rounds < 5
        #expect(large / small < 15, "6 times more items need \(large / small) times more time")
    }

    @Test("T11-56 All items of a long list keep their IDs when an Agent changes each of them", arguments: [
        LongChange.allTexts, .everySecondText, .allTicks,
    ])
    private func longListKeepsTheIDs(change: LongChange) {
        let items = longList(500)
        var draft = ChecklistDraft(items)
        let ids = draft.rows.map(\.id)
        draft.update(from: change.applied(to: items))
        #expect(draft.rows.map(\.id) == ids)
    }

    @Test("T11-56 The item with the most similar text keeps the ID when an Agent changes 20 items and adds one before them")
    func mostSimilarTextInAGroup() {
        let items = longList(20)
        var draft = ChecklistDraft(items)
        let ids = draft.rows.map(\.id)
        draft.update(from: [item("New")] + LongChange.allTexts.applied(to: items))
        #expect(Array(draft.rows.map(\.id).dropFirst()) == ids)
    }

    @Test("T11-61 An item that an Agent removed stays after the person changed its text, also with its old text", arguments: [
        ("One", "Onez"), ("One ", "One z"), ("", "z"),
    ])
    func erasedLetterInARemovedItem(erased: String, typed: String) {
        var draft = ChecklistDraft([item("One"), item("Two")])
        let id = draft.rows[0].id
        draft.update(from: [item("Two")], keeping: id)
        draft.setText("One ", of: id)
        #expect(draft.items == [item("Two")])
        draft.setText("One ক", of: id)
        #expect(draft.items == [item("One ক"), item("Two")])

        draft.setText(erased, of: id)
        #expect(draft.items.map(\.text) == [erased.trimmingCharacters(in: .whitespaces), "Two"].filter { !$0.isEmpty })
        draft.dropRemovedItems(except: nil)
        #expect(texts(draft) == [erased, "Two"])
        draft.setText(typed, of: id)
        #expect(draft.items == [item(typed), item("Two")])
    }

    @Test("T11-60 An item that stays while an Agent removes it is between the same items as before", arguments: [
        ("Beta", ["Gamma", "Delta"], ["Beta", "Gamma", "Delta"]),
        ("Gamma", ["Delta"], ["Gamma", "Delta"]),
        ("Gamma", ["Alpha", "Delta"], ["Alpha", "Gamma", "Delta"]),
        ("Beta", ["Alpha", "Delta"], ["Alpha", "Beta", "Delta"]),
        ("Gamma", ["Alpha", "Beta"], ["Alpha", "Beta", "Gamma"]),
        ("Delta", ["Alpha", "Beta"], ["Alpha", "Beta", "Delta"]),
        ("Beta", [], ["Beta"]),
    ])
    func placeOfARemovedItem(kept: String, changed: [String], expected: [String]) throws {
        var draft = ChecklistDraft(["Alpha", "Beta", "Gamma", "Delta"].map { item($0) })
        let id = try #require(draft.rows.first { $0.text == kept }).id
        draft.update(from: changed.map { item($0) }, keeping: id)
        #expect(texts(draft) == expected)
        draft.setText(kept + "x", of: id)
        #expect(draft.items.map(\.text) == expected.map { $0 == kept ? kept + "x" : $0 })
    }

    @Test("T11-42 Add an item gives the empty last item and adds no second one", arguments: ["", " ", "\u{200B}"])
    func addWithAnEmptyLastItem(text: String) {
        var draft = ChecklistDraft(three)
        let id = draft.add()
        draft.setText(text, of: id)
        let before = draft
        let again = draft.add()
        #expect(again == id)
        #expect(draft == before)
    }

    @Test("T11-42 Add an item adds a new last item when only a different item is empty")
    func addWithAnEmptyItemInTheMiddle() {
        var draft = ChecklistDraft([three[0], item(""), three[1]])
        let ids = draft.rows.map(\.id)
        let id = draft.add()
        #expect(draft.rows.map(\.id) == ids + [id])
        #expect(texts(draft) == ["One", "", "Two", ""])
    }

    @Test("T11-35 An empty item of the file shows one time and is not in the items to save")
    func emptyItemOfTheFile() {
        let items = [item("One"), item(""), item("Two", done: true)]
        var draft = ChecklistDraft(items)
        #expect(texts(draft) == ["One", "", "Two"])
        #expect(draft.items == [items[0], items[2]])
        let before = draft
        draft.update(from: items)
        #expect(draft == before)
    }

    @Test("T11-36 An item with only invisible signs counts as empty", arguments: [
        "\u{200B}", "\u{2060}\u{FEFF}", " \u{AD} ", "\u{200D}", "\u{2800}",
    ])
    func invisibleItemIsEmpty(text: String) {
        var draft = ChecklistDraft(three)
        draft.setText(text, of: draft.add())
        #expect(draft.items == three)
    }

    @Test("T11-36 A sign that is a part of a visible item stays", arguments: ["র\u{200D}্যাব", "❤️", "👨‍👩‍👧"])
    func joinerInAnItemStays(text: String) {
        #expect(ChecklistDraft([item(text)]).items == [item(text)])
    }
}

@MainActor
@Suite(.mainActorLimit) struct ChecklistTests {
    private let board = TemporaryBoard()
    private let path = "home/t1.md"
    private let key = TaskKey(project: "home", id: "t1")

    private func save(_ draft: ChecklistDraft, in model: BoardModel) async {
        model.setChecklist(draft.items, for: key)
        await model.flush()
        #expect(model.saveError == nil)
        #expect(model.conflicts.isEmpty)
    }

    private func restarted() async throws -> BoardModel {
        let model = BoardModel(disk: BoardDisk(root: board.root))
        await model.start()
        try #require(model.problems.isEmpty)
        return model
    }

    @Test("T11-01 The file is correct after each change of the checklist")
    func fileIsCorrectEachTime() async throws {
        let model = try await makeModel(board)
        var draft = ChecklistDraft([])
        let one = draft.add()
        draft.setText("One", of: one)
        await save(draft, in: model)
        #expect(board.read(path) == fileText(["[ ] One"]))

        let newRow = draft.pressReturn(in: one)
        let two = try #require(newRow)
        draft.setText("Two", of: two)
        await save(draft, in: model)
        #expect(board.read(path) == fileText(["[ ] One", "[ ] Two"]))

        draft.setText("One more", of: one)
        await save(draft, in: model)
        #expect(board.read(path) == fileText(["[ ] One more", "[ ] Two"]))

        draft.setDone(true, of: two)
        await save(draft, in: model)
        #expect(board.read(path) == fileText(["[ ] One more", "[x] Two"]))

        draft.move(two, to: 0)
        await save(draft, in: model)
        #expect(board.read(path) == fileText(["[x] Two", "[ ] One more"]))

        draft.setDone(false, of: two)
        draft.remove(one)
        await save(draft, in: model)
        #expect(board.read(path) == fileText(["[ ] Two"]))

        draft.remove(two)
        await save(draft, in: model)
        #expect(board.read(path) == original)
    }

    @Test("T11-02 Items with special signs are the same after a restart")
    func itemsAfterARestart() async throws {
        let items = [
            item("[x] Box in the text"), item("[ধাপ] এক: বাংলা", done: true), item("Quote \" and 'one' # sign: yes"),
            item("- dash"), item("{a: b}", done: true), item("C:\\temp\\new"), item("😀 ক্ষ"),
        ]
        let model = try await makeModel(board)
        await save(ChecklistDraft(items), in: model)
        #expect(model.tasks[key]?.checklist == items)
        #expect(try await restarted().tasks[key]?.checklist == items)
    }

    @Test("T11-02 A line break in an item becomes a space, and the file can be read", arguments: [
        "One\ntwo", "One\r\ntwo", "One\u{2028}two", "One \n two\n",
    ])
    func lineBreakInAnItem(text: String) async throws {
        let model = try await makeModel(board)
        model.setChecklist([item(text)], for: key)
        await model.flush()
        #expect(model.tasks[key]?.checklist == [item("One two")])
        #expect(try await restarted().tasks[key]?.checklist == [item("One two")])
    }

    @Test("T11-03 An empty item is not saved", arguments: ["", "  ", "\n"])
    func emptyItemIsNotSaved(text: String) async throws {
        let model = try await makeModel(board)
        model.setChecklist([item(text)], for: key)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.read(path) == original)

        model.setChecklist([item("One"), item(text, done: true), item("Two")], for: key)
        await model.flush()
        #expect(board.read(path) == fileText(["[ ] One", "[ ] Two"]))
    }

    @Test("T11-03 A new empty item stays while an Agent changes the checklist, and its text is saved later")
    func agentChangesTheChecklist() async throws {
        let model = try await makeModel(board)
        var draft = ChecklistDraft([item("One")])
        await save(draft, in: model)
        let newRow = draft.pressReturn(in: draft.rows[0].id)
        let id = try #require(newRow)
        model.setChecklist(draft.items, for: key)

        board.write(path, fileText(["[x] One", "[ ] Agent"]))
        await model.reload()
        draft.update(from: try #require(model.tasks[key]).checklist)
        #expect(draft.rows.map(\.text) == ["One", "Agent", ""])
        #expect(draft.rows.last?.id == id)

        draft.setText("Mine", of: id)
        await save(draft, in: model)
        #expect(board.read(path) == fileText(["[x] One", "[ ] Agent", "[ ] Mine"]))
    }

    @Test("T11-41 The text of an empty item at the top is saved at the top after a change of an Agent")
    func emptyItemAtTheTopIsSavedAtTheTop() async throws {
        let model = try await makeModel(board)
        var draft = ChecklistDraft([item("One"), item("Two")])
        await save(draft, in: model)
        let id = draft.rows[0].id
        draft.setText("", of: id)
        await save(draft, in: model)
        #expect(board.read(path) == fileText(["[ ] Two"]))

        board.write(path, fileText(["[ ] Agent", "[x] Two"]))
        await model.reload()
        draft.update(from: try #require(model.tasks[key]).checklist)
        #expect(draft.rows.map(\.text) == ["", "Agent", "Two"])
        #expect(draft.rows.first?.id == id)

        draft.setText("Mine", of: id)
        await save(draft, in: model)
        #expect(board.read(path) == fileText(["[ ] Mine", "[ ] Agent", "[x] Two"]))
    }

    @Test("T11-35 An empty item of the file goes away at the next change of the checklist, and not before")
    func emptyItemOfTheFileGoesAway() async throws {
        let model = try await makeModel(board)
        let text = fileText(["[ ] One", "[ ] ", "[x] Two"])
        board.write(path, text)
        await model.reload()
        let items = try #require(model.tasks[key]).checklist
        try #require(items.map(\.text) == ["One", "", "Two"])
        var draft = ChecklistDraft(items)
        draft.update(from: items)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.read(path) == text)

        draft.setDone(true, of: draft.rows[0].id)
        await save(draft, in: model)
        #expect(board.read(path) == fileText(["[x] One", "[x] Two"]))
    }

    @Test("T11-36 An item with only invisible signs is not saved")
    func invisibleItemIsNotSaved() async throws {
        let model = try await makeModel(board)
        model.setChecklist([item("\u{200B}"), item(" \u{2060} ")], for: key)
        #expect(!model.hasUnsavedEdits)
        await model.flush()
        #expect(board.read(path) == original)
    }
}
