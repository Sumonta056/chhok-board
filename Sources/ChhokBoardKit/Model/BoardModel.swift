import Foundation
import Observation

public enum Page: Hashable, Sendable {
    case all, project(String)
}

public struct Column: Identifiable, Sendable {
    public let status: BoardStatus
    public let tasks: [BoardTask]

    public var id: String { status.id }
}

@MainActor
@Observable
public final class BoardModel {
    public internal(set) var projects: [BoardProject] = []
    public internal(set) var tasks: [TaskKey: BoardTask] = [:]
    public internal(set) var attachments: [TaskKey: [Attachment]] = [:]
    public internal(set) var problems: [FileProblem] = []
    public var actionError: String?
    public internal(set) var loadError: String?
    public internal(set) var isStarted = false
    public var page = Page.all {
        didSet {
            hasOpenedPage = true
            if case .project(let id) = page { projectsLeftByReminder.remove(id) }
            closeTaskOfOtherProject()
        }
    }
    public var openTask: TaskKey?
    public var quickAdd: QuickAdd?
    public var filter = BoardFilter()
    var shownNotice: Notice?
    var waitingNotice: Notice?
    var guideProblem: String?
    var historyNotice: Notice?

    public internal(set) var conflicts: [TaskKey: TaskConflict] = [:]

    @ObservationIgnored public var numbersTasks = false
    @ObservationIgnored var knownNumbers: [TaskKey: Int] = [:]
    @ObservationIgnored var highestNumbers: [String: Int] = [:]

    let disk: BoardDisk
    let saveDelay: Duration
    var projectChanges = 0
    var answers = 0
    @ObservationIgnored public var leaveFields: (TaskKey, [TaskField]) -> Void = { _, _ in }
    var trashing: Set<TaskKey> = []
    var trashWork: [UUID: Task<Void, Never>] = [:]
    var attachmentWork: Set<UUID> = []
    var attachmentsInRemoval: [TaskKey: Set<String>] = [:]
    var drafts: [TaskKey: TaskDraft] = [:]
    var skippedDrafts: [TaskKey: TaskDraft] = [:]
    var saveErrors: [TaskKey: String] = [:]
    var saveCount = 0
    var renamedStatuses: [RenamedStatus] = []
    var statusChanges: [StatusChange] = []
    private var hasOpenedPage = false
    var saveTimer: Task<Void, Never>?
    var lastFlush: Task<Void, Never>?
    let changes: @Sendable (URL) -> AsyncStream<Void>
    var watch: Task<Void, Never>?
    var watchedPath: String?
    var runningReload: Task<Void, Never>?
    var needsReload = false
    var retriedSnapshot: BoardSnapshot?
    var brokenTasks: [TaskKey: BoardTask] = [:]
    var clickedReminder: TaskKey?
    var projectsLeftByReminder: Set<String> = []
    var history: GitHistory?
    let historyTimes: HistoryTimes
    var unkeptVersions: [UnkeptVersion] = []
    var firstUncommittedChange: ContinuousClock.Instant?
    var commitTimer: Task<Void, Never>?
    var lastHistoryRound: Task<Void, Never>?
    var waitingHistoryRound: Task<Void, Never>?
    var hasShownHistoryError = false

    public convenience init(disk: BoardDisk, saveDelay: Duration = .milliseconds(500), history: GitHistory? = nil) {
        self.init(disk: disk, saveDelay: saveDelay, history: history, changes: FolderWatcher.changes(in:))
    }

    init(
        disk: BoardDisk, saveDelay: Duration, history: GitHistory? = nil, historyTimes: HistoryTimes = HistoryTimes(),
        changes: @escaping @Sendable (URL) -> AsyncStream<Void>
    ) {
        self.disk = disk
        self.saveDelay = saveDelay
        self.history = history
        self.historyTimes = historyTimes
        self.changes = changes
    }

    isolated deinit {
        watch?.cancel()
        commitTimer?.cancel()
    }

    public func start() async {
        await watchFolder()
        await reload()
        if loadError == nil, !hasOpenedPage { page = firstPage }
        isStarted = true
        openClickedReminder()
    }

    public func columns(of project: String) -> [Column] {
        columns(of: project, matching: filter)
    }

    private func columns(of project: String, matching filter: BoardFilter) -> [Column] {
        guard let project = self.project(project), let first = project.statuses.first else { return [] }
        let cards = tasks.filter { $0.key.project == project.id && filter.matches($0.value) }.values
        let groups = Dictionary(grouping: cards) { (project.status(named: $0.status) ?? first).name }
        return project.statuses.map { Column(status: $0, tasks: BoardOrder.sorted(groups[$0.name] ?? [])) }
    }

    public func openCount(of project: String?) -> Int {
        guard let project else { return projects.reduce(0) { $0 + openCount(of: $1.id) } }
        return columns(of: project, matching: BoardFilter()).filter { !$0.status.closed }.reduce(0) { $0 + $1.tasks.count }
    }

    public func hasUnknownStatus(_ key: TaskKey) -> Bool {
        guard let project = project(key.project), let task = tasks[key] else { return false }
        return project.status(named: task.status) == nil
    }

    var firstPage: Page {
        projects.first.map { .project($0.id) } ?? .all
    }

    func cards(in status: String, of id: String) -> [BoardTask] {
        guard let project = project(id) else { return [] }
        return tasks
            .filter { $0.key.project == id && (project.status(named: $0.value.status) ?? project.statuses[0]).name == status }
            .map(\.value)
    }

    func project(_ id: String) -> BoardProject? {
        projects.first { $0.id == id }
    }

    func load() async -> Bool {
        do {
            var snapshot = try await loadAfterSaves()
            retryFailedSaves(after: snapshot)
            problems = snapshot.problems
            followFiles(in: snapshot)
            dropMovesOfRemovedFiles(in: snapshot)
            keepOpenWork(in: &snapshot)
            projects = snapshot.projects
            if !hasOpenedPage, !projects.isEmpty { page = firstPage }
            saveRepairedTasks(in: snapshot)
            let shown = snapshot.tasks.merging(drafts.mapValues(\.mine)) { theirs, mine in
                var mine = mine
                mine.number = theirs.number
                return mine
            }
            rememberBrokenTasks(missingFrom: shown)
            tasks = shown
            attachments = snapshot.attachments
            loadError = nil
            moveQuickAddToKnownStatus()
            updateTagFilter()
            return true
        } catch {
            loadError = error.localizedDescription
            retriedSnapshot = nil
            return false
        }
    }
    private func loadAfterSaves() async throws -> BoardSnapshot {
        while true {
            let count = saveCount
            let snapshot = try await disk.load()
            if count == saveCount { return snapshot }
        }
    }
}
