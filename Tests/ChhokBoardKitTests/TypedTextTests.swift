@testable import ChhokBoardKit
import Foundation
import Testing

private let key = TaskKey(project: "home", id: "t1")
private let body = "First line\n\nThe quick brown fox jumps\n\nLast line\n"

private enum FieldKind: CaseIterable {
    case title, tags, description

    var start: String {
        switch self {
        case .title: "Buy brown bread"
        case .tags: "Bug, brown, Design"
        case .description: body
        }
    }

    func text(of task: BoardTask) -> String {
        switch self {
        case .title: task.title
        case .tags: task.tags.joined(separator: ", ")
        case .description: task.description
        }
    }
}

private struct AgentChange: CustomTestStringConvertible {
    let testDescription: String
    var kind = FieldKind.description
    let texts: [String]

    static let sameField = [
        AgentChange(testDescription: "a line at the end", texts: [body + "\nAgent line\n"]),
        AgentChange(testDescription: "a line at the start", texts: ["Agent line\n" + body]),
        AgentChange(testDescription: "a word before the letter in the same line", texts: [body.replacing("The", with: "Agent, the")]),
        AgentChange(testDescription: "a word after the letter in the same line", texts: [body.replacing("jumps", with: "sleeps")]),
        AgentChange(testDescription: "both ends", texts: [body.replacing("First", with: "Agent first").replacing("Last", with: "Agent last")]),
        AgentChange(testDescription: "two changes", texts: ["One\n" + body, "One\n" + body + "Two\n"]),
        AgentChange(testDescription: "a change and back", texts: ["One\n" + body, body]),
        AgentChange(testDescription: "the title", kind: .title, texts: ["Agent: buy brown bread"]),
        AgentChange(testDescription: "the tags", kind: .tags, texts: ["Agent, Bug, brown, Design"]),
    ]
}

@MainActor
private final class Field {
    let model: BoardModel
    let kind: FieldKind
    private(set) var view: String
    private(set) var changesByTheApp = 0
    private var typed: TypedText
    private var unfinished: (before: String, after: String)?

    init(_ kind: FieldKind, of model: BoardModel) {
        self.model = model
        self.kind = kind
        view = model.tasks[key].map(kind.text) ?? ""
        typed = TypedText(view)
    }

    var modelText: String { model.tasks[key].map(kind.text) ?? "" }

    func type(_ text: String) {
        view = text
        typed.type(text, newest: modelText) { text in
            switch kind {
            case .title: model.setTitle(text, for: key, first: kind.start)
            case .tags: model.setTags(text, for: key)
            case .description: model.setDescription(text, for: key)
            }
            return modelText
        }
    }

    func typeLetter(_ letter: String, after word: String) throws {
        let place = try #require(view.range(of: word)).upperBound
        type(view[..<place] + letter + view[place...])
    }

    func start(_ letter: String, over word: String) throws {
        let place = try #require(view.range(of: word))
        let parts = (before: String(view[..<place.lowerBound]), after: String(view[place.upperBound...]))
        unfinished = parts
        view = parts.before + letter + parts.after
    }

    func finish(_ letter: String) throws {
        let parts = try #require(unfinished)
        unfinished = nil
        type(parts.before + letter + parts.after)
    }

    func cancel() throws {
        let parts = try #require(unfinished)
        unfinished = nil
        view = parts.before + parts.after
    }

    func update() {
        guard let text = typed.show(modelText, over: view, isUnfinished: unfinished != nil) else { return }
        view = text
        changesByTheApp += 1
    }
}

@MainActor
@Suite(.mainActorLimit, .timeLimit(.minutes(1))) struct TypedTextTests {
    private let board = TemporaryBoard()

    private func write(_ text: String? = nil, in kind: FieldKind = .description, tags: String? = nil) {
        func value(_ field: FieldKind) -> String { kind == field ? text ?? field.start : field.start }
        board.write(
            "home/t1.md",
            "---\ntitle: \"\(value(.title))\"\nstatus: To Do\ntags: [\(tags ?? value(.tags))]\norder: 1000\n---\n\n\(value(.description))"
        )
    }

    private func field(_ kind: FieldKind) async throws -> Field {
        let model = try await makeModel(board)
        write()
        await model.reload()
        let field = Field(kind, of: model)
        try #require(field.view == kind.start)
        return field
    }

    private func change(_ text: String, in field: Field) async throws {
        write(text, in: field.kind)
        await field.model.reload()
        try #require(field.modelText == text)
    }

    private func expect(_ text: String, in field: Field, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        #expect(field.modelText == text, "The app has a different text", sourceLocation: sourceLocation)
        field.update()
        #expect(field.view == text, "The view has a different text", sourceLocation: sourceLocation)
        await field.model.flush()
        field.update()
        let saved = try await BoardDisk(root: board.root).load().tasks[key]
        #expect(saved.map(field.kind.text) == text, "The file has a different text", sourceLocation: sourceLocation)
        #expect(field.view == text, "The view changes after the save", sourceLocation: sourceLocation)
        #expect(field.model.conflicts.isEmpty, sourceLocation: sourceLocation)
    }

    @Test("T05-54 A finished letter replaces only the selected word, and the change of an Agent stays", arguments: AgentChange.sameField)
    private func finishedLetter(_ change: AgentChange) async throws {
        let field = try await field(change.kind)
        try field.start("ক", over: "brown")
        field.update()
        for text in change.texts {
            try await self.change(text, in: field)
            field.update()
            #expect(field.modelText == text, "The unfinished letter goes to the app")
        }
        #expect(field.changesByTheApp == 0, "The app changes the view while a letter is not finished")
        try field.finish("কি")
        try await expect(try #require(change.texts.last).replacing("brown", with: "কি"), in: field)
    }

    @Test("T05-54 A finished letter replaces only the selected word when an Agent changes only the Tags", arguments: [true, false])
    func onlyTheTags(_ isChanged: Bool) async throws {
        let field = try await field(.description)
        try field.start("ক", over: "brown")
        if isChanged {
            write(tags: "Agent, Bug")
            await field.model.reload()
        }
        field.update()
        #expect(field.changesByTheApp == 0, "The app changes the view while a letter is not finished")
        #expect(field.modelText == body, "The unfinished letter goes to the app")
        try field.finish("কি")
        try await expect(body.replacing("brown", with: "কি"), in: field)
        #expect(field.model.tasks[key]?.tags == (isChanged ? ["Agent", "Bug"] : ["Bug", "brown", "Design"]))
        #expect(field.changesByTheApp == 0)
    }

    @Test("T05-54 The next letters after a finished letter go to the same place, before and after the view is new", arguments: [true, false])
    func nextLetter(_ isShownFirst: Bool) async throws {
        let field = try await field(.description)
        try field.start("ক", over: "brown")
        try await change("Agent line\n" + body, in: field)
        field.update()
        try field.finish("কি")
        if isShownFirst { field.update() }
        try field.typeLetter("ন", after: "কি")
        try await expect("Agent line\n" + body.replacing("brown", with: "কিন"), in: field)
    }

    @Test("T05-55 After a cancelled letter the view, the app and the file have the same text", arguments: [
        nil, "Agent line\n" + body, body + "\nAgent line\n",
    ])
    func cancelledLetter(_ agentText: String?) async throws {
        let field = try await field(.description)
        try field.start("ক", over: "brown")
        if let agentText { try await change(agentText, in: field) }
        field.update()
        #expect(field.changesByTheApp == 0, "The app changes the view while a letter is not finished")
        try field.cancel()
        field.update()
        try await expect(agentText ?? body, in: field)
    }

    @Test("T05-56 A letter goes in the newest text of the app when the view has an older text", arguments: AgentChange.sameField)
    private func letterInAnOldView(_ change: AgentChange) async throws {
        let field = try await field(change.kind)
        for text in change.texts { try await self.change(text, in: field) }
        try field.typeLetter("s", after: "brown")
        try await expect(try #require(change.texts.last).replacing("brown", with: "browns"), in: field)
    }

    @Test("T05-56 Each letter and each change of an Agent stay when the view is late", arguments: FieldKind.allCases)
    private func lettersInAnOldView(_ kind: FieldKind) async throws {
        let field = try await field(kind)
        let separator = kind == .tags ? ", " : " "
        try await change("Agent" + separator + kind.start, in: field)
        for letter in ["a", "b", "ক"] {
            let word = try #require(["browna", "brown"].first { field.view.contains($0) })
            try field.typeLetter(letter, after: field.view.contains("brownab") ? "brownab" : word)
        }
        try await expect("Agent" + separator + kind.start.replacing("brown", with: "brownabক"), in: field)
    }

    @Test("T05-56 A second change of an Agent between two letters stays when the view is late")
    func changeBetweenTwoLetters() async throws {
        let field = try await field(.description)
        try await change("One\n" + body, in: field)
        try field.typeLetter("a", after: "brown")
        await field.model.flush()
        let text = "One\n" + body.replacing("brown", with: "browna") + "Two\n"
        try await change(text, in: field)
        try field.typeLetter("b", after: "browna")
        try await expect(text.replacing("browna", with: "brownab"), in: field)
    }

    @Test("T05-56 Without a change of an Agent the person can type a space, a comma and a new text", arguments: [
        (FieldKind.title, ["Buy brown bread ", "Buy brown bread n"], "Buy brown bread n"),
        (.title, ["", "N", "Ne"], "Ne"),
        (.tags, ["Bug, brown, Design,", "Bug, brown, Design, ", "Bug, brown, Design, N"], "Bug, brown, Design, N"),
        (.tags, ["Bug, ", "Bug,  brown", "Bug,  browns"], "Bug, browns"),
    ])
    private func cleanedText(_ kind: FieldKind, _ texts: [String], _ result: String) async throws {
        let field = try await field(kind)
        for text in texts {
            field.type(text)
            field.update()
            #expect(field.view == text, "The app changes the text that the person types")
        }
        #expect(field.modelText == result)
        #expect(field.changesByTheApp == 0)
    }

    @Test("T05-57 The app does not change the view when nothing is new, so Undo stays", arguments: FieldKind.allCases)
    private func nothingNew(_ kind: FieldKind) async throws {
        let field = try await field(kind)
        field.update()
        try field.typeLetter("s", after: "brown")
        field.update()
        await field.model.flush()
        await field.model.reload()
        field.update()
        field.update()
        #expect(field.changesByTheApp == 0)
        #expect(field.view == kind.start.replacing("brown", with: "browns"))
        #expect(field.modelText == field.view)
    }
}
