public struct TypedText {
    public private(set) var text: String
    private var accepted: String
    private var isLate = false

    public init(_ text: String) {
        self.text = text
        accepted = text
    }

    public mutating func type(_ new: String, newest: String, send: (String) -> String?) {
        if newest != accepted { isLate = true }
        let result = isLate ? TextPlace.merged(new, over: text, into: newest).text : new
        text = new
        accepted = send(result) ?? newest
    }

    public mutating func show(_ newest: String, over view: String, isUnfinished: Bool) -> String? {
        guard !isUnfinished, isLate || newest != accepted || view != text else { return nil }
        self = TypedText(newest)
        return view == newest ? nil : newest
    }
}
