import Foundation

extension BoardDisk {
    func writeGuide(keepingOldIn history: GitHistory? = nil) async throws {
        var problem: GuideError?
        for (name, text) in [("AGENTS.md", AgentGuide.text), ("CLAUDE.md", "@AGENTS.md\n")] {
            do {
                let file = root.appending(component: name)
                let old = try SafeFile.read(file)
                let new = Data(text.utf8)
                guard old != new else { continue }
                if let old { try await history?.record(old, at: name, message: "Keep the old \(name)") }
                try SafeFile.replace(file, old, with: new)
            } catch let error as GitError {
                problem = problem ?? GuideError(file: name, reason: String(error.localizedDescription.usefulLine.prefix(200)))
            } catch {
                problem = problem ?? GuideError(file: name, reason: error.localizedDescription)
            }
        }
        if let problem { throw problem }
    }
}

private struct GuideError: LocalizedError {
    let file: String
    let reason: String

    var errorDescription: String? {
        "Agents do not get the current guide, because the app cannot write \(file) in the Central Folder. \(reason)"
    }
}
