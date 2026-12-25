public struct StatusRemoval: Sendable {
    private enum Phase {
        case free, check(StatusID), question(StatusID)
    }

    private var phase = Phase.free

    public init() {}

    public var question: StatusID? {
        if case .question(let status) = phase { status } else { nil }
    }

    public var isFree: Bool {
        if case .free = phase { true } else { false }
    }

    public mutating func start(_ status: StatusID) -> Bool {
        guard isFree else { return false }
        phase = .check(status)
        return true
    }

    public mutating func finishCheck(asks: Bool) {
        guard case .check(let status) = phase else { return }
        phase = asks ? .question(status) : .free
    }

    public mutating func end() {
        guard question != nil else { return }
        phase = .free
    }
}
