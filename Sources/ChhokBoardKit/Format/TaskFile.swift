import Foundation

public enum TaskFile {
    public static func decode(_ text: String, id: String, defaultStatus: String) throws(FormatError) -> BoardTask {
        try decode(FrontMatter(text: text), id: id, defaultStatus: defaultStatus)
    }

    static func hasStatus(_ text: String) throws(FormatError) -> Bool {
        try FrontMatter(text: text).text("status") != nil
    }

    public static func encode(_ task: BoardTask, over text: String?) throws(FormatError) -> String {
        guard let text else { return newFile(task) }
        var header = try FrontMatter(text: text)
        let old = try decode(header, id: task.id, defaultStatus: task.status)

        if let id = header["id"], id != .scalar(""), id != .scalar(task.id) { header.set("id", to: .scalar(task.id)) }
        if task.title != old.title { header.set("title", to: .scalar(task.title)) }
        if try header.text("status") != task.status { header.set("status", to: .scalar(task.status)) }
        if task.priority != old.priority { header.set("priority", to: priority(task)) }
        if task.tags != old.tags { header.set("tags", to: tags(task)) }
        if let due = task.due {
            let hasUnusedReminder = old.due == nil && header["remind"] != nil
            if due.day != old.due?.day { header.set("due", to: .scalar(due.day.text)) }
            if hasUnusedReminder || due.remind != old.due?.remind ?? .morning {
                header.set("remind", to: .scalar(due.remind.text))
            }
        } else if old.due != nil {
            header.set("due", to: nil)
            header.set("remind", to: nil)
        }
        if task.order != old.order { header.set("order", to: order(task)) }
        if task.checklist != old.checklist { header.set("checklist", to: checklist(task)) }
        if task.description != old.description { header.body = task.description }
        return header.text
    }

    private static func newFile(_ task: BoardTask) -> String {
        var header = FrontMatter()
        header.set("id", to: .scalar(task.id))
        header.set("number", to: task.number.map { .scalar("\($0)") })
        header.set("title", to: .scalar(task.title))
        header.set("status", to: .scalar(task.status))
        header.set("priority", to: priority(task))
        header.set("tags", to: tags(task))
        header.set("due", to: task.due.map { .scalar($0.day.text) })
        header.set("remind", to: task.due.map { .scalar($0.remind.text) })
        header.set("order", to: order(task))
        header.set("checklist", to: checklist(task))
        header.body = task.description
        return header.text
    }

    private static func decode(
        _ header: FrontMatter, id: String, defaultStatus: String
    ) throws(FormatError) -> BoardTask {
        guard let title = try header.text("title") else { throw .missingKey("title") }
        var task = BoardTask(id: id, title: title, status: try header.text("status") ?? defaultStatus)
        task.priority = try header.value("priority") { Priority(rawValue: $0.lowercased()) } ?? .none
        task.tags = try header.list("tags") { text in
            text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        if let day = try header.value("due", read: { Day($0) }) {
            task.due = Due(day: day, remind: try header.value("remind") { ClockTime($0) } ?? .morning)
        }
        task.order = try header.value("order", read: number)
        task.number = taskNumber(header)
        task.checklist = try header.list("checklist") { [$0] }.map(checklistItem)
        task.description = header.body
        return task
    }

    static func numbered(_ text: String, _ number: Int, replacing old: Int?) throws(FormatError) -> (text: String?, number: Int?) {
        var header = try FrontMatter(text: text)
        let current = taskNumber(header)
        guard current == old else { return (nil, current) }
        header.set("number", to: .scalar("\(number)"))
        return (header.text, number)
    }

    private static func taskNumber(_ header: FrontMatter) -> Int? {
        guard case .scalar(let text) = header["number"], let number = Int(text), (1...999_999).contains(number) else { return nil }
        return number
    }

    private static func number(_ text: String) -> Double? {
        guard let number = Double(text), number.isFinite, !text.lowercased().contains("x") else { return nil }
        return number
    }

    private static func checklistItem(_ entry: String) -> ChecklistItem {
        let scalars = entry.unicodeScalars
        for (box, done) in [("[ ]", false), ("[x]", true), ("[X]", true)] {
            if entry == box { return ChecklistItem(text: "", done: done) }
            if scalars.starts(with: "\(box) ".unicodeScalars) {
                return ChecklistItem(text: String(scalars.dropFirst(4)), done: done)
            }
        }
        return ChecklistItem(text: entry, done: false)
    }

    private static func priority(_ task: BoardTask) -> FrontMatter.Value? {
        task.priority == .none ? nil : .scalar(task.priority.rawValue)
    }

    private static func tags(_ task: BoardTask) -> FrontMatter.Value? {
        task.tags.isEmpty ? nil : .list(task.tags)
    }

    private static func order(_ task: BoardTask) -> FrontMatter.Value? {
        guard let order = task.order else { return nil }
        let text = "\(order)"
        return .scalar(text.hasSuffix(".0") ? String(text.dropLast(2)) : text)
    }

    private static func checklist(_ task: BoardTask) -> FrontMatter.Value? {
        task.checklist.isEmpty ? nil : .block(task.checklist.map { "\($0.done ? "[x]" : "[ ]") \($0.text)" })
    }
}

extension FrontMatter {
    func text(_ key: String) throws(FormatError) -> String? {
        switch self[key] {
        case nil:
            return nil
        case .scalar(let text):
            if isRaw(key) { throw .badValue(key: key, value: text) }
            return text.allSatisfy(\.isWhitespace) ? nil : text
        case .list(let items), .block(let items):
            throw .badValue(key: key, value: items.joined(separator: ", "))
        }
    }

    func value<Result>(_ key: String, read: (String) -> Result?) throws(FormatError) -> Result? {
        guard let text = try text(key) else { return nil }
        guard let result = read(text) else { throw .badValue(key: key, value: text) }
        return result
    }

    func list(_ key: String, readText: (String) -> [String]) throws(FormatError) -> [String] {
        if case .list(let items) = self[key] { return items }
        return try text(key).map(readText) ?? []
    }
}
