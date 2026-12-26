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

    @Test("T10-66 Temporary files of a save do not go into the history, and files with a similar name do",
          arguments: [false, true])
    func temporaryFilesOfASave(hasInnerRepository: Bool) async throws {
        let kept = ["home/t2.md", "home/attachments/t1/notes.sb-draft.txt", "home/attachments/t1/t2.md.sb-old", "sb-list.md"]
        let temporary = ["home/t2.md", "home/project.md", "home/attachments/t1/a photo.png", "list.md"].map { "\($0).sb-86c8b704-00cW0F" }
        for path in kept + temporary { board.write(path, "one") }
        if hasInnerRepository {
            board.write("home/attachments/t1/repo/a.txt", "one")
            try git(board.root.appending(path: "home/attachments/t1/repo"), "init", "-q")
        }
        let before = filesOnDisk()
        let error = try await gitError { try await history.commitAll("Save") }
        #expect(error?.contains("home/attachments/t1/repo") == (hasInnerRepository ? true : nil))
        #expect(try files() == Set(kept))
        #expect(filesOnDisk() == before)

        for path in temporary { try FileManager.default.removeItem(at: board.root.appending(path: path)) }
        _ = try await gitError { try await history.commitAll("Nothing changed") }
        #expect(try messages() == ["Save"])
    }

    @Test("T10-66 A folder with only a temporary file of a save makes no commit and no error")
    func onlyATemporaryFile() async throws {
        board.write("home/t2.md.sb-86c8b704-00cW0F", "one")
        try await history.commitAll("Save")
        #expect(throws: GitCommandError.self) { try git(board.root, "rev-parse", "--verify", "--quiet", "HEAD") }
        board.write("home/t2.md", "one")
        try await history.commitAll("First")
        #expect(try files() == ["home/t2.md"])
    }

    private func gitFolder() -> [String: Data] {
        board.items().filter { $0.key.hasPrefix(".git/") && $0.key != ".git/index" }.compactMapValues(\.content)
    }

    @Test("T10-69 A repository that git did not finish is repaired, and the history works", arguments: [
        [], ["objects/", "refs/"], ["objects/", "info/exclude"], ["HEAD"], ["objects/", "HEAD"],
    ], Call.allCases)
    fileprivate func unfinishedRepository(_ parts: [String], _ first: Call) async throws {
        board.write("home/a.md", "one")
        board.makeFolder(".git")
        for part in parts {
            if part.hasSuffix("/") {
                board.makeFolder(".git/\(part)")
            } else {
                board.write(".git/\(part)", part == "HEAD" ? "ref: refs/heads/main\n" : "")
            }
        }
        try await first.run(history, "First")
        board.write("home/a.md", "two")
        try await history.commitAll("Second")
        #expect(try messages() == ["Second", "First"])
        #expect(try content("home/a.md") == "two")
        #expect(try content("home/a.md", in: "HEAD~1") == (first == .record ? "mine" : "one"))
        #expect(board.read("home/a.md") == "two")
    }

    @Test("T10-69 The next commit works after the first git init stopped halfway")
    func initStopsHalfway() async throws {
        board.write("home/a.md", "one")
        let broken = history(git: "for a in \"$@\"; do if [ \"$a\" = init ]; then mkdir -p \"$2/.git/objects\"; echo \"fatal: No space left on device\" >&2; exit 128; fi; done")
        await expectGitError { try await broken.commitAll("First") }
        try #require(board.names(in: ".git") == ["objects"])
        let sameApp = history
        try await sameApp.commitAll("Second")
        #expect(try messages() == ["Second"])
        #expect(try files() == ["home/a.md"])
    }

    @Test("T10-69 The repair does not change a repository of the person", arguments: [false, true])
    func repositoryOfThePerson(isDamaged: Bool) async throws {
        board.write("home/a.md", "one")
        try git(board.root, "init", "-q", "-b", "mine")
        for name in ["description", "hooks", "info"] { try FileManager.default.removeItem(at: board.root.appending(path: ".git/\(name)")) }
        try await history.commitAll("First")
        if isDamaged { try FileManager.default.removeItem(at: board.root.appending(path: ".git/HEAD")) }
        let before = gitFolder()
        if isDamaged {
            board.write("home/a.md", "two")
            for call in Call.allCases { await expectGitError { try await call.run(history, "Second") } }
        } else {
            try await history.commitAll("Nothing changed")
        }
        #expect(gitFolder() == before)
    }

    @Test("T10-69 The history works in a linked worktree, and a link to a missing repository gives an error")
    func linkedWorktree() async throws {
        board.write("home/a.md", "one")
        try await history.commitAll("First")
        let place = elsewhere.root.appending(path: "linked")
        try git(board.root, "worktree", "add", "-q", place.path, "-b", "linked")
        let link = try Data(contentsOf: place.appending(path: ".git"))
        let linked = GitHistory(root: place, environment: environment)
        try Data("two".utf8).write(to: place.appending(path: "home/a.md"))
        try await linked.commitAll("Second")
        try await linked.record("mine", at: "home/a.md", message: "Keep")
        #expect(try git(place, "log", "--format=%s") == "Keep\nSecond\nFirst")
        #expect(try messages() == ["First"])

        try FileManager.default.removeItem(at: board.root.appending(path: ".git"))
        await expectGitError { try await linked.commitAll("Third") }
        #expect(try Data(contentsOf: place.appending(path: ".git")) == link)
        #expect(board.names(in: "") == ["home"])
    }

    @Test("T10-70 A file that cannot be read gives an error with its name, and all other changes are committed",
          arguments: ["home/attachments/t1/a photo [1] ছবি.png", "home/t2.md"], [false, true])
    func unreadableFile(_ path: String, isKnownBefore: Bool) async throws {
        for name in ["home/a.md", "home/b.md"] { board.write(name, "one") }
        if isKnownBefore { board.write(path, "one") }
        try await history.commitAll("First")
        board.write(path, "two")
        board.write("home/a.md", "two")
        board.write("home/z.md", "new")
        try FileManager.default.removeItem(at: board.root.appending(path: "home/b.md"))
        board.setPermissions(0, of: path)

        let error = try await gitError { try await history.commitAll("Second") }
        #expect(error?.contains(path) == true, "The error does not name the file")
        #expect(try messages() == ["Second", "First"])
        #expect(try content("home/a.md") == "two")
        #expect(try files() == Set(["home/a.md", "home/z.md"] + (isKnownBefore ? [path] : [])))
        if isKnownBefore { #expect(try content(path) == "one") }

        board.setPermissions(0o644, of: path)
        try await history.commitAll("Third")
        #expect(try content(path) == "two")
    }

    @Test("T10-70 The error names all files that cannot be read, and a file that .gitignore leaves out gives no error")
    func manyUnreadableFiles() async throws {
        board.write(".gitignore", "*.tmp\n")
        let paths = ["home/t1.md", "home/t2.md", "home/x.tmp"]
        for path in paths + ["home/a.md"] { board.write(path, "one") }
        for path in paths { board.setPermissions(0, of: path) }
        let error = try #require(try await gitError { try await history.commitAll("First") })
        #expect(error.contains(paths[0]) && error.contains(paths[1]) && !error.contains(paths[2]))
        #expect(try files() == [".gitignore", "home/a.md"])
        for path in paths[..<2] { board.setPermissions(0o644, of: path) }
        try await history.commitAll("Second")
        #expect(try files() == [".gitignore", "home/a.md", "home/t1.md", "home/t2.md"])
    }

    private func allTexts(of path: String) throws -> String {
        try git(board.root, "log", "--all", "-p", "--format=", "--", path)
    }

    private func start(_ work: OpenWork) async throws -> String {
        for name in ["a", "b", "c"] { board.write("home/\(name).md", "one") }
        try await history.commitAll("First")
        try work.start(in: board.root, "home/a.md") { "\($0)\n" }
        return try git(board.root, "rev-parse", "HEAD")
    }

    @Test("T10-71 The app does not commit during a merge of the person, the person can stop it, and the next commit has all changes",
          arguments: OpenWork.allCases)
    func stoppedWork(_ work: OpenWork) async throws {
        let head = try await start(work)
        let index = try git(board.root, "ls-files", "--stage")
        board.write("home/c.md", "two")
        let error = try #require(try await gitError { try await history.commitAll("Update") }, "There is no error")
        #expect(error.localizedCaseInsensitiveContains(work.rawValue), "The error does not name the \(work)")
        #expect(try git(board.root, "rev-parse", "HEAD") == head)
        #expect(try git(board.root, "ls-files", "--stage") == index)

        try work.abort(in: board.root)
        #expect(board.read("home/a.md") == "Ours\n")
        #expect(board.read("home/c.md") == (work.abortRemovesNewChanges ? "one" : "two"))
        #expect(try allTexts(of: "home/c.md").contains("+two"), "The new text is lost")
        #expect(try git(board.root, "rev-parse", "HEAD") == (work == .rebase ? git(board.root, "rev-parse", "ORIG_HEAD") : head))
        board.write("home/b.md", "three")
        try await history.commitAll("Update")
        #expect(try messages() == ["Update"] + (work == .revert ? ["Ours", "Middle"] : ["Ours"]) + ["Base", "First"])
        for name in ["a", "b", "c"] { #expect(try content("home/\(name).md") == board.read("home/\(name).md")) }
    }

    @Test("T10-71 The next commit after the end of the merge has all changes", arguments: OpenWork.allCases)
    func finishedWork(_ work: OpenWork) async throws {
        _ = try await start(work)
        board.write("home/c.md", "two")
        await expectGitError { try await history.commitAll("Update") }
        board.write("home/a.md", "Solved\n")
        try git(board.root, "add", "home/a.md")
        await expectGitError { try await history.commitAll("Update") }
        #expect(try allTexts(of: "home/c.md").contains("+two"), "The new text is lost")
        if work.needsACleanFolder { board.write("home/c.md", "one") }
        try work.finish(in: board.root)
        board.write("home/b.md", "three")
        try await history.commitAll("Update")
        #expect(try messages().first == "Update")
        #expect(try content("home/a.md") == "Solved\n")
        for name in ["b", "c"] { #expect(try content("home/\(name).md") == board.read("home/\(name).md")) }
        if work == .merge { #expect(try git(board.root, "log", "--merges", "--format=%H").isEmpty == false) }
    }

    @Test("T10-71 A version of the person during a merge is kept, and the merge can still be stopped",
          arguments: OpenWork.allCases, ["home/a.md", "home/b.md"])
    func versionDuringTheWork(_ work: OpenWork, _ path: String) async throws {
        _ = try await start(work)
        board.write("home/b.md", "theirs")
        let index = try git(board.root, "ls-files", "--stage"), before = filesOnDisk()
        await expectGitError { try await history.commitAll("Update") }
        for number in 1...2 { try await history.record("mine \(number)", at: path, message: "Keep \(number)") }
        func expectKept() throws {
            let all = try allTexts(of: path)
            for number in 1...2 { #expect(all.contains("+mine \(number)"), "The version \(number) is lost") }
            #expect(try allTexts(of: "home/b.md").contains("+theirs"), "The text of the Agent is lost")
        }
        try expectKept()
        #expect(try git(board.root, "ls-files", "--stage") == index)
        #expect(filesOnDisk() == before)

        #expect(throws: Never.self, "The person cannot stop the \(work)") { try work.abort(in: board.root) }
        try expectKept()
        #expect(board.read("home/a.md") == "Ours\n", "The end of the \(work) writes a different text")
        #expect(board.read("home/b.md") == (work.abortRemovesNewChanges ? "one" : "theirs"))
        try await history.commitAll("Update")
        try expectKept()
        for name in ["a", "b"] { #expect(try content("home/\(name).md") == board.read("home/\(name).md")) }
    }

    @Test("T10-74 During a merge the whole board is in the kept history, and HEAD, the index and the files do not change",
          arguments: OpenWork.allCases)
    func wholeBoardIsKept(_ work: OpenWork) async throws {
        board.write(".gitignore", "*.tmp\n")
        let head = try await start(work)
        board.write("home/new.md", "new")
        board.write("home/b.md", "two")
        board.write("home/x.tmp", "ignored")
        board.write("home/b.md.sb-86c8b704-00cW0F", "temporary")
        board.write("home/locked.md", "locked")
        try FileManager.default.removeItem(at: board.root.appending(path: "home/c.md"))
        let index = try git(board.root, "ls-files", "--stage"), before = filesOnDisk()
        let kept = "refs/chhok-board/kept"

        board.setPermissions(0, of: "home/locked.md")
        await expectGitError { try await history.commitAll("Update") }
        board.setPermissions(0o644, of: "home/locked.md")
        let names = [".gitignore", "home/a.md", "home/b.md", "home/new.md"]
        #expect(try files(in: kept) == Set(names))
        for name in names { #expect(try content(name, in: kept) == board.read(name)) }
        #expect(try git(board.root, "rev-parse", "HEAD") == head)
        #expect(try git(board.root, "ls-files", "--stage") == index)
        #expect(filesOnDisk() == before)

        try FileManager.default.removeItem(at: board.root.appending(path: "home/locked.md"))
        let count = try git(board.root, "rev-list", "--all", "--count")
        await expectGitError { try await history.commitAll("Update") }
        #expect(try git(board.root, "rev-list", "--all", "--count") == count, "The same board is kept two times")
    }

    @Test("T10-74 The texts of a first merge stay in the history after a second merge")
    func twoMerges() async throws {
        for name in ["a", "b"] { board.write("home/\(name).md", "one") }
        try await history.commitAll("First")
        for number in 1...2 {
            try OpenWork.merge.start(in: board.root, "home/a.md") { "\($0) \(number)\n" }
            board.write("home/b.md", "agent \(number)")
            await expectGitError { try await history.commitAll("Update") }
            try await history.record("mine \(number)", at: "home/b.md", message: "Keep")
            board.write("home/b.md", "last \(number)")
            await expectGitError { try await history.commitAll("Update") }
            try OpenWork.merge.abort(in: board.root)
            try git(board.root, "branch", "-D", "other")
            try await history.commitAll("After \(number)")
        }
        let all = try allTexts(of: "home/b.md")
        for number in 1...2 {
            for word in ["agent", "mine", "last"] { #expect(all.contains("+\(word) \(number)"), "“\(word) \(number)” is lost") }
        }
        #expect(try content("home/b.md") == "last 2")
        #expect(try messages() == ["After 2", "Ours", "Base", "After 1", "Ours", "Base", "First"])
    }

    @Test("T10-79 The app does not commit while a cherry-pick or a revert of two commits waits between the commits",
          arguments: ["cherry-pick", "revert"])
    func waitsBetweenTwoCommits(_ command: String) async throws {
        for name in ["a", "b", "c"] { board.write("home/\(name).md", "one\n") }
        try await history.commitAll("First")
        if command == "cherry-pick" { try git(board.root, "checkout", "-q", "-b", "other") }
        board.write("home/b.md", "two\n")
        try await history.commitAll("B")
        board.write("home/a.md", "two\n")
        try await history.commitAll("A")
        if command == "cherry-pick" { try git(board.root, "checkout", "-q", "-") }
        board.write("home/a.md", "three\n")
        try await history.commitAll("Ours")
        let commits = command == "cherry-pick" ? ["other", "other~1"] : ["HEAD~1", "HEAD~2"]
        let person = ["-c", "user.name=a", "-c", "user.email=a@a"]
        #expect(throws: GitCommandError.self) { try gitData(board.root, person + [command] + (command == "revert" ? ["--no-edit"] : []) + commits) }
        board.write("home/a.md", "solved\n")
        _ = try gitData(board.root, person + ["commit", "-qam", "Solved"])
        let state = board.names(in: ".git")
        try #require(state.contains("sequencer") && !state.contains("CHERRY_PICK_HEAD") && !state.contains("REVERT_HEAD"))

        let head = try git(board.root, "rev-parse", "HEAD")
        board.write("home/c.md", "new\n")
        let error = try #require(try await gitError { try await history.commitAll("Update") }, "The app commits between the two commits")
        #expect(error.contains(command))
        #expect(try git(board.root, "rev-parse", "HEAD") == head)
        _ = try gitData(board.root, person + [command, "--continue"])
        try await history.commitAll("Update")
        #expect(try messages().first == "Update")
        #expect(try content("home/c.md") == "new\n")
        #expect(try content("home/b.md") == (command == "revert" ? "one\n" : "two\n"))
    }

    @Test("T10-79 A repository with an empty HEAD after a full disk is repaired, and a repository with commits is not changed",
          arguments: [[], ["objects/", "refs/"], ["objects/", "refs/", "config"]], [false, true])
    func emptyHead(_ parts: [String], hasCommits: Bool) async throws {
        board.write("home/a.md", "one")
        if hasCommits {
            try await history.commitAll("Before")
        } else {
            board.makeFolder(".git")
            for part in parts { if part.hasSuffix("/") { board.makeFolder(".git/\(part)") } else { board.write(".git/\(part)", "") } }
        }
        board.write(".git/HEAD", "")
        let before = gitFolder()
        guard !hasCommits else {
            await expectGitError { try await history.commitAll("First") }
            #expect(gitFolder() == before)
            return
        }
        try await history.commitAll("First")
        try await history.record("mine", at: "home/a.md", message: "Keep")
        #expect(try messages() == ["Keep", "First"])
    }

    @Test("T10-71 The app does not commit during a merge in a linked worktree")
    func mergeInALinkedWorktree() async throws {
        board.write("home/a.md", "one")
        try await history.commitAll("First")
        let place = elsewhere.root.appending(path: "linked")
        try git(board.root, "worktree", "add", "-q", place.path, "-b", "linked")
        try OpenWork.merge.start(in: place, "home/a.md") { "\($0)\n" }
        let linked = GitHistory(root: place, environment: environment)
        await expectGitError { try await linked.commitAll("Update") }
        #expect(try git(place, "log", "-1", "--format=%s") == "Ours")
        try OpenWork.merge.abort(in: place)
        board.write("home/a.md", "two")
        try await history.commitAll("Second")
        #expect(try messages() == ["Second", "First"])
    }

    @Test("T10-73 A repository that .gitignore leaves out gives no error, and all other files are committed",
          arguments: [(".gitignore", "repo/\n"), (".gitignore", "/home/attachments/\n"), ("home/attachments/t1/.gitignore", "*\n")])
    func ignoredRepository(_ file: String, _ rule: String) async throws {
        board.write(file, rule)
        let folder = "home/attachments/t1/repo"
        board.write("\(folder)/x.txt", "one")
        try git(board.root.appending(path: folder), "init", "-q")
        board.write("home/a.md", "one")
        try await history.commitAll("First")
        board.write("home/a.md", "two")
        try await history.commitAll("Second")
        #expect(try messages() == ["Second", "First"])
        #expect(try content("home/a.md") == "two")
        #expect(try files().allSatisfy { !$0.hasPrefix(folder) })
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
