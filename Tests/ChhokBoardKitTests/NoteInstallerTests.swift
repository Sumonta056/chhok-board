@testable import ChhokBoardKit
import Foundation
import Testing

private let claude = ".claude/CLAUDE.md"
private let codex = ".codex/AGENTS.md"
private let own = "# My rules\n\nKeep this.\n"

private func isReadable(_ error: (any Error)?) -> Bool {
    guard let message = error?.localizedDescription else { return false }
    return !message.isEmpty && !["ChhokBoardKit", "Error error", "NSCocoaErrorDomain"].contains(where: message.contains)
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

    @Test("A file that is not UTF-8 gives a readable error and stays")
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

    @Test("T14-14 The app writes no guide when the board does not load")
    func writesNoGuideWithoutABoard() async {
        home.write("ChhokBoard", "This is a file")
        let before = home.items()
        let model = BoardModel(disk: disk, saveDelay: .seconds(60), changes: silentWatch)

        await model.start()

        #expect(model.loadError != nil)
        #expect(home.items() == before)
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
