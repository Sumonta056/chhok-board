import Foundation

extension BoardDisk {
    func writeGuide() throws {
        var problem: GuideError?
        for (name, text) in [("AGENTS.md", AgentGuide.text), ("CLAUDE.md", "@AGENTS.md\n")] {
            do {
                let file = root.appending(component: name)
                let old = try SafeFile.read(file)
                let new = Data(text.utf8)
                if old != new { try SafeFile.replace(file, old, with: new) }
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
