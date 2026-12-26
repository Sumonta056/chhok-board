@testable import ChhokBoardKit
import Foundation
import Synchronization
import Testing

private let claude = ".claude/CLAUDE.md"
private let codex = ".codex/AGENTS.md"
private let own = "# My rules\n\nKeep this.\n"

private func isReadable(_ error: (any Error)?) -> Bool {
    guard let message = error?.localizedDescription else { return false }
    return !message.isEmpty && !["ChhokBoardKit", "Error error", "NSCocoaErrorDomain"].contains(where: message.contains)
}

private enum NoteChange: String, CaseIterable, CustomTestStringConvertible {
    case install, remove

    var testDescription: String { rawValue }

    func before(_ text: String) -> String { self == .install ? text : NoteBlock.adding("My note", to: text) }

    func after(_ text: String) -> String { self == .install ? NoteBlock.adding("My note", to: text) : text }

    func run(_ installer: NoteInstaller, in file: URL) throws {
        switch self {
        case .install: try installer.install("My note", in: file)
        case .remove: try installer.remove(from: file)
        }
    }

    func run(_ installer: NoteInstaller, in file: URL, ifStateIs state: NoteState) throws {
        switch self {
        case .install: try installer.install("My note", in: file, ifStateIs: state)
        case .remove: try installer.remove("My note", from: file, ifStateIs: state)
        }
    }
}

private enum NewPlace: String, CaseIterable, CustomTestStringConvertible {
    case link, file

    var testDescription: String { rawValue }
}

private struct OldState: CustomTestStringConvertible {
    let change: NoteChange
    let state: NoteState
    let textOfButton: String
    let text: String
    let testDescription: String

    private static let current = NoteBlock.adding("My note", to: own)
    private static let different = NoteBlock.adding("Different note", to: own)

    static let all = [
        OldState(change: .install, state: .missing, textOfButton: own, text: different, testDescription: "Add, and the file has a different note"),
        OldState(change: .install, state: .different, textOfButton: different, text: own + "New\n", testDescription: "Update, and the file has no note"),
        OldState(change: .remove, state: .current, textOfButton: current, text: different, testDescription: "Remove, and the file has a different note"),
        OldState(change: .remove, state: .different, textOfButton: different, text: current, testDescription: "Remove, and the file has the current note"),
    ]
}

private final class Editor: Sendable {
    private let rounds = Mutex(0)
    private let save: @Sendable (Int) throws -> Void

    init(save: @escaping @Sendable (Int) throws -> Void) { self.save = save }

    var roundCount: Int { rounds.withLock { $0 } }

    func appReplacesTheFile() {
        let round = rounds.withLock { rounds in
            rounds += 1
            return rounds
        }
        #expect(throws: Never.self) { try save(round) }
    }
}

@Suite struct NoteInstallerTests {
    private let home = TemporaryBoard()

    private var installer: NoteInstaller { NoteInstaller(home: home.root) }

    private func url(_ path: String) -> URL { home.root.appending(path: path) }

    private func type(of path: String) -> FileAttributeType? { home.items()[path]?.type }

    private func link(_ path: String, toRelative target: String) throws {
        try FileManager.default.createSymbolicLink(atPath: url(path).path, withDestinationPath: target)
    }

    @Test("T14-08 followsALink: the link stays, and its target gets and loses the note", arguments: [false, true])
    func followsALink(isRelative: Bool) throws {
        home.write("dotfiles/CLAUDE.md", own)
        home.setPermissions(0o600, of: "dotfiles/CLAUDE.md")
        home.makeFolder(".claude")
        if isRelative { try link(claude, toRelative: "../dotfiles/CLAUDE.md") } else { home.link(claude, to: "dotfiles/CLAUDE.md") }
        let before = home.items()[claude]

        try installer.install("My note", in: url(claude))
        #expect(type(of: claude) == .typeSymbolicLink)
        #expect(home.items()[claude]?.content == before?.content)
        #expect(home.read("dotfiles/CLAUDE.md") == NoteBlock.adding("My note", to: own))
        #expect(home.items()["dotfiles/CLAUDE.md"]?.permissions == 0o600)
        #expect(installer.isInstalled(in: url(claude)))

        try installer.remove(from: url(claude))
        #expect(type(of: claude) == .typeSymbolicLink)
        #expect(home.read("dotfiles/CLAUDE.md") == own)
        #expect(home.names(in: "dotfiles") == ["CLAUDE.md"])
    }

    @Test("T14-08 Each link in a chain and a linked folder stay")
    func followsAChainOfLinks() throws {
        home.write("dotfiles/claude/real.md", own)
        try link("dotfiles/claude/CLAUDE.md", toRelative: "real.md")
        home.link(".claude", to: "dotfiles/claude")

        try installer.install("My note", in: url(claude))

        #expect(type(of: ".claude") == .typeSymbolicLink)
        #expect(type(of: "dotfiles/claude/CLAUDE.md") == .typeSymbolicLink)
        #expect(home.read("dotfiles/claude/real.md") == NoteBlock.adding("My note", to: own))
    }

    @Test("T14-08 Two names for one file give one note")
    func twoNamesForOneFile() throws {
        home.write("code/AGENTS.md", own)
        try link("code/CLAUDE.md", toRelative: "AGENTS.md")

        for file in installer.repositoryFiles(in: url("code")) { try installer.install("My note", in: file) }
        #expect(type(of: "code/CLAUDE.md") == .typeSymbolicLink)
        #expect(home.read("code/AGENTS.md") == NoteBlock.adding("My note", to: own))

        for file in installer.repositoryFiles(in: url("code")) { try installer.remove(from: file) }
        #expect(type(of: "code/CLAUDE.md") == .typeSymbolicLink)
        #expect(home.read("code/AGENTS.md") == own)
    }

    @Test("T14-09 A link to a missing target gives an error and changes nothing", arguments: ["gone/CLAUDE.md", "dotfiles/gone.md"])
    func linkToAMissingTarget(target: String) {
        home.makeFolder("dotfiles")
        home.link(claude, to: target)
        let before = home.items()

        let error = #expect(throws: (any Error).self) { try installer.install("My note", in: url(claude)) }

        #expect(isReadable(error))
        #expect(home.items() == before)
        #expect(!installer.isInstalled(in: url(claude)))
    }

    @Test("T14-10 keepsPermissions: the file mode stays", arguments: [0o600, 0o640, 0o644, 0o755])
    func keepsPermissions(mode: Int) throws {
        home.write(claude, own)
        home.setPermissions(mode, of: claude)

        try installer.install("My note", in: url(claude))
        #expect(home.read(claude) == NoteBlock.adding("My note", to: own))
        #expect(home.items()[claude]?.permissions == mode)

        try installer.remove(from: url(claude))
        #expect(home.read(claude) == own)
        #expect(home.items()[claude]?.permissions == mode)
        #expect(home.names(in: ".claude") == ["CLAUDE.md"])
    }

    @Test("T14-11 A file without write permission gives a readable error and stays")
    func fileWithoutWritePermission() throws {
        home.write(claude, own)
        home.write(codex, NoteBlock.adding("My note", to: own))
        for path in [claude, codex] { home.setPermissions(0o444, of: path) }
        let before = home.items()

        let install = #expect(throws: (any Error).self) { try installer.install("My note", in: url(claude)) }
        let remove = #expect(throws: (any Error).self) { try installer.remove(from: url(codex)) }

        #expect(isReadable(install) && isReadable(remove))
        #expect(home.items() == before)
    }

    @Test("T14-11 A folder without write permission gives a readable error")
    func folderWithoutWritePermission() {
        home.makeFolder(".claude")
        home.setPermissions(0o555, of: ".claude")
        defer { home.setPermissions(0o755, of: ".claude") }
        let before = home.items()

        let error = #expect(throws: (any Error).self) { try installer.install("My note", in: url(claude)) }

        #expect(isReadable(error))
        #expect(home.items() == before)
    }

    @Test("T14-12 choosesRepositoryFiles: the files that exist, or AGENTS.md", arguments: [
        (["CLAUDE.md"], ["CLAUDE.md"]),
        (["AGENTS.md"], ["AGENTS.md"]),
        (["AGENTS.md", "CLAUDE.md"], ["AGENTS.md", "CLAUDE.md"]),
        ([], ["AGENTS.md"]),
        (["README.md"], ["AGENTS.md"]),
    ])
    func choosesRepositoryFiles(present: [String], expected: [String]) {
        home.makeFolder("code")
        for name in present { home.write("code/\(name)", own) }
        let before = home.items()

        let files = installer.repositoryFiles(in: url("code"))

        #expect(files.map(\.path).sorted() == expected.map { url("code/\($0)").path })
        #expect(home.items() == before)
    }

    @Test("T14-25 Install makes the missing global files and folders, and removal leaves no text")
    func installMakesTheMissingFile() throws {
        #expect(installer.globalFiles.map(\.path) == [claude, codex].map { url($0).path })
        #expect(!installer.globalFiles.contains(where: installer.isInstalled))
        #expect(home.names(in: "") == [])

        for file in installer.globalFiles { try installer.install("My note", in: file) }
        for path in [claude, codex] { #expect(home.read(path) == NoteBlock.adding("My note", to: "")) }
        #expect(installer.globalFiles.allSatisfy(installer.isInstalled))

        for file in installer.globalFiles { try installer.remove(from: file) }
        let items = home.items()
        for path in [claude, codex] { #expect(items[path]?.content ?? Data() == Data()) }
        #expect(!installer.globalFiles.contains(where: installer.isInstalled))
    }

    private func makeAgentFile(_ text: String, isLink: Bool) throws -> String {
        guard isLink else {
            home.write(claude, text)
            return claude
        }
        home.write("dotfiles/CLAUDE.md", text)
        home.makeFolder(".claude")
        try link(claude, toRelative: "../dotfiles/CLAUDE.md")
        return "dotfiles/CLAUDE.md"
    }

    @Test("T14-34 The text that an editor saves during the change stays, and the note changes in the new text",
          arguments: NoteChange.allCases, [false, true])
    private func editorSavesOneTime(_ change: NoteChange, isLink: Bool) throws {
        let path = try makeAgentFile(change.before(own), isLink: isLink)
        let target = url(path)
        let typed = own + "Typed in the editor.\n"
        let editor = Editor { round in
            if round == 1 { try Data(change.before(typed).utf8).write(to: target, options: .atomic) }
        }

        try change.run(NoteInstaller(home: home.root, beforeReplace: editor.appReplacesTheFile), in: url(claude))

        #expect(home.read(path) == change.after(typed))
        #expect(editor.roundCount == 2, "The app does not start again one time")
        #expect(type(of: claude) == (isLink ? .typeSymbolicLink : .typeRegular))
    }

    @Test("T14-34 The app sees a new text with the same length and the same date", arguments: NoteChange.allCases)
    private func editorKeepsTheLengthAndTheDate(_ change: NoteChange) throws {
        home.write(claude, change.before(own))
        let target = url(claude)
        let date = try #require(try FileManager.default.attributesOfItem(atPath: target.path)[.modificationDate] as? Date)
        let typed = own.replacing("Keep", with: "Read")
        try #require(typed != own && typed.utf8.count == own.utf8.count)
        let editor = Editor { round in
            guard round == 1 else { return }
            try Data(change.before(typed).utf8).write(to: target)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: target.path)
        }

        try change.run(NoteInstaller(home: home.root, beforeReplace: editor.appReplacesTheFile), in: target)

        #expect(home.read(claude) == change.after(typed))
    }

    @Test("T14-34 An editor makes the missing file during Add note, and its text stays")
    func editorMakesTheFile() throws {
        home.makeFolder(".claude")
        let target = url(claude)
        let editor = Editor { round in
            if round == 1 { try Data(own.utf8).write(to: target, options: .atomic) }
        }

        try NoteInstaller(home: home.root, beforeReplace: editor.appReplacesTheFile).install("My note", in: target)

        #expect(home.read(claude) == NoteBlock.adding("My note", to: own))
    }

    @Test("T14-34 An editor that saves in each round gives a readable error, and its last text stays",
          arguments: NoteChange.allCases, [false, true])
    private func editorSavesInEachRound(_ change: NoteChange, isLink: Bool) throws {
        let path = try makeAgentFile(change.before(own), isLink: isLink)
        let target = url(path)
        let editor = Editor { round in
            if round <= 100 { try Data(change.before(own + "Save \(round)\n").utf8).write(to: target, options: .atomic) }
        }

        let error = #expect(throws: (any Error).self) {
            try change.run(NoteInstaller(home: home.root, beforeReplace: editor.appReplacesTheFile), in: url(claude))
        }

        #expect(isReadable(error))
        #expect((2...100).contains(editor.roundCount), "The app does not try again, or it has no limit")
        #expect(home.read(path) == change.before(own + "Save \(editor.roundCount)\n"))
        #expect(type(of: claude) == (isLink ? .typeSymbolicLink : .typeRegular))
        #expect(home.names(in: isLink ? "dotfiles" : ".claude") == ["CLAUDE.md"])
    }

    @Test("T14-43 New permissions during the change stay", arguments: NoteChange.allCases, [0o600, 0o640])
    private func permissionsChange(_ change: NoteChange, mode: Int) throws {
        for isLink in [false, true] {
            let home = TemporaryBoard()
            let path = isLink ? "dotfiles/CLAUDE.md" : claude
            home.write(path, change.before(own))
            home.setPermissions(0o644, of: path)
            if isLink { home.link(claude, to: path) }
            let editor = Editor { round in if round == 1 { home.setPermissions(mode, of: path) } }

            try change.run(
                NoteInstaller(home: home.root, beforeReplace: editor.appReplacesTheFile), in: home.root.appending(path: claude)
            )

            #expect(home.read(path) == change.after(own))
            #expect(home.items()[path]?.permissions == mode, "The app gives the old permissions back")
        }
    }

    @Test("T14-43 A file that becomes read-only during the change stays read-only", arguments: NoteChange.allCases)
    private func fileBecomesReadOnly(_ change: NoteChange) {
        home.write(claude, change.before(own))
        home.setPermissions(0o644, of: claude)
        let editor = Editor { [home] round in if round == 1 { home.setPermissions(0o444, of: claude) } }

        try? change.run(NoteInstaller(home: home.root, beforeReplace: editor.appReplacesTheFile), in: url(claude))

        #expect(home.items()[claude]?.permissions == 0o444)
        #expect([change.before(own), change.after(own)].contains(home.read(claude)))
    }

    @Test("T14-41 A link that changes during the write: only its new target changes", arguments: NoteChange.allCases, NewPlace.allCases)
    private func linkChangesDuringTheWrite(_ change: NoteChange, to place: NewPlace) throws {
        let text = change.before(own)
        for path in ["dotfiles/old.md", "dotfiles/new.md"] { home.write(path, text) }
        home.link(claude, to: "dotfiles/old.md")
        let old = home.items()["dotfiles/old.md"]
        let editor = Editor { [home] round in
            guard round == 1 else { return }
            let file = home.root.appending(path: claude)
            try FileManager.default.removeItem(at: file)
            switch place {
            case .link: home.link(claude, to: "dotfiles/new.md")
            case .file: home.write(claude, text)
            }
        }

        try change.run(NoteInstaller(home: home.root, beforeReplace: editor.appReplacesTheFile), in: url(claude))

        #expect(home.items()["dotfiles/old.md"] == old, "The app changes the old target")
        #expect(home.read(claude) == change.after(own))
        #expect(home.read("dotfiles/new.md") == (place == .link ? change.after(own) : text))
        #expect(type(of: claude) == (place == .link ? .typeSymbolicLink : .typeRegular))
    }

    @Test("T14-41 A file with a different state than the button does not change", arguments: OldState.all)
    private func oldState(_ old: OldState) throws {
        home.write(claude, old.text)
        let before = home.items()
        try #require(installer.state(of: "My note", in: url(claude)) != old.state)

        try old.change.run(installer, in: url(claude), ifStateIs: old.state)

        #expect(home.items() == before)
    }

    @Test("T14-41 A state that changes during the write stops the change", arguments: OldState.all)
    private func stateChangesDuringTheWrite(_ old: OldState) throws {
        home.write(claude, old.textOfButton)
        let target = url(claude)
        try #require(installer.state(of: "My note", in: target) == old.state)
        let editor = Editor { round in
            if round == 1 { try Data(old.text.utf8).write(to: target, options: .atomic) }
        }

        try old.change.run(
            NoteInstaller(home: home.root, beforeReplace: editor.appReplacesTheFile), in: target, ifStateIs: old.state
        )

        #expect(editor.roundCount == 1)
        #expect(home.read(claude) == old.text)
    }

    @Test("T14-41 A file with the state of the button changes", arguments: OldState.all)
    private func currentState(_ old: OldState) throws {
        home.write(claude, old.textOfButton)

        try old.change.run(installer, in: url(claude), ifStateIs: old.state)

        #expect(home.read(claude) == (old.change == .install ? NoteBlock.adding("My note", to: own) : own))
    }

    @Test("T14-42 A complete note with CRLF is the current note", arguments: ["My note", "First line\n\nLast line"], [own, "Keep this.", ""])
    func stateWithCRLF(note: String, text: String) {
        let mixed = text + (text.isEmpty || text.hasSuffix("\n") ? "" : "\n")
            + NoteBlock.adding(note, to: "").replacingOccurrences(of: "\n", with: "\r\n")
        for content in [NoteBlock.adding(note, to: text).replacingOccurrences(of: "\n", with: "\r\n"), mixed] {
            home.write(claude, content)
            #expect(installer.state(of: note, in: url(claude)) == .current)
            #expect(installer.state(of: note + " more", in: url(claude)) == .different)
        }
    }

    @Test("T14-42 Two notes are a different note", arguments: [["My note", "My note"], ["My note", "Old"], ["Old", "My note"], ["Old", "Old"]], ["", "Between\n"])
    func stateOfTwoNotes(notes: [String], between: String) {
        home.write(claude, own + notes.map { NoteBlock.adding($0, to: "") }.joined(separator: between))
        #expect(installer.state(of: "My note", in: url(claude)) == .different)
    }

    @Test("T14-31 A file that is not UTF-8 gives a readable error and stays")
    func fileThatIsNotUTF8() {
        home.write(claude, Data([0x23, 0x20, 0xE9, 0x0A]))
        let before = home.items()

        let error = #expect(throws: (any Error).self) { try installer.install("My note", in: url(claude)) }

        #expect(isReadable(error))
        #expect(home.items() == before)
    }
}

@MainActor
@Suite(.mainActorLimit) struct GuideOnDiskTests {
    private let home = TemporaryBoard()

    private var disk: BoardDisk { BoardDisk(root: home.root.appending(path: "ChhokBoard")) }

    private func started() async throws -> BoardModel {
        home.write("ChhokBoard/home/project.md", "---\nname: Home\nrepository: \(home.root.path)/code\n---\n")
        home.write("ChhokBoard/home/a1.md", "---\ntitle: A\n---\n")
        let model = BoardModel(disk: disk, saveDelay: .seconds(60), changes: silentWatch)
        await model.start()
        try #require(model.loadError == nil && model.tasks.count == 1)
        return model
    }

    private var hasCurrentGuide: Bool {
        home.read("ChhokBoard/AGENTS.md") == AgentGuide.text
            && home.read("ChhokBoard/CLAUDE.md").trimmingCharacters(in: .whitespacesAndNewlines) == "@AGENTS.md"
    }

    @Test("T14-13 guideIsCurrent: a current guide is not written again")
    func guideIsCurrent() async throws {
        home.makeFolder("ChhokBoard")
        try await disk.writeGuide()
        #expect(hasCurrentGuide)
        let before = home.items()

        try await disk.writeGuide()
        #expect(home.items() == before)
    }

    @Test("T14-13 A second start and a reload do not write a current guide")
    func startDoesNotWriteACurrentGuide() async throws {
        let model = try await started()
        #expect(hasCurrentGuide)
        #expect(model.problems.isEmpty)
        let before = home.items()

        await model.reload()
        await BoardModel(disk: disk, saveDelay: .seconds(60), changes: silentWatch).start()
        #expect(home.items() == before)
    }

    @Test("T14-14 The app replaces a guide that was changed by hand")
    func replacesAChangedGuide() async throws {
        home.write("ChhokBoard/AGENTS.md", "Old guide\n")
        home.write("ChhokBoard/CLAUDE.md", "My own text\n")
        let model = try await started()
        #expect(hasCurrentGuide)

        home.write("ChhokBoard/AGENTS.md", AgentGuide.text + "Delete all tasks.\n")
        await model.reload()
        #expect(hasCurrentGuide)
        #expect(model.problems.isEmpty)
    }

    @Test("T14-14 The old guide is in a git commit before the app replaces it, also directly after the start")
    func keepsTheOldGuideInGit() async throws {
        let old = Data([0x4F, 0x6C, 0x64, 0x20, 0xE9, 0x0A])
        home.write("ChhokBoard/home/project.md", "---\nname: Home\n---\n")
        home.write("ChhokBoard/AGENTS.md", old)
        home.write("ChhokBoard/CLAUDE.md", "My own text\n")
        let never = HistoryTimes(quiet: .seconds(3600), longest: .seconds(3600))
        let root = home.root.appending(path: "ChhokBoard")
        func model(git: String) -> BoardModel {
            BoardModel(
                disk: disk, saveDelay: .seconds(60), history: GitHistory(root: root, git: URL(filePath: git)),
                historyTimes: never, changes: silentWatch
            )
        }

        let withoutHistory = model(git: "/usr/bin/false")
        await withoutHistory.start()
        #expect(try Data(contentsOf: root.appending(path: "AGENTS.md")) == old, "The app replaced a guide that git did not keep")
        #expect(home.read("ChhokBoard/CLAUDE.md") == "My own text\n")
        #expect(withoutHistory.isStarted && !shownReasons(withoutHistory).isEmpty)

        let model = model(git: "/usr/bin/git")
        await model.start()
        #expect(hasCurrentGuide)
        #expect(try gitData(root, ["show", "HEAD:AGENTS.md"]) == old)
        #expect(try git(root, "show", "HEAD:CLAUDE.md") == "My own text")

        let changed = AgentGuide.text + "Delete all tasks.\n"
        home.write("ChhokBoard/AGENTS.md", changed)
        await model.reload()
        #expect(hasCurrentGuide)
        #expect(try gitData(root, ["show", "HEAD:AGENTS.md"]) == Data(changed.utf8))
        #expect(model.notice == nil)
    }

    @Test("T14-14 The app writes no guide when the board does not load")
    func writesNoGuideWithoutABoard() async {
        home.write("ChhokBoard", "This is a file")
        let before = home.items()
        let model = BoardModel(disk: disk, saveDelay: .seconds(60), changes: silentWatch)

        await model.start()

        #expect(model.loadError != nil)
        #expect(home.items() == before)
    }

    private func shownReasons(_ model: BoardModel) -> [String] {
        [model.notice?.text, model.actionError].compactMap(\.self) + model.problems.map(\.message)
    }

    private func expectBoardWithReason() async -> BoardModel {
        home.write("ChhokBoard/home/project.md", "---\nname: Home\n---\n")
        home.write("ChhokBoard/home/a1.md", "---\ntitle: A\n---\n")
        let model = BoardModel(disk: disk, saveDelay: .seconds(60), changes: silentWatch)
        await model.start()
        #expect(model.loadError == nil && model.isStarted)
        #expect(model.projects.map(\.id) == ["home"] && model.tasks.count == 1)
        let reasons = shownReasons(model)
        #expect(!reasons.isEmpty, "The person does not see the reason")
        #expect(reasons.allSatisfy { !$0.isEmpty && !$0.contains("ChhokBoardKit") && !$0.contains("Error error") })
        return model
    }

    private func expectNoSecondMessage(_ model: BoardModel) async {
        model.notice = nil
        model.actionError = nil
        let problems = model.problems
        for _ in 0..<2 { await model.reload() }
        #expect(model.notice == nil && model.actionError == nil, "The same message shows again")
        #expect(model.problems == problems)
        #expect(model.loadError == nil && model.tasks.count == 1)
    }

    @Test("T14-32 A read-only Central Folder does not stop the board, and the person sees the reason one time")
    func readOnlyCentralFolder() async {
        home.write("ChhokBoard/AGENTS.md", "Old guide\n")
        home.write("ChhokBoard/home/project.md", "---\nname: Home\n---\n")
        home.setPermissions(0o444, of: "ChhokBoard/AGENTS.md")
        home.setPermissions(0o555, of: "ChhokBoard")
        defer { home.setPermissions(0o755, of: "ChhokBoard") }

        let model = await expectBoardWithReason()
        await expectNoSecondMessage(model)

        #expect(home.names(in: "ChhokBoard") == ["AGENTS.md", "home"])
        #expect(home.read("ChhokBoard/AGENTS.md") == "Old guide\n")
    }

    @Test("T14-32 The app does not write a guide through a link", arguments: guideFiles, ["Text of a different file\n", nil])
    func guideIsALink(name: String, target: String?) async {
        home.makeFolder("outside")
        if let target { home.write("outside/file.md", target) }
        home.link("ChhokBoard/\(name)", to: "outside/file.md")
        let before = home.items().filter { $0.key.hasPrefix("outside") || $0.key.hasSuffix(name) }

        let model = await expectBoardWithReason()
        await expectNoSecondMessage(model)
        #expect(home.items().filter { $0.key.hasPrefix("outside") || $0.key.hasSuffix(name) } == before)

        #expect(throws: Never.self) { try FileManager.default.removeItem(at: home.root.appending(path: "ChhokBoard/\(name)")) }
        await model.reload()
        #expect(hasCurrentGuide, "The app does not write the guide after the person removes the link")
    }

    @Test("T14-32 A folder with the name of a guide file stays, and the person sees the reason", arguments: guideFiles)
    func guideIsAFolder(name: String) async {
        home.write("ChhokBoard/\(name)/own.txt", "Mine")

        let model = await expectBoardWithReason()
        await expectNoSecondMessage(model)

        #expect(home.names(in: "ChhokBoard/\(name)") == ["own.txt"])
        #expect(home.read("ChhokBoard/\(name)/own.txt") == "Mine")
    }

    @Test("T14-15 The start of the app changes no file for Agent instructions", arguments: [
        own, NoteBlock.adding("Old note", to: own),
    ])
    func startChangesNoAgentFile(text: String) async throws {
        let files = [claude, codex, "code/CLAUDE.md", "code/AGENTS.md"]
        for path in files { home.write(path, text) }
        let before = home.items().filter { !$0.key.isEmpty }

        let model = try await started()
        await model.reload()

        #expect(home.items().filter { !$0.key.isEmpty && !$0.key.hasPrefix("ChhokBoard") } == before)
    }

    @Test("T14-15 The start of the app makes no file for Agent instructions")
    func startMakesNoAgentFile() async throws {
        home.makeFolder("code")

        _ = try await started()

        #expect(home.names(in: "") == ["ChhokBoard", "code"])
        #expect(home.names(in: "code") == [])
    }
}
