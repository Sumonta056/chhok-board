# 06: Move and order tasks

**What to build:** The person moves a Task to a different position or a different Status by drag or by keyboard. The order is the same after a restart.

**Blocked by:** 04: Edit a task safely, 08: Navigate, find and filter tasks

**Status:** done

**Test cases:** [06-move-and-order-tasks](../../.claude/test-cases/06-move-and-order-tasks.md)

**Rules:** [CLAUDE.md](../../CLAUDE.md), [PLAN.md](../PLAN.md), [DESIGN.md](../DESIGN.md)

## Done when

- [x] A drag works in one column, to a different column, and to an empty column
- [x] A line shows where the Task will land, and a long column scrolls during the drag
- [x] The order is in the Task files and is the same after a restart
- [x] Most moves change only the file of the moved Task
- [x] When a filter hides Tasks, a move does not change their position
- [x] Option and an arrow key move the selected card, and the focus stays on it
- [x] VoiceOver offers the same moves

## Stages

Build the stages in order. In each stage the tester commits failing tests first, and the builder then makes them pass. Add the test case IDs to the names of the example tests.

### Stage 1: Move in the model

**Files:** create `Sources/ChhokBoardKit/Model/BoardModel+Move.swift`. Test in `Tests/ChhokBoardKitTests/BoardMoveTests.swift`.

**Interface produced, on `BoardModel`:** `public func move(_ key: TaskKey, to status: String, before next: String?)`

- `move` uses `BoardOrder.place` on the full column, not on the filtered column, and calls `edit` for each changed order.
- With hidden Tasks, `t3` before `t1` gives the full order `t3, t1, t2`.

```swift
@Test @MainActor func moveIsRightWithAFilter() async throws {
    let board = TemporaryBoard()
    let model = try await makeModel(board)
    model.edit(TaskKey(project: "home", id: "t2")) { $0.tags = ["Hidden"] }
    model.move(TaskKey(project: "home", id: "t3"), to: "To Do", before: "t1")
    #expect(model.columns(of: "home")[0].tasks.map(\.id) == ["t3", "t1", "t2"])
}
```

### Stage 2: Move Tasks

**Files:**
- Create: `Sources/ChhokBoard/Views/CardDrag.swift`
- Modify: `Sources/ChhokBoard/Views/ColumnView.swift`, `Sources/ChhokBoardKit/Model/BoardModel+Move.swift`
- Test: `Tests/ChhokBoardKitTests/BoardModelTests.swift`

**Interfaces:**
- Consumes: `BoardOrder.slot`, `BoardModel.move`
- Produces, on `BoardModel`: `public enum Direction: Sendable { case up, down, left, right }` and `public func nudge(_ key: TaskKey, _ direction: Direction)`

- **Write the failing tests** `nudgeMovesInAColumn` (`t1` down gives `t2, t1, t3`), `nudgeAtTheEdgeDoesNothing` and `nudgeRightChangesStatus` (`t1` goes to the end of `In Progress`). Add `hiddenTasksKeepTheirPlace`: with a filter that hides `t2`, move `t3` before `t1`, remove the filter, and expect `t3, t1, t2`.
- **Run them.** Expected: FAIL. Implement `nudge` on the visible Tasks, and `move` on the full column. Expected: PASS.
- **Add drag and drop.** Use `.draggable` with a `Codable` and `Transferable` value that holds the Project and the ID, and a `DropDelegate` on the column. Store the card frames with `onGeometryChange` in the coordinate space of the column. Show a 3-point line in the Status color at the slot, and a stronger wash on the column. Scroll the column when the pointer is less than 40 points from its top or bottom edge. Refuse a Task of a different Project.
- **Add the keyboard moves.** Option and an arrow key call `nudge` and keep the focus on the card. Add VoiceOver actions with the names `Move up`, `Move down`, `Move left` and `Move right`.
- **Test by hand with a copy of the fixture.** Drag a card in one column, to a different column, and to an empty column. Restart the app. Expected: the order is the same.
