import Foundation

extension BoardModel {
    public func reload() async {
        needsReload = true
        if runningReload == nil {
            runningReload = Task { await reloadUntilCurrent() }
        }
        await runningReload?.value
    }

    func watchFolder() async {
        let isReady = (try? await disk.prepareRoot()) != nil
        guard isReady || watch == nil else { return }
        watch?.cancel()
        watchedPath = FolderWatcher.realPath(of: disk.root)
        let changes = changes(disk.root)
        watch = Task { [weak self] in
            for await _ in changes { await self?.reload() }
        }
    }

    func closeRemovedTask() {
        openTask = nil
        notice = Notice(id: UUID(), text: "The file of this task was removed", undo: nil)
    }

    func keepOpenWork(in snapshot: inout BoardSnapshot) {
        if case .project(let id) = page, let project = project(id), !snapshot.projects.contains(where: { $0.id == id }),
           isBroken(id) || drafts.keys.contains(where: { $0.project == id }) {
            snapshot.projects.append(project)
            snapshot.projects.sortInFinderOrder()
            if isBroken(id) {
                for key in tasks.keys where key.project == id { keep(key, in: &snapshot) }
            }
        }
        if let openTask, isBroken(openTask) { keep(openTask, in: &snapshot) }
    }

    func saveRepairedTasks(in snapshot: BoardSnapshot) {
        for (key, draft) in skippedDrafts where !isBroken(key) {
            skippedDrafts[key] = nil
            guard drafts[key] == nil, let task = snapshot.tasks[key], let project = project(key.project),
                  let repaired = draft.applied(to: task, in: project.statuses.map(\.name)) else { continue }
            drafts[key] = repaired
            startSaveTimer()
        }
    }

    func rememberBrokenTasks(missingFrom shown: [TaskKey: BoardTask]) {
        brokenTasks = brokenTasks.merging(tasks) { _, last in last }
            .filter { shown[$0.key] == nil && isBroken($0.key) }
    }

    private func keep(_ key: TaskKey, in snapshot: inout BoardSnapshot) {
        snapshot.tasks[key] = tasks[key]
        snapshot.attachments[key] = attachments[key]
    }

    private func reloadUntilCurrent() async {
        while needsReload {
            needsReload = false
            if watch != nil, loadError != nil || isRootMoved { await watchFolder() }
            if await load() {
                leaveRemovedFiles()
                if watch != nil, isRootMoved { needsReload = true }
            }
        }
        runningReload = nil
    }

    private var isRootMoved: Bool {
        FolderWatcher.realPath(of: disk.root) != watchedPath
    }

    private func leaveRemovedFiles() {
        if let openTask, isRemoved(openTask) { closeRemovedTask() }
        guard case .project(let id) = page, isRemoved(id) else { return }
        if openTask?.project == id { closeRemovedTask() }
        page = firstPage
    }

    private func isRemoved(_ key: TaskKey) -> Bool {
        tasks[key] == nil && !isBroken(key)
    }

    private func isRemoved(_ project: String) -> Bool {
        self.project(project) == nil && !isBroken(project)
    }

    private func isBroken(_ key: TaskKey) -> Bool {
        hasProblem(at: "\(key.project)/\(key.id).md") || isBroken(key.project)
    }

    private func isBroken(_ project: String) -> Bool {
        hasProblem(at: project) || hasProblem(at: "\(project)/project.md")
    }

    private func hasProblem(at path: String) -> Bool {
        problems.contains { $0.path.lowercased() == path.lowercased() }
    }
}
