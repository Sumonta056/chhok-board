extension BoardModel {
    public func toggleTaskItem(line: Int, text: String, for key: TaskKey) {
        edit(key) { task in
            if let ticked = MarkdownParser.toggling(line: line, expecting: text, in: task.description) { task.description = ticked }
        }
    }
}
