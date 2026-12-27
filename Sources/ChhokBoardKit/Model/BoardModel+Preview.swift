extension BoardModel {
    public func toggleTaskItem(line: Int, text: String, done: Bool? = nil, for key: TaskKey) {
        edit(key) { task in
            if let ticked = MarkdownParser.toggling(line: line, expecting: text, done: done, in: task.description) {
                task.description = ticked
            }
        }
    }
}
