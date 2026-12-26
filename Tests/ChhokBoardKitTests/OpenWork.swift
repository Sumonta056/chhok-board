import Foundation
import Testing

enum OpenWork: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case merge, rebase, cherryPick = "cherry-pick", revert

    var testDescription: String { rawValue }

    var needsACleanFolder: Bool { self == .rebase }
    var abortRemovesNewChanges: Bool { self == .rebase }

    func start(in root: URL, _ path: String, _ text: (String) -> String) throws {
        let file = root.appending(path: path)
        func commit(_ word: String) throws {
            try Data(text(word).utf8).write(to: file, options: .atomic)
            try run(["commit", "-qam", word], in: root)
        }
        try commit("Base")
        if self == .revert {
            try commit("Middle")
            try commit("Ours")
            #expect(throws: GitCommandError.self) { try run(["revert", "--no-edit", "HEAD~1"], in: root) }
        } else {
            try run(["checkout", "-q", "-b", "other"], in: root)
            try commit("Other")
            try run(["checkout", "-q", "-"], in: root)
            try commit("Ours")
            #expect(throws: GitCommandError.self) { try run([rawValue, "other"], in: root) }
        }
        let shown = try String(contentsOf: file, encoding: .utf8)
        try #require(shown.contains("<<<<<<<"))
    }

    func abort(in root: URL) throws { try run([rawValue, "--abort"], in: root) }

    func finish(in root: URL) throws { try run([rawValue, "--continue"], in: root) }

    private func run(_ arguments: [String], in root: URL) throws {
        _ = try gitData(root, arguments, environment: [
            "PATH": "/usr/bin:/bin", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1", "GIT_EDITOR": "true",
            "GIT_AUTHOR_NAME": "a", "GIT_AUTHOR_EMAIL": "a@a", "GIT_COMMITTER_NAME": "a", "GIT_COMMITTER_EMAIL": "a@a",
        ])
    }
}
