import ChhokBoardKit
import Foundation
import Testing

private enum Place: CaseIterable, Sendable { case repository, global }

private enum IgnorePlace: CaseIterable, Sendable { case excludesFile, home, configHome }

private enum Call: CaseIterable, Sendable {
    case commitAll, record

    func run(_ history: GitHistory, _ message: String) async throws {
        switch self {
        case .commitAll: try await history.commitAll(message)
        case .record: try await history.record("mine", at: "home/a.md", message: message)
        }
    }
}

@Suite(.serialized, .timeLimit(.minutes(5))) struct GitHistoryTests {
    private let board = TemporaryBoard()
    private let elsewhere = TemporaryBoard()

    private var environment: [String: String] {
        ["PATH": "/usr/bin:/bin", "HOME": elsewhere.root.path]
    }

    private var history: GitHistory { GitHistory(root: board.root, environment: environment) }

    private func history(git script: String) -> GitHistory {
        elsewhere.write("git", "#!/bin/sh\n\(script)\nexec /usr/bin/git \"$@\"\n")
        elsewhere.setPermissions(0o755, of: "git")
        return GitHistory(root: board.root, git: elsewhere.root.appending(path: "git"), environment: environment)
    }

    private func failing(_ command: String) -> String {
        "for a in \"$@\"; do if [ \"$a\" = \(command) ]; then echo \"fatal: no \(command)\" >&2; exit 128; fi; done"
    }

    private func messages() throws -> [String] {
        try git(board.root, "log", "--format=%s").components(separatedBy: "\n")
    }

    private func files(in commit: String = "HEAD") throws -> Set<String> {
        let names = try git(board.root, "ls-tree", "-r", "-z", "--name-only", commit)
        return Set(names.split(separator: "\0").map(String.init))
    }

    private func content(_ path: String, in commit: String = "HEAD") throws -> String {
        String(decoding: try gitData(board.root, ["show", "\(commit):\(path)"]), as: UTF8.self)
    }

    private func filesOnDisk() -> [String: TemporaryBoard.Item] {
        board.items().filter { !$0.key.isEmpty && $0.key != ".git" && !$0.key.hasPrefix(".git/") }
    }

    private func expectGitError(_ action: () async throws -> Void) async {
        let error = await #expect(throws: GitError.self) { try await action() }
        guard case .failed(let message)? = error else { return }
        #expect(!message.isEmpty)
    }

    @Test("T10-01 The first commit in a new folder makes a repository with one commit that has all files")
    func firstCommit() async throws {
        board.write("home/a.md", "one\n")
        board.write("home/attachments/a/x.png", Data([0, 255, 10, 13, 0]))
        let before = filesOnDisk()
        try await history.commitAll("Update board")

        #expect(try git(board.root, "rev-parse", "--git-dir") == ".git")
        #expect(try messages() == ["Update board"])
        #expect(try files() == ["home/a.md", "home/attachments/a/x.png"])
        #expect(try gitData(board.root, ["show", "HEAD:home/attachments/a/x.png"]) == Data([0, 255, 10, 13, 0]))
        #expect(try git(board.root, "log", "--format=%an <%ae>") == "Chhok Board <chhok-board@localhost>")
        #expect(try git(board.root, "status", "--porcelain") == "")
        #expect(filesOnDisk() == before)
    }

    @Test("T10-01 The next commit has the new, the changed and the removed files")
    func nextCommit() async throws {
        board.write("home/a.md", "one")
        board.write("home/b.md", "one")
        let history = history
        try await history.commitAll("First")
        board.write("home/a.md", "two")
        board.write("work/c.md", "new")
        try FileManager.default.removeItem(at: board.root.appending(path: "home/b.md"))
        try await history.commitAll("Second")

        #expect(try messages() == ["Second", "First"])
        #expect(try files() == ["home/a.md", "work/c.md"])
        #expect(try content("home/a.md") == "two")
        #expect(try content("home/b.md", in: "HEAD~1") == "one")
    }

    @Test("T10-02 No change makes no commit, also when a file is written again with the same text or by a new GitHistory")
    func noChange() async throws {
        board.write("home/a.md", "one")
        let first = history
        try await first.commitAll("First")
        let head = try git(board.root, "rev-parse", "HEAD")
        try await first.commitAll("Nothing changed")
        board.write("home/a.md", "one")
        try await first.commitAll("Same text")
        try await history.commitAll("New object")

        #expect(try git(board.root, "rev-parse", "HEAD") == head)
        #expect(try messages() == ["First"])
    }

    @Test("T10-02 An empty folder makes no commit and no error, and the first file is then committed")
    func emptyFolder() async throws {
        let history = history
        try await history.commitAll("Empty")
        #expect(try git(board.root, "rev-list", "--all", "--count") == "0")
        board.write("home/a.md", "one")
        try await history.commitAll("First")
        #expect(try messages() == ["First"])
    }

    @Test("T10-03 Commit signing and hooks that fail do not stop a commit", arguments: Place.allCases)
    fileprivate func signingAndHooks(_ place: Place) async throws {
        for hook in ["pre-commit", "prepare-commit-msg", "commit-msg", "reference-transaction"] {
            elsewhere.write("hooks/\(hook)", "#!/bin/sh\nexit 1\n")
            elsewhere.setPermissions(0o755, of: "hooks/\(hook)")
        }
        board.write("home/a.md", "one")
        let history = history
        try await history.commitAll("First")
        let settings = [
            "commit.gpgsign": "true", "gpg.program": "/usr/bin/false", "user.useConfigOnly": "true",
            "core.hooksPath": elsewhere.root.appending(path: "hooks").path,
        ]
        for (name, value) in settings {
            let file = place == .global ? ["--file", elsewhere.root.appending(path: ".gitconfig").path] : []
            _ = try gitData(board.root, ["config"] + file + [name, value])
        }
        #expect(throws: GitCommandError.self) {
            try gitData(board.root, ["commit", "--allow-empty", "-m", "By hand"], environment: environment)
        }

        board.write("home/a.md", "two")
        try await history.commitAll("Second")
        try await history.record("mine", at: "home/a.md", message: "Keep")
        try await history.commitAll("Third")
        try await history.commitAll("Nothing changed")
        #expect(try messages() == ["Third", "Keep", "Second", "First"])
    }

    @Test("T10-03 A hook that the global git settings define with hook.<name>.command does not stop a commit",
          arguments: ["pre-commit", "prepare-commit-msg", "commit-msg", "reference-transaction"])
    func hooksInTheSettings(_ event: String) async throws {
        board.write("home/a.md", "one")
        elsewhere.write("fail.sh", "#!/bin/sh\nexit 1\n")
        elsewhere.setPermissions(0o755, of: "fail.sh")
        let script = elsewhere.root.appending(path: "fail.sh").path
        elsewhere.write(".gitconfig", "[hook \"guard\"]\n\tevent = \(event)\n\tcommand = \(script)\n")
        let history = history
        try await history.commitAll("First")
        try await history.record("mine", at: "home/a.md", message: "Keep")
        #expect(try messages() == ["Keep", "First"])
    }

    @Test("T10-04 The Central Folder has its own history when a parent folder is a repository", arguments: Call.allCases)
    fileprivate func parentRepository(_ first: Call) async throws {
        try git(elsewhere.root, "init", "-q")
        elsewhere.write("parent.txt", "parent")
        try git(elsewhere.root, "add", "-A")
        try git(elsewhere.root, "-c", "user.name=a", "-c", "user.email=a@a", "commit", "-qm", "Parent")
        elsewhere.write("ChhokBoard/home/a.md", "one")
        let root = elsewhere.root.appending(path: "ChhokBoard")
        let index = try Data(contentsOf: elsewhere.root.appending(path: ".git/index"))
        try await first.run(GitHistory(root: root, environment: environment), "Board")

        #expect(try git(root, "rev-parse", "--git-dir") == ".git")
        #expect(try git(root, "log", "--format=%s") == "Board")
        #expect(try git(root, "ls-tree", "-r", "--name-only", "HEAD") == "home/a.md")
        #expect(try git(elsewhere.root, "log", "--all", "--format=%s") == "Parent")
        #expect(try Data(contentsOf: elsewhere.root.appending(path: ".git/index")) == index)
    }

    @Test("T10-04 Git variables of the process that starts the app do not send a commit to a different repository",
          arguments: Call.allCases)
    fileprivate func gitVariables(_ first: Call) async throws {
        let other = TemporaryBoard()
        try git(other.root, "init", "-q")
        other.write("other.txt", "other")
        try git(other.root, "add", "-A")
        try git(other.root, "-c", "user.name=a", "-c", "user.email=a@a", "commit", "-qm", "Other")
        let before = other.items()
        let folder = other.root.appending(path: ".git").path
        var environment = environment
        environment["GIT_DIR"] = folder
        environment["GIT_COMMON_DIR"] = folder
        environment["GIT_WORK_TREE"] = other.root.path
        environment["GIT_INDEX_FILE"] = folder + "/index"
        environment["GIT_OBJECT_DIRECTORY"] = folder + "/objects"
        environment["GIT_PREFIX"] = "home/"
        environment["GIT_AUTHOR_NAME"] = "Other"
        environment["GIT_COMMITTER_NAME"] = "Other"
        board.write("home/a.md", "one")
        let history = GitHistory(root: board.root, environment: environment)
        try await first.run(history, "First")
        board.write("home/a.md", "two")
        try await history.commitAll("Second")

        #expect(try messages() == ["Second", "First"])
        #expect(try files() == ["home/a.md"])
        #expect(try content("home/a.md") == "two")
        #expect(try Set(git(board.root, "log", "--format=%an, %cn").components(separatedBy: "\n"))
            == ["Chhok Board, Chhok Board"])
        #expect(other.items() == before)
    }

    private static let names = [
        "home/with two  spaces.md", "রান্না ঘর/কাজের তালিকা.md", "home/\"double\" and 'single'.md", "home/a\nb.md",
        "home/tab\tand\\slash.md", "-home/-A.md", "--all/--force.md", "home/*.md", "home/[a].md", ":(top)/x.md",
        "home/$(id)`id`;.md", "home/a,b.md", "home/#a.md",
    ]

    @Test("T10-05 Files with spaces, Bangla, quotes and other special names are in the commit")
    func specialNames() async throws {
        for name in Self.names { board.write(name, "Text of \(name)") }
        try await history.commitAll("Names")
        #expect(try files() == Set(Self.names))
        for name in Self.names { #expect(try content(name) == "Text of \(name)") }
        #expect(try git(board.root, "status", "--porcelain") == "")
    }

    @Test("T10-05 A version that is not on disk goes to the correct file with a special name")
    func recordsASpecialName() async throws {
        for name in Self.names { board.write(name, "theirs") }
        let history = history
        try await history.commitAll("Save")
        for name in Self.names {
            try await history.record("Mine of \(name)", at: name, message: "Keep")
            #expect(try git(board.root, "diff", "--name-only", "-z", "HEAD~1", "HEAD") == name + "\0")
            #expect(try content(name) == "Mine of \(name)")
        }
        #expect(try files() == Set(Self.names))
    }

    @Test("T10-06 A version that is not on disk is in the history, and the file does not change")
    func recordsAVersionThatIsNotOnDisk() async throws {
        let history = GitHistory(root: board.root)
        board.write("home/a.md", "theirs")
        try await history.commitAll("Save")
        let before = filesOnDisk()
        try await history.record("mine", at: "home/a.md", message: "Keep your version")
        #expect(filesOnDisk() == before)
        try await history.commitAll("Save")

        #expect(filesOnDisk() == before)
        #expect(board.read("home/a.md") == "theirs")
        #expect(try git(board.root, "log", "--format=%s", "--", "home/a.md") == "Save\nKeep your version\nSave")
        #expect(try content("home/a.md", in: "HEAD~1") == "mine")
        #expect(try content("home/a.md") == "theirs")
    }

    @Test("T10-06 The history has the exact text and the exact message",
          arguments: ["", "no line break", "line\r\nline\r\n\n\n", "রান্না \u{0} é e\u{301}\n"], [1, 100_000])
    func recordsTheExactText(_ part: String, _ count: Int) async throws {
        let text = String(repeating: part, count: count)
        elsewhere.write(".gitconfig", "[core]\n\tautocrlf = input\n\tsafecrlf = false\n")
        board.write("home/a.md", "theirs")
        let history = history
        let message = "Keep your version of -m \"রান্না\" 'a' #1"
        try await history.commitAll("Save")
        try await history.record(text, at: "home/a.md", message: message)
        #expect(try gitData(board.root, ["show", "HEAD:home/a.md"]) == Data(text.utf8))
        #expect(try messages() == [message, "Save"])
    }

    @Test("T10-06 A recorded version changes only its own file in the history, and other changes stay for the next commit")
    func recordsOnlyOneFile() async throws {
        board.write("home/a.md", "theirs")
        board.write("home/b.md", "one")
        let history = history
        try await history.commitAll("Save")
        board.write("home/b.md", "two")
        board.write("home/c.md", "new")
        try await history.record("mine", at: "home/a.md", message: "Keep")
        #expect(try files() == ["home/a.md", "home/b.md"])
        #expect(try content("home/b.md") == "one")

        try await history.commitAll("Save again")
        #expect(try content("home/a.md") == "theirs")
        #expect(try content("home/b.md") == "two")
        #expect(try content("home/c.md") == "new")
        #expect(try messages() == ["Save again", "Keep", "Save"])
    }

    @Test("T10-06 A version of a file that is not on disk is in the history, and the app does not write the file",
          arguments: [false, true])
    func recordsAMissingFile(_ hasCommit: Bool) async throws {
        board.write("home/b.md", "one")
        let history = history
        if hasCommit { try await history.commitAll("Save") }
        let before = filesOnDisk()
        try await history.record("mine", at: "work/a.md", message: "Keep")
        #expect(try content("work/a.md") == "mine")
        #expect(try messages() == (hasCommit ? ["Keep", "Save"] : ["Keep"]))
        #expect(filesOnDisk() == before)

        try await history.commitAll("Next")
        #expect(try files() == ["home/b.md"])
        #expect(try content("work/a.md", in: "HEAD~1") == "mine")
    }

    @Test("T10-06 Commits and versions stay in the history of a detached HEAD")
    func detachedHead() async throws {
        board.write("home/a.md", "one")
        let history = history
        try await history.commitAll("First")
        try git(board.root, "checkout", "-q", "--detach")
        board.write("home/a.md", "two")
        try await history.commitAll("Second")
        try await history.record("mine", at: "home/a.md", message: "Keep")
        #expect(try messages() == ["Keep", "Second", "First"])
        #expect(try content("home/a.md") == "mine")
        #expect(board.read("home/a.md") == "two")
    }

    @Test("T10-06 Calls at the same time lose no version")
    func callsAtTheSameTime() async throws {
        board.write("home/a.md", "theirs")
        let history = history
        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 1...8 {
                group.addTask {
                    try await history.record("mine \(number)", at: "home/a.md", message: "Keep \(number)")
                }
                if number.isMultiple(of: 2) { group.addTask { try await history.commitAll("Save") } }
            }
            try await group.waitForAll()
        }
        try await history.commitAll("Save")

        let commits = try git(board.root, "log", "--format=%H %s").components(separatedBy: "\n")
        let kept = commits.filter { $0.contains(" Keep ") }
        #expect(kept.count == 8)
        for commit in kept {
            let parts = commit.components(separatedBy: " ")
            #expect(try content("home/a.md", in: parts[0]) == "mine \(try #require(parts.last))")
        }
        #expect(try content("home/a.md") == "theirs")
        #expect(board.read("home/a.md") == "theirs")
    }

    @Test("T10-07 A lock file gives an error, and the next commit works after its removal",
          arguments: ["index.lock", "HEAD.lock"])
    func lockFile(_ name: String) async throws {
        board.write("home/a.md", "one")
        let history = history
        try await history.commitAll("First")
        board.write("home/a.md", "two")
        let before = filesOnDisk()
        board.write(".git/\(name)", "")
        await expectGitError { try await history.commitAll("Locked") }
        #expect(try messages() == ["First"])
        #expect(board.names(in: ".git").contains(name))
        #expect(filesOnDisk() == before)

        try FileManager.default.removeItem(at: board.root.appending(path: ".git/\(name)"))
        try await history.commitAll("Second")
        #expect(try messages() == ["Second", "First"])
        #expect(try content("home/a.md") == "two")
    }

    @Test("T10-08 A git program that is missing or cannot run gives a GitError and changes no file",
          arguments: Call.allCases, [false, true])
    fileprivate func gitIsMissing(_ call: Call, _ isPresent: Bool) async throws {
        board.write("home/a.md", "one")
        if isPresent { elsewhere.write("git", "not a program") }
        let before = filesOnDisk()
        let history = GitHistory(
            root: board.root, git: elsewhere.root.appending(path: "git"), environment: environment
        )
        await expectGitError { try await call.run(history, "Save") }
        #expect(filesOnDisk() == before)
    }

    @Test("T10-08 An error of one git command gives a GitError with its text, and adds no commit", arguments: [
        (Call.commitAll, "add"), (.commitAll, "diff"),
        (.record, "hash-object"), (.record, "update-index"), (.record, "write-tree"), (.record, "update-ref"),
    ])
    fileprivate func gitFails(_ call: Call, _ command: String) async throws {
        board.write("home/a.md", "one")
        try await history.commitAll("First")
        board.write("home/a.md", "two")
        let before = filesOnDisk()
        let broken = history(git: failing(command))
        let error = await #expect(throws: GitError.self) { try await call.run(broken, "Second") }
        guard case .failed(let message)? = error else { return }
        #expect(message.contains("fatal: no \(command)"))
        #expect(try messages() == ["First"])
        #expect(filesOnDisk() == before)

        try await call.run(history, "Second")
        #expect(try messages() == ["Second", "First"])
    }

    @Test("T10-08 A git program that stops before it reads a large text gives a GitError and does not stop the app")
    func gitStopsBeforeItReads() async throws {
        board.write("home/a.md", "one")
        try await history.commitAll("First")
        let broken = history(git: failing("hash-object"))
        await expectGitError {
            try await broken.record(String(repeating: "Text\n", count: 400_000), at: "home/a.md", message: "Keep")
        }
        #expect(try messages() == ["First"])
    }

    @Test("T10-09 A commit with more than 64 KB of output ends")
    func manyFiles() async throws {
        let name = String(repeating: "long-name-", count: 15)
        for number in 1...1000 { board.write("home/\(name)\(number).md", "\(number)") }
        try await history.commitAll("Many files")
        #expect(try messages() == ["Many files"])
        #expect(try files().count == 1000)
    }

    @Test("T10-09 More than 64 KB of messages from each git command and a large text do not block the app")
    func largeErrorOutput() async throws {
        board.write("home/a.md", "theirs")
        let history = history(git: "head -c 200000 /dev/zero | tr '\\0' x >&2")
        let text = String(repeating: "Mine\n", count: 100_000)
        try await history.commitAll("Save")
        try await history.record(text, at: "home/a.md", message: "Keep")
        #expect(try messages() == ["Keep", "Save"])
        let isExact = try content("home/a.md") == text
        #expect(isExact)
    }

    private func makeInnerRepository(hasCommit: Bool) throws {
        let folder = board.root.appending(path: "home")
        try git(folder, "init", "-q")
        guard hasCommit else { return }
        try git(folder, "add", "-A")
        try git(folder, "-c", "user.name=a", "-c", "user.email=a@a", "commit", "-qm", "Inner")
    }

    private func gitError(_ action: () async throws -> Void) async throws -> String? {
        do {
            try await action()
            return nil
        } catch GitError.failed(let message) {
            return message
        }
    }

    private func expectOtherProjectsAreCommitted(isKnownBefore: Bool, hasInnerCommit: Bool) async throws {
        board.write("home/a.md", "one")
        board.write("alpha/b.md", "one")
        board.write("work/c.md", "one")
        let history = history
        if isKnownBefore { try await history.commitAll("Before") }
        try makeInnerRepository(hasCommit: hasInnerCommit)
        board.write("home/a.md", "two")
        let before = board.items().filter { $0.key.hasPrefix("home") }

        for text in ["two", "three"] {
            board.write("alpha/b.md", text)
            board.write("work/c.md", text)
            let message = try await gitError { try await history.commitAll(text) }
            #expect(try messages().first == text)
            #expect(try content("alpha/b.md") == text)
            #expect(try content("work/c.md") == text)
            let isComplete = try files().contains("home/a.md") && content("home/a.md") == "two"
            #expect(message?.contains("home") == true || (!hasInnerCommit && isComplete && message == nil))
        }
        let head = try git(board.root, "rev-parse", "HEAD")
        _ = try await gitError { try await history.commitAll("Nothing changed") }
        #expect(try git(board.root, "rev-parse", "HEAD") == head)
        if isKnownBefore { #expect(try content("home/a.md", in: "HEAD~2") == "one") }
        #expect(board.items().filter { $0.key.hasPrefix("home") } == before)
    }

    @Test("T10-38 A Project folder that is a repository without a commit does not stop the history of the other Projects",
          arguments: [false, true])
    func innerRepositoryWithoutACommit(_ isKnownBefore: Bool) async throws {
        try await expectOtherProjectsAreCommitted(isKnownBefore: isKnownBefore, hasInnerCommit: false)
    }

    @Test("T10-39 A Project folder that is a repository with a commit gives an error with its name, and the other Projects are committed",
          arguments: [false, true])
    func innerRepositoryWithACommit(_ isKnownBefore: Bool) async throws {
        try await expectOtherProjectsAreCommitted(isKnownBefore: isKnownBefore, hasInnerCommit: true)
    }

    @Test("T10-40 A version of a Task in a Project folder that is a repository is in the history, or there is an error",
          arguments: [false, true], [false, true])
    func recordsInAnInnerRepository(_ hasInnerCommit: Bool, _ isKnownBefore: Bool) async throws {
        board.write("home/a.md", "theirs")
        board.write("work/c.md", "one")
        let history = history
        if isKnownBefore { try await history.commitAll("Before") }
        try makeInnerRepository(hasCommit: hasInnerCommit)
        _ = try await gitError { try await history.commitAll("Save") }
        let before = filesOnDisk()
        let error = try await gitError { try await history.record("mine", at: "home/a.md", message: "Keep") }

        if let error {
            #expect(!error.isEmpty)
            #expect(try !messages().contains("Keep"))
        } else {
            #expect(try messages().first == "Keep")
            #expect(try content("home/a.md") == "mine")
        }
        #expect(try content("work/c.md") == "one")
        #expect(filesOnDisk() == before)
    }

    @Test("T10-45 A repository inside the Attachments gives an error with its folder, and all other files are committed",
          arguments: [false, true], [false, true])
    func repositoryInTheAttachments(_ hasInnerCommit: Bool, _ isKnownBefore: Bool) async throws {
        let folder = "home/attachments/a/code"
        let others = ["home/a.md", "home/attachments/a/x.png", "home/attachments/b/y.png", "work/c.md"]
        for path in others + ["\(folder)/main.c"] { board.write(path, "one") }
        let history = history
        if isKnownBefore { try await history.commitAll("Before") }
        let inner = board.root.appending(path: folder)
        try git(inner, "init", "-q")
        if hasInnerCommit {
            try git(inner, "add", "-A")
            try git(inner, "-c", "user.name=a", "-c", "user.email=a@a", "commit", "-qm", "Inner")
        }
        for path in others { board.write(path, "two") }
        let before = filesOnDisk()

        let message = try await gitError { try await history.commitAll("Save") }
        #expect(message?.contains(folder) == true)
        #expect(try messages().first == "Save")
        #expect(try files().filter { !$0.hasPrefix(folder) } == Set(others))
        for path in others { #expect(try content(path) == "two") }

        try await history.record("mine", at: "home/a.md", message: "Keep")
        #expect(try content("home/a.md") == "mine")
        #expect(filesOnDisk() == before)
    }

    @Test("T10-41 A global ignore file does not keep files of the board out of the history",
          arguments: IgnorePlace.allCases)
    fileprivate func globalIgnoreFile(_ place: IgnorePlace) async throws {
        let rules = "*.md\nattachments/\n"
        var environment = environment
        switch place {
        case .excludesFile:
            elsewhere.write("rules", rules)
            let path = elsewhere.root.appending(path: "rules").path
            elsewhere.write(".gitconfig", "[core]\n\texcludesFile = \(path)\n")
        case .home:
            elsewhere.write(".config/git/ignore", rules)
        case .configHome:
            elsewhere.write("settings/git/ignore", rules)
            environment["XDG_CONFIG_HOME"] = elsewhere.root.appending(path: "settings").path
        }
        let paths = ["home/a.md", "home/attachments/a/x.png"]
        for path in paths { board.write(path, "one") }
        try git(board.root, "init", "-q")
        for path in paths { _ = try gitData(board.root, ["check-ignore", path], environment: environment) }

        try await GitHistory(root: board.root, environment: environment).commitAll("Save")
        #expect(try files() == Set(paths))
    }

    @Test("T10-42 A commit follows .gitignore in the Central Folder, and a version of an ignored file is still in the history")
    func ignoreFileOfTheBoard() async throws {
        board.write(".gitignore", "*.log\nprivate/\n")
        board.write("home/a.md", "one")
        board.write("home/a.log", "log")
        board.write("private/b.md", "theirs")
        let history = history
        try await history.commitAll("Save")
        #expect(try files() == [".gitignore", "home/a.md"])

        let before = filesOnDisk()
        try await history.record("mine", at: "private/b.md", message: "Keep")
        #expect(try messages() == ["Keep", "Save"])
        #expect(try content("private/b.md") == "mine")
        #expect(filesOnDisk() == before)
        try await history.commitAll("Next")
        let kept = try git(board.root, "log", "--format=%H", "--grep=^Keep$")
        #expect(try content("private/b.md", in: kept) == "mine")
    }

    @Test("T10-43 A version with the same text as the last commit makes no commit", arguments: [false, true])
    func recordsTheSameText(_ isChangedOnDisk: Bool) async throws {
        board.write("home/a.md", "one\n")
        board.write("home/b.md", "one\n")
        let history = history
        try await history.commitAll("Save")
        if isChangedOnDisk { board.write("home/a.md", "theirs\n") }
        try await history.record("one\n", at: "home/a.md", message: "Same as the commit")
        #expect(try messages() == ["Save"])
        try await history.record("mine\n", at: "home/a.md", message: "Keep")
        try await history.record("mine\n", at: "home/a.md", message: "Same as the version")
        #expect(try messages() == ["Keep", "Save"])
        #expect(try content("home/a.md") == "mine\n")
    }

    @Test("T10-44 A Central Folder that is not there gives an error, and git does not make the folder",
          arguments: Call.allCases, [false, true])
    fileprivate func centralFolderIsRemoved(_ call: Call, _ hasCommit: Bool) async throws {
        let history = history
        if hasCommit {
            board.write("home/a.md", "one")
            try await history.commitAll("Save")
        }
        try FileManager.default.removeItem(at: board.root)
        await expectGitError { try await call.run(history, "Next") }
        #expect(!FileManager.default.fileExists(atPath: board.root.path))
    }
}
