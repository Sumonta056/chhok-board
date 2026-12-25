public struct NameEdits: Sendable {
    public enum Field: Hashable, Sendable {
        case project, status(StatusID), newStatus
    }

    private struct Edit {
        var text: String
        var sent: String?
        var error: String?
    }

    private var edits: [Field: Edit] = [:]
    private var hasJustSentNewStatus = false

    public init() {}

    public var error: String? {
        edits.values.compactMap(\.error).first
    }

    public var unsavedFields: [Field] {
        edits.filter { $0.key != .newStatus || !$0.value.text.cleanName.isEmpty }.map(\.key)
    }

    public func text(of field: Field) -> String? {
        edits[field]?.text
    }

    public mutating func type(_ text: String, in field: Field) {
        hasJustSentNewStatus = false
        edits[field] = Edit(text: text, sent: edits[field]?.sent)
    }

    public mutating func forgetSentName() {
        hasJustSentNewStatus = false
    }

    public mutating func send(_ field: Field, isRequested: Bool) -> String? {
        defer { if isRequested { hasJustSentNewStatus = false } }
        guard let edit = edits[field] else {
            return field == .newStatus && isRequested && !hasJustSentNewStatus ? "" : nil
        }
        guard edit.sent != edit.text, isRequested || unsavedFields.contains(field) else { return nil }
        edits[field]?.sent = edit.text
        if field == .newStatus { hasJustSentNewStatus = true }
        return edit.text
    }

    public mutating func finish(_ field: Field, text: String, error: String?, isGone: Bool = false) {
        if field == .newStatus, error != nil { hasJustSentNewStatus = false }
        guard let edit = edits[field] else { return }
        if error == nil ? edit.text == text : isGone {
            edits[field] = nil
            return
        }
        if edit.sent == text { edits[field]?.sent = nil }
        if edit.text == text { edits[field]?.error = error }
    }

    public mutating func discard(_ field: Field) -> Bool {
        edits.removeValue(forKey: field) != nil
    }
}
