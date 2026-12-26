import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import SwiftUI
import Testing

private nonisolated enum Typing: String, CaseIterable, CustomTestStringConvertible {
    case letter, unfinishedLetter

    var testDescription: String { rawValue }
}

extension Panel {
    func ringPixels(around field: Field) throws -> Int {
        let content = try #require(window.contentView)
        let view = try view(of: field)
        let text = view.convert(view.bounds, to: nil)
        let outer = content.convert(text.insetBy(dx: field == .title ? -8 : -18, dy: field == .title ? -8 : -18), from: nil).intersection(content.bounds)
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
