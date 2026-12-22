import ChhokBoardKit
import SwiftUI

struct BoardView: View {
    let project: BoardProject

    @Environment(BoardModel.self) private var model

    var body: some View {
        GeometryReader { area in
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
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(project.name)
    }

    private func columnWidth(in width: Double) -> Double {
        let count = Double(project.statuses.count)
        let free = width - 2 * Space.xxl - (count - 1) * Space.lg
        return min(max(free / count, 248), 336)
    }
}
