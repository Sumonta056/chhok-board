import ChhokBoardKit
import Foundation
import Observation

enum ReminderPermission {
    case notAsked, off, on
}

protocol ReminderCenter: AnyObject {
    func replaceAll(with reminders: [Reminder]) async
    func askForPermission() async
    func permission() async -> ReminderPermission
}

@Observable
final class ReminderService {
    private(set) var isOff = false

    @ObservationIgnored var showWindow: () -> Void = {}
    @ObservationIgnored private let model: BoardModel
    @ObservationIgnored private let isTest: Bool
    @ObservationIgnored private let delay: Duration
    @ObservationIgnored private let makeCenter: () -> any ReminderCenter
    @ObservationIgnored private lazy var center = isTest ? nil : makeCenter()
    @ObservationIgnored private var isStarted = false
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var planTimer: Task<Void, Never>?
    @ObservationIgnored private var lastPlan: Task<Void, Never>?
    @ObservationIgnored private var nextReminder: Task<Void, Never>?

    init(
        model: BoardModel, isTest: Bool = AppPaths.isTest, delay: Duration = .seconds(1),
        center: @escaping () -> any ReminderCenter = { SystemReminderCenter() }
    ) {
        self.model = model
        self.isTest = isTest
        self.delay = delay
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

    func finish() async {
        guard canPlan else { return }
        planTimer?.cancel()
        planTimer = nil
        plan()
        await lastPlan?.value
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
            _ = (model.canPlanReminders, model.tasks, model.projects)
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
            self?.plan()
        }
    }

    private func plan() {
        lastPlan = Task { [weak self, lastPlan] in
            await lastPlan?.value
            await self?.replaceAll()
        }
    }

    private func replaceAll() async {
        guard model.canPlanReminders, let center else { return }
        let reminders = ReminderPlan.reminders(tasks: model.tasks, projects: model.projects, now: .now, calendar: .current)
        await center.replaceAll(with: reminders)
        planAgain(after: reminders.first?.date)
    }

    private func planAgain(after date: Date?) {
        nextReminder?.cancel()
        guard let date else { return }
        let wait = min(max(date.timeIntervalSinceNow, 0) + 1, 86_400)
        nextReminder = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            if !Task.isCancelled { self?.planSoon() }
        }
    }
}
