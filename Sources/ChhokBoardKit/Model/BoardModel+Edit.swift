struct TaskDraft {
    var base: BoardTask
    var mine: BoardTask
    var oldStatuses: Set<String> = []

    mutating func replaceStatus(_ old: String, with new: String, isFileChanged: Bool) {
        let isMoved = mine.status != base.status
        if base.status == old, isFileChanged || !isMoved || mine.status != new {
            base.status = new
            if !isFileChanged { oldStatuses.insert(old) }
        }
        if mine.status == old { mine.status = new }
    }
}

extension BoardModel {
    public var hasUnsavedEdits: Bool { !drafts.isEmpty }

    public var saveError: String? {
        saveError(of: Array(saveErrors.keys))
    }

    public func saveError(ofTasksLeaving status: String, in project: String) -> String? {
        saveError(of: drafts.filter { $0.key.project == project && $0.value.base.status == status }.map(\.key))
    }

    private func saveError(of keys: [TaskKey]) -> String? {
        let errors = saveErrors.filter { keys.contains($0.key) }
        guard !errors.isEmpty else { return nil }
        return errors
            .map { key, message in "“\(tasks[key]?.title ?? key.id)”: \(message)" }
            .sorted()
            .joined(separator: "\n")
    }

    public func edit(_ key: TaskKey, _ change: (inout BoardTask) -> Void) {
        guard let old = tasks[key] else { return }
        var task = old
        change(&task)
        guard task != old else { return }
        drafts[key, default: TaskDraft(base: old, mine: old)].mine = task
        tasks[key] = task
        startSaveTimer()
    }

    public func setTitle(_ text: String, for key: TaskKey, first: String? = nil) {
        let typed = text.singleLine
        let title = typed.isEmpty ? first ?? "" : typed
        guard !title.singleLine.isEmpty else { return }
        edit(key) { $0.title = title }
    }

    public func setDescription(_ text: String, for key: TaskKey) {
        let description = String(text.map { $0 == "\r\n" || $0 == "\r" ? "\n" : $0 })
        edit(key) { $0.description = description }
    }

    public func setTags(_ text: String, for key: TaskKey) {
        var seen: Set<String> = []
        let tags = text.split(separator: ",")
            .map { String($0).singleLine }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        edit(key) { $0.tags = tags }
    }

    public func setDue(_ day: Day?, for key: TaskKey) {
        edit(key) { task in
            task.due = day.map { Due(day: $0, remind: task.due?.remind ?? .morning) }
        }
    }

    public func setRemind(_ time: ClockTime, for key: TaskKey) {
        edit(key) { $0.due?.remind = time }
    }

    public func setStatus(_ name: String, for key: TaskKey) {
        guard let task = tasks[key], task.status != name, project(key.project)?.status(named: name) != nil else { return }
        let column = cards(in: name, of: key.project)
        var orders = BoardOrder.place(key.id, before: nil, in: column.filter { $0.id == key.id || $0.status == name })
        var order = orders.removeValue(forKey: key.id) ?? task.order
        let unknown = column.filter { $0.id != key.id && $0.status != name }
        if let place = order, let last = unknown.compactMap(\.order).max(), place <= last {
            let next = max(last + 1000, last.nextUp)
            order = next.isFinite ? next : nil
        }
        edit(key) {
            $0.status = name
            $0.order = order
        }
        for (id, order) in orders {
            edit(TaskKey(project: key.project, id: id)) { $0.order = order }
        }
    }

    public func flush() async {
        let previous = lastFlush
        let flush = Task {
            await previous?.value
            await saveDrafts()
        }
        lastFlush = flush
        await flush.value
    }

    private func startSaveTimer() {
        guard saveTimer == nil else { return }
        saveTimer = Task { [weak self, saveDelay] in
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    private func stopSaveTimer() {
        saveTimer?.cancel()
        saveTimer = nil
    }

    func saveDrafts() async {
        stopSaveTimer()
        var failed: Set<TaskKey> = []
        while let key = drafts.keys.first(where: { !failed.contains($0) }) {
            if await !save(key) { failed.insert(key) }
        }
        if drafts.isEmpty { stopSaveTimer() }
        updateTagFilter()
    }

    private func save(_ key: TaskKey) async -> Bool {
        guard let sent = drafts[key] else { return true }
        do {
            let outcome = try await disk.save(
                sent.mine, base: sent.base, oldStatuses: sent.oldStatuses, in: key.project
            )
            saveCount += 1
            saveErrors[key] = nil
            finish(sent, with: outcome, for: key)
            return true
        } catch {
            saveErrors[key] = error.localizedDescription
            return false
        }
    }

    private func finish(_ sent: TaskDraft, with outcome: SaveOutcome, for key: TaskKey) {
        if let draft = drafts[key], draft.mine != sent.mine {
            let next = draft.rebased(after: sent.mine, outcome: outcome)
            drafts[key] = next
            tasks[key] = next.mine
        } else {
            drafts[key] = nil
            tasks[key] = outcome.isRemoved ? nil : outcome.task
            if let conflict = outcome.conflict {
                conflicts[key] = conflicts[key].map(conflict.adding) ?? conflict
            }
        }
    }
}

private extension TaskDraft {
    func rebased(after sent: BoardTask, outcome: SaveOutcome) -> TaskDraft {
        let saved = outcome.task
        let clean = sent.cleaned
        var next = TaskDraft(base: saved, mine: saved)
        for field in TaskField.allCases {
            let isTyped = !TaskMerge.same(field, mine, sent)
            guard isTyped || outcome.conflict?.fields.contains(field) == true else { continue }
            TaskMerge.copy(field, from: mine, to: &next.mine)
            if !TaskMerge.same(field, clean, saved) { TaskMerge.copy(field, from: base, to: &next.base) }
        }
        return next
    }
}

private extension BoardTask {
    var cleaned: BoardTask {
        let text = try? TaskFile.encode(self, over: nil)
        return text.flatMap { try? TaskFile.decode($0, id: id, defaultStatus: status) } ?? self
    }
}

private extension TaskConflict {
    func adding(_ earlier: TaskConflict) -> TaskConflict {
        let old = earlier.fields.filter { !fields.contains($0) }
        var all = mine
        for field in old { TaskMerge.copy(field, from: earlier.mine, to: &all) }
        return TaskConflict(
            key: key, mine: all, theirs: theirs,
            fields: TaskField.allCases.filter { fields.contains($0) || old.contains($0) },
            mineText: (try? TaskFile.encode(all, over: mineText)) ?? mineText
        )
    }
}
