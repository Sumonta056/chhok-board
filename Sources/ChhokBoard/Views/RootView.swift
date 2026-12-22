import ChhokBoardKit
import SwiftUI

struct RootView: View {
    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window
    @State private var isStarted = false

    var body: some View {
        @Bindable var window = window
        HStack(spacing: 0) {
            Sidebar()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.page)
        .task {
            await model.start()
            isStarted = true
        }
        .sheet(isPresented: $window.showsNewProject) { NewProjectSheet() }
    }

    @ViewBuilder private var content: some View {
        if case .project(let id) = model.page, let project = model.project(id) {
            BoardView(project: project)
                .id(id)
        } else if model.projects.isEmpty, let reason = model.loadError {
            StartState(title: "The board cannot be opened", symbol: "exclamationmark.triangle", reason: reason) {
                Button("Try again") { Task { await model.start() } }
                    .buttonStyle(AccentButtonStyle())
                    .focusRing(radius: 8)
            }
        } else if isStarted, model.projects.isEmpty {
            StartState(title: "No projects", symbol: "rectangle.split.3x1") {
                Button("New project") { window.showsNewProject = true }
                    .buttonStyle(AccentButtonStyle())
                    .focusRing(radius: 8)
                    .padding(.top, Space.sm)
            }
        }
    }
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
