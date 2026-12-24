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
                        AddStatusColumn(project: project.id)
                    }
                    .padding(.leading, Space.xxl)
                    .padding(.vertical, Space.xl)
                    .frame(height: area.size.height)
                }
                .onChange(of: isAddingStatus) {
                    if isAddingStatus { reader.scrollTo(AddStatusColumn.anchor, anchor: .trailing) }
                }
                .onChange(of: model.quickAdd?.focusRequest) {
                    if let status = model.quickAdd?.status { reader.scrollTo(status) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(project.name)
        .onDisappear {
            if model.quickAdd?.project == project.id { model.closeQuickAdd() }
            if isAddingStatus { window.newStatus = nil }
        }
    }

    private var isAddingStatus: Bool { window.newStatus?.project == project.id }

    private func columnWidth(in width: Double) -> Double {
        let count = Double(project.statuses.count)
        let free = width - 2 * Space.xxl - count * Space.lg - AddStatusColumn.width(isOpen: isAddingStatus)
        return min(max(free / count, 248), 336)
    }
}
