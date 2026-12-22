import ChhokBoardKit
import SwiftUI

struct BoardView: View {
    let project: BoardProject

    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window

    var body: some View {
        GeometryReader { area in
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: Space.lg) {
                        ForEach(model.columns(of: project.id)) { column in
                            ColumnView(column: column, project: project)
                                .frame(width: columnWidth(in: area.size.width))
                        }
                    }
                    .padding(.horizontal, Space.xxl)
                    .padding(.vertical, Space.xl)
                    .frame(height: area.size.height)
                }
                .onChange(of: window.quickAdd?.focusRequest) {
                    if let status = window.quickAdd?.status { reader.scrollTo(status) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(project.name)
        .onDisappear {
            if window.quickAdd?.project == project.id { window.closeQuickAdd() }
        }
    }

    private func columnWidth(in width: Double) -> Double {
        let count = Double(project.statuses.count)
        let free = width - 2 * Space.xxl - (count - 1) * Space.lg
        return min(max(free / count, 248), 336)
    }
}
