import ChhokBoardKit
import Foundation

final class FakeGit: Sendable {
    private static let script = """
    #!/bin/sh
    folder="${0%/*}"
    command=other
    for word in "$@"; do
      case "$word" in
        init|add|diff|commit|hash-object|update-ref) command="$word"; break ;;
      esac
    done
    echo "$command" >> "$folder/calls"
    if [ -e "$folder/fail" ] || [ -e "$folder/fail-$command" ]; then
      cat "$folder/message" >&2
      exit 128
    fi
    if rm "$folder/once-$command" 2>/dev/null; then
      cat "$folder/message" >&2
      exit 128
    fi
    if [ -e "$folder/hold-$command" ]; then
      touch "$folder/held-$command"
      rounds=0
      while [ -e "$folder/hold-$command" ] && [ $rounds -lt 600 ]; do sleep 0.05; rounds=$((rounds + 1)); done
    fi
    exec /usr/bin/git "$@"

    """

    private let folder = TemporaryBoard()

    init() {
        folder.write("git", Self.script)
        folder.setPermissions(0o755, of: "git")
        folder.write("calls", "")
        folder.write("message", "fatal: no git today")
    }

    var calls: [String] { folder.read("calls").split(separator: "\n").map(String.init) }

    func history(of board: TemporaryBoard) -> GitHistory {
        GitHistory(
            root: board.root, git: folder.root.appending(path: "git"),
            environment: ["PATH": "/usr/bin:/bin", "HOME": folder.root.path]
        )
    }

    func fail(_ command: String? = nil, with message: String = "fatal: no git today") {
        folder.write("message", message)
        folder.write(command.map { "fail-\($0)" } ?? "fail", "")
    }

    func failOnce(_ command: String, with message: String) {
        folder.write("message", message)
        folder.write("once-\(command)", "")
    }

    func hasFailedOnce(_ command: String) -> Bool { !folder.names(in: "").contains("once-\(command)") }

    func work() throws {
        for name in folder.names(in: "") where name.hasPrefix("fail") { try remove(name) }
    }

    func hold(_ command: String) { folder.write("hold-\(command)", "") }

    func isHeld(at command: String) -> Bool { folder.names(in: "").contains("held-\(command)") }

    func release(_ command: String) throws { try remove("hold-\(command)") }

    private func remove(_ name: String) throws {
        try FileManager.default.removeItem(at: folder.root.appending(path: name))
    }
}
