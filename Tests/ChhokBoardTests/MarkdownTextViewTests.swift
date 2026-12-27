import AppKit
@testable import ChhokBoard
@testable import ChhokBoardKit
import Testing

extension ViewTests {
    @Suite(.serialized, .timeLimit(.minutes(3))) struct MarkdownTextViewTests {
        @Test("T12-29 Command-B and Command-I add the markers with each keyboard layout", arguments: [
            ("b", "b", 11, "**"),
            ("b", "ব", 11, "**"),
            ("i", "i", 34, "*"),
            ("i", "ই", 34, "*"),
        ])
        func shortcut(letter: String, letterOfLayout: String, code: UInt16, marker: String) async throws {
            let panel = try await Panel()
            defer { panel.close() }
            let editor = try #require(try await panel.editor() as? MarkdownTextView)
            await panel.select("brown", in: editor)
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: panel.window.windowNumber, context: nil, characters: letter,
                charactersIgnoringModifiers: letterOfLayout, isARepeat: false, keyCode: code
            ))
            #expect(panel.window.performKeyEquivalent(with: event), "The editor does not take the shortcut")
            try await panel.expect(
                "First line\n\nThe quick \(marker)brown\(marker) fox jumps\n\nLast line\n", in: editor
            )
        }
    }
}
