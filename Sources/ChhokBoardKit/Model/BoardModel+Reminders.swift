extension BoardModel {
    public var canPlanReminders: Bool { isStarted && loadError == nil }

    public func openReminder(_ id: String) {
        clickedReminder = Reminder.key(of: id)
        openClickedReminder()
    }

    public func keepsTypedText(leaving project: String) -> Bool {
        guard projectLeftByReminder == project else { return false }
        projectLeftByReminder = nil
        return true
    }

    func openClickedReminder() {
        guard canPlanReminders, let key = clickedReminder else { return }
        clickedReminder = nil
        guard tasks[key] != nil else {
            let reason = isBroken(key) ? "cannot be read" : "was removed"
            notice = Notice(text: "The task of this reminder \(reason)", task: key)
            return
        }
        if page != .project(key.project) {
            if case .project(let id) = page { projectLeftByReminder = id }
            page = .project(key.project)
        }
        openTask = key
    }
}
