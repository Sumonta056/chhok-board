extension BoardModel {
    public func setChecklist(_ items: [ChecklistItem], for key: TaskKey) {
        edit(key) { $0.checklist = items.cleaned }
    }
}
