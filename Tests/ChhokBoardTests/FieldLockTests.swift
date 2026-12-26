import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

private nonisolated enum Typing: String, CaseIterable, CustomTestStringConvertible {
    case letter, unfinishedLetter

    var testDescription: String { rawValue }
}

nonisolated enum DuePart: String, CaseIterable, CustomTestStringConvertible {
    case dueDate, reminder

    static let start = Due(day: Day("2027-03-03")!, remind: .morning)

    var testDescription: String { rawValue }
}

extension Panel {
    func ringPixels(around field: Field) throws -> Int {
        try ringPixels(around: view(of: field), margin: field == .title ? 8 : 18)
    }

    func ringPixels(around view: NSView, margin: Double) throws -> Int {
        let content = try #require(window.contentView)
        let text = view.convert(view.bounds, to: nil)
        let outer = content.convert(text.insetBy(dx: -margin, dy: -margin), from: nil).intersection(content.bounds)
        let image = try #require(content.bitmapImageRepForCachingDisplay(in: outer))
        content.cacheDisplay(in: outer, to: image)
        let bytes = try #require(image.bitmapData)
        try #require(image.samplesPerPixel == 4 && image.bitsPerSample == 8 && !image.isPlanar)
        var count = 0
        for y in 0..<image.pixelsHigh {
            for x in 0..<image.pixelsWide {
                let pixel = bytes + y * image.bytesPerRow + x * 4
                if Int(pixel[0]) - Int(pixel[1]) > 40 { count += 1 }
            }
        }
        return count
    }

    func addDueDate() async throws {
        try write(file: "---\ntitle: Alpha beta\nstatus: To Do\ntags: [Bug, Design]\ndue: 2027-03-03\nremind: \"09:00\"\norder: 1000\n---\n\n\(start)")
        await model.reload()
        await settle()
        try #require(model.tasks[key]?.due == DuePart.start)
    }

    func picker(of part: DuePart) throws -> NSDatePicker {
        func pickers(in view: NSView) -> [NSDatePicker] {
            [view as? NSDatePicker].compactMap(\.self) + view.subviews.flatMap(pickers)
        }
        let all = pickers(in: try #require(window.contentView))
        try #require(all.count == 2, "The panel does not have a Due Date and a Reminder")
        return try #require(all.first { $0.datePickerElements == (part == .dueDate ? .yearMonthDay : .hourMinute) })
    }

    func pressUp() async throws {
        let up = String(try #require(UnicodeScalar(NSUpArrowFunctionKey)))
        try await press(up, code: 126, modifiers: [.function, .numericPad])
    }

    func lock(_ part: DuePart) async throws {
        try moveFocus(to: picker(of: part))
        await settle()
        try await pressUp()
        let mine = try #require(model.tasks[key]?.due)
        try #require(part == .dueDate ? mine.day != DuePart.start.day : mine.remind != DuePart.start.remind, "The key does not change the \(part)")
        try write(file: "---\ntitle: Alpha beta\nstatus: To Do\ntags: [Bug, Design]\ndue: 2027-06-20\nremind: \"17:30\"\norder: 1000\n---\n\n\(start)")
        await model.flush()
        await settle()
        let conflict = try #require(model.conflicts[key])
        try #require(conflict.fields == [.due])
        #expect(conflict.mine.due == mine, "The change of the person is lost")
    }
}

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(2))) struct FieldLockTests {
        private func boardTexts(in panel: Panel) -> [String] {
            [panel.model.filter.search, panel.model.quickAdd?.title ?? "no new task"]
        }

        @Test("T10-80 A field that a conflict locks loses the cursor and the ring, the next letters go to no field, and it opens after the answer",
              arguments: Field.allCases, Typing.allCases)
        private func lockedField(_ field: Field, _ typing: Typing) async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            panel.window.showOutsideTheScreens()
            let editor = try await panel.editor(of: field)
            await panel.settle()
            #expect(await panel.waits { (try? panel.ringPixels(around: field)) ?? 0 > 200 }, "The test cannot see the ring")
            await panel.putCursor(after: field.word, in: editor)
            editor.type("X")
            await panel.settle()
            if typing == .unfinishedLetter {
                editor.startLetter("কি")
                await panel.settle()
                try #require(editor.hasMarkedText())
            }
            try panel.write("Theirs\n", title: "Theirs", tags: "Theirs")
            await panel.model.flush()
            await panel.settle()
            let locked: TaskField = field == .title ? .title : field == .tags ? .tags : .description
            let conflict = try #require(panel.model.conflicts[key])
            try #require(conflict.fields.contains(locked))
            #expect(field.text(of: conflict.mine).contains(field.word + (typing == .letter ? "X" : "Xকি")), "The letter is lost")

            #expect(panel.focusedField == nil, "The locked field keeps the cursor")
            #expect(!(panel.window.firstResponder is NSText), "A different field gets the cursor")
            #expect(await panel.waits { (try? panel.ringPixels(around: field)) == 0 }, "The locked field keeps the ring")

            let texts = Field.allCases.map(panel.text), before = boardTexts(in: panel), files = try panel.files()
            let task = panel.model.tasks[key]
            for letter in ["a", "b"] { try await panel.press(letter, code: letter == "a" ? 0 : 11) }
            await panel.model.flush()
            #expect(Field.allCases.map(panel.text) == texts)
            #expect(boardTexts(in: panel) == before)
            #expect(panel.model.tasks[key] == task)
            #expect(try panel.files() == files)
            #expect(panel.model.conflicts[key] == conflict)

            await panel.model.resolve(key, choosing: Dictionary(uniqueKeysWithValues: conflict.fields.map { ($0, .mine) }))
            await panel.settle()
            #expect(panel.focusedField == nil, "The field takes the cursor by itself")
            if field != .description { try await panel.click(field) }
            let opened = try await panel.editor(of: field)
            #expect(opened.isEditable && panel.focusedField == field)
            await panel.putCursor(after: field.word, in: opened)
            opened.type("Z")
            let saved = try #require(try await panel.savedTasks()[key])
            #expect(field.text(of: saved).contains(field.word + "Z"))
            #expect(await panel.waits { (try? panel.ringPixels(around: field)) ?? 0 > 200 }, "The open field has no ring")
        }

        @Test("T10-80 A Due Date and a Reminder that a conflict locks lose the cursor and the ring, the next keys go to no field, and they open after the answer",
              arguments: DuePart.allCases)
        func lockedDue(_ part: DuePart) async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            panel.window.showOutsideTheScreens()
            try await panel.addDueDate()
            let picker = try panel.picker(of: part)
            func ring() -> Int? { try? panel.ringPixels(around: picker, margin: 12) }
            try panel.moveFocus(to: picker)
            #expect(await panel.waits { ring() ?? 0 > 100 }, "The test cannot see the ring")
            try await panel.lock(part)

            #expect(panel.window.firstResponder === panel.window, "The locked field keeps the cursor, or a different field gets it")
            #expect(!picker.isEnabled)
            #expect(await panel.waits { ring() == 0 }, "The locked field keeps the ring")

            let texts = Field.allCases.map(panel.text), before = boardTexts(in: panel), files = try panel.files()
            let task = panel.model.tasks[key], conflict = panel.model.conflicts[key], date = picker.dateValue
            try await panel.press("5", code: 23)
            try await panel.pressUp()
            await panel.model.flush()
            #expect(picker.dateValue == date)
            #expect(Field.allCases.map(panel.text) == texts)
            #expect(boardTexts(in: panel) == before)
            #expect(panel.model.tasks[key] == task)
            #expect(try panel.files() == files)
            #expect(panel.model.conflicts[key] == conflict)

            await panel.model.resolve(key, choosing: [.due: .mine])
            await panel.settle()
            #expect(panel.window.firstResponder === panel.window, "The field takes the cursor by itself")
            let opened = try panel.picker(of: part)
            #expect(opened.isEnabled)
            let kept = try #require(panel.model.tasks[key]?.due)
            #expect(kept == conflict?.mine.due)
            try panel.moveFocus(to: opened)
            try await panel.pressUp()
            let saved = try #require(try await panel.savedTasks()[key]?.due)
            #expect(part == .dueDate ? saved.day != kept.day : saved.remind != kept.remind, "The open field takes no key")
            #expect(await panel.waits { ring() ?? 0 > 100 }, "The open field has no ring")
        }

        @Test("T10-80 The cursor stays in its field when a conflict locks a different field", arguments: Field.allCases)
        func otherFieldKeepsTheCursor(_ field: Field) async throws {
            let panel = try await Panel(showsBoard: true)
            defer { panel.close() }
            let editor = try await panel.editor(of: field)
            await panel.putCursor(after: field.word, in: editor)
            panel.model.edit(key) { $0.priority = .high }
            try panel.write(file: "---\ntitle: Alpha beta\nstatus: To Do\npriority: low\ntags: [Bug, Design]\norder: 1000\n---\n\n\(start)")
            await panel.model.flush()
            await panel.settle()
            try #require(panel.model.conflicts[key]?.fields == [.priority])
            #expect(panel.focusedField == field)
            editor.type("X")
            #expect(try await panel.savedTasks()[key].map(field.text)?.contains(field.word + "X") == true)
        }
    }
}
