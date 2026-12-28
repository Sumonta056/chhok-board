import ChhokBoardKit
import SwiftUI

struct RootView: View {
    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @AppStorage(PanelWidth.key) private var panelWidth = PanelWidth.standard

    var body: some View {
        @Bindable var window = window
        GeometryReader { size in
            HStack(spacing: 0) {
                Sidebar()
                GeometryReader { area in
                    page(area: area.size.width, isOverlay: size.size.width < PanelWidth.overlayLimit)
                }
            }
        }
        .overlay(alignment: .bottom) { WindowMessages() }
        .background(Color.page)
        .onChange(of: shownProject) {
            window.showsIconPicker = false
            if shownProject == nil { window.showsProjectSettings = false }
        }
        .onChange(of: model.openTask) {
            if let key = model.openTask, key != window.comparedTask { window.comparedTask = nil }
        }
        .task { if Snapshot.folder == nil { await model.start() } }
        .sheet(item: comparedTask) { ConflictSheet(key: $0.id, maximumHeight: .infinity) }
        .sheet(isPresented: $window.showsNewProject) { NewProjectSheet() }
        .sheet(isPresented: $window.showsProjectSettings) {
            if case .project(let id) = model.page { ProjectSettingsSheet(id: id) }
        }
    }

    private func page(area: Double, isOverlay: Bool) -> some View {
        let width = PanelWidth(area: area).shown(panelWidth)
        return ZStack(alignment: .trailing) {
            VStack(spacing: 0) {
                if !model.projects.isEmpty { BoardToolbar(newTask: { window.startQuickAdd(in: model) }) }
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.trailing, openTask == nil || isOverlay ? 0 : width)
            if let (key, task) = openTask {
                ZStack(alignment: .leading) {
                    PanelGrip(area: area, width: $panelWidth)
                        .zIndex(1)
                    TaskPanel(key: key, task: task)
                        .id(key)
                }
                .frame(width: width)
                .coversColumns()
                .background {
                    if isOverlay { Color.card.shadow(color: .black.opacity(0.12), radius: 12, y: 8) }
                }
            }
        }
    }

    private var comparedTask: Binding<ComparedTask?> {
        Binding { window.comparedTask.map(ComparedTask.init) } set: { window.comparedTask = $0?.id }
    }

    private var shownProject: String? {
        guard case .project(let id) = model.page else { return nil }
        return model.project(id)?.id
    }

    private var openTask: (TaskKey, BoardTask)? {
        guard let key = model.openTask, let task = model.tasks[key] else { return nil }
        return (key, task)
    }

    @ViewBuilder private var content: some View {
        if case .project(let id) = model.page, let project = model.project(id) {
            switch window.look {
            case .board: BoardView(project: project).id(id)
            case .calendar: CalendarView(project: project).id(id)
            }
        } else if !model.projects.isEmpty {
            AllProjectsView()
        } else if let reason = model.loadError {
            StartState(title: "The board cannot be opened", symbol: "exclamationmark.triangle", reason: reason) {
                Button("Try again") { Task { await model.start() } }
                    .buttonStyle(AccentButtonStyle())
                    .focusRing(radius: 8)
            }
        } else if model.isStarted {
            StartState(title: "No projects", symbol: "rectangle.split.3x1") {
                Button("New project") { window.showsNewProject = true }
                    .buttonStyle(AccentButtonStyle())
                    .focusRing(radius: 8)
                    .padding(.top, Space.sm)
            }
        }
    }
}

private struct ComparedTask: Identifiable {
    let id: TaskKey
}

private struct StartState<Actions: View>: View {
    let title: String
    let symbol: String
    var reason: String?
    @ViewBuilder let actions: Actions

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title)
                    .text(16, line: 20, .semibold)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.ink)
            } icon: {
                Image(systemName: symbol)
                    .foregroundStyle(Color.muted)
            }
        } description: {
            if let reason {
                Text(reason)
                    .text(14, line: 20)
                    .foregroundStyle(Color.second)
                    .textSelection(.enabled)
            }
        } actions: {
            actions
        }
    }
}
