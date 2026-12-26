import ChhokBoardKit
import Foundation
import Observation

enum ReminderPermission {
    case notAsked, off, on
}

protocol ReminderCenter: AnyObject {
    func pending() async -> [String: Reminder?]
    func change(removing ids: [String], adding reminders: [Reminder]) async
    func askForPermission() async
    func permission() async -> ReminderPermission
}

private struct PlannedBoard: Equatable {
    let tasks: [TaskKey: BoardTask]
    let projects: [BoardProject]
    let problems: [FileProblem]

    init(_ model: BoardModel) {
        tasks = model.tasks
        projects = model.projects
        problems = model.problems
    }
}

private final class Answer<Value> {
    private var continuation: CheckedContinuation<Value?, Never>?

    init(_ continuation: CheckedContinuation<Value?, Never>) {
        self.continuation = continuation
    }

    func give(_ value: sending Value?) -> Bool {
        guard let continuation else { return false }
        self.continuation = nil
        continuation.resume(returning: value)
        return true
    }
}

@Observable
final class ReminderService {
    private(set) var isOff = false

    @ObservationIgnored var showWindow: () -> Void = {}
    @ObservationIgnored private let model: BoardModel
    @ObservationIgnored private let isTest: Bool
    @ObservationIgnored private let delay: Duration
    @ObservationIgnored private let retryDelay: TimeInterval
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let makeCenter: () -> any ReminderCenter
    @ObservationIgnored private lazy var center = isTest ? nil : makeCenter()
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var planTimer: Task<Void, Never>?
    @ObservationIgnored private var runningPlan: Task<Void, Never>?
    @ObservationIgnored private var waitingPlan: Task<Void, Never>?
    @ObservationIgnored private var plannedBoard: PlannedBoard?
    @ObservationIgnored private var nextReminder: Task<Void, Never>?

    init(
        model: BoardModel, isTest: Bool = AppPaths.isTest, delay: Duration = .seconds(1), retryDelay: TimeInterval = 60,
        now: @escaping () -> Date = { .now }, center: @escaping () -> any ReminderCenter = { SystemReminderCenter() }
    ) {
        self.model = model
        self.isTest = isTest
        self.delay = delay
        self.retryDelay = retryDelay
        self.now = now
        makeCenter = center
    }

    isolated deinit {
        planTimer?.cancel()
        nextReminder?.cancel()
    }

    func start() {
        guard !isStarted, let center else { return }
        isStarted = true
        (center as? SystemReminderCenter)?.open = { [weak self] in self?.open($0) }
        observeModel()
        planSoon()
        Task { await updatePermission() }
    }

    func open(_ id: String) {
        model.openReminder(id)
        showWindow()
    }

    var canPlan: Bool { isStarted && model.canPlanReminders }

    var needsPlan: Bool { canPlan && plannedBoard != PlannedBoard(model) }

    func finish(within limit: Duration = .seconds(3)) async {
        guard canPlan else { return }
        let end = ContinuousClock.now + limit
        planTimer?.cancel()
        planTimer = nil
        repeat {
            let next = plan()
            _ = await answer(within: end - .now) { await next.value }
        } while needsPlan && .now < end
        if needsPlan { planSoon() }
    }

    func updatePermission() async {
        guard let center else { return }
        isOff = await center.permission() == .off
        if isStarted { planSoon() }
    }

    func personSetDueDate() async {
        guard !isAsking, let center else { return }
        isAsking = true
        await center.askForPermission()
        isAsking = false
        await updatePermission()
    }

    private func observeModel() {
        withObservationTracking {
            _ = (model.canPlanReminders, model.tasks, model.projects, model.problems)
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.observeModel()
                self?.planSoon()
            }
        }
    }

    private func planSoon() {
        guard planTimer == nil else { return }
        planTimer = Task { [weak self, delay] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.planTimer = nil
            _ = self?.plan()
        }
    }

    private func plan() -> Task<Void, Never> {
        if let waitingPlan { return waitingPlan }
        let next = Task { [weak self, runningPlan] in
            await runningPlan?.value
            self?.runningPlan = self?.waitingPlan
            self?.waitingPlan = nil
            await self?.changeRequests()
        }
        waitingPlan = next
        return next
    }

    private func changeRequests() async {
        guard model.canPlanReminders, let center else { return }
        guard let pending = await answer(from: { await center.pending() }) else { return planAgain(in: retryDelay) }
        guard model.canPlanReminders else { return }
        let time = now(), board = PlannedBoard(model)
        let changes = ReminderPlan.changes(
            from: pending, tasks: board.tasks, projects: board.projects, now: time, calendar: .current,
            isBroken: model.isBroken
        )
        if !changes.removed.isEmpty || !changes.added.isEmpty {
            let isChanged: Bool? = await answer(late: { [weak self] in self?.planSoon() }) {
                await center.change(removing: changes.removed, adding: changes.added)
                return true
            }
            guard isChanged != nil else { return planAgain(in: retryDelay) }
        }
        plannedBoard = board
        let dates = (pending.values.compactMap(\.self) + changes.added).map(\.date)
        if let next = dates.filter({ $0 > time }).min() { planAgain(in: next.timeIntervalSince(now()) + 1) }
    }

    private func answer<Value: Sendable>(
        within limit: Duration = .seconds(1), late: @escaping () -> Void = {}, from work: @escaping () async -> Value
    ) async -> Value? {
        await withCheckedContinuation { continuation in
            let answer = Answer(continuation)
            let timer = Task {
                try? await Task.sleep(for: limit)
                _ = answer.give(nil)
            }
            Task {
                let value = await work()
                timer.cancel()
                if !answer.give(value) { late() }
            }
        }
    }

    private func planAgain(in seconds: TimeInterval) {
        nextReminder?.cancel()
        nextReminder = Task { [weak self] in
            try? await Task.sleep(for: .seconds(min(max(seconds, 1), 86_400)))
            if !Task.isCancelled { self?.planSoon() }
        }
    }
}
