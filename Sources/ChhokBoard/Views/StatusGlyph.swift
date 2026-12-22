import ChhokBoardKit
import SwiftUI

struct StatusGlyph: View {
    private let status: BoardStatus
    private let isFirstOpen: Bool

    init(_ status: BoardStatus, in project: BoardProject) {
        self.status = status
        isFirstOpen = status.name == project.statuses.first { !$0.closed }?.name
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(lineWidth: 1.5)
                .frame(width: 11, height: 11)
            if status.closed {
                Path { path in
                    path.move(to: CGPoint(x: 5.5, y: 8.2))
                    path.addLine(to: CGPoint(x: 7.3, y: 10))
                    path.addLine(to: CGPoint(x: 10.7, y: 6.2))
                }
                .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            } else if !isFirstOpen {
                Path { path in
                    path.addArc(
                        center: CGPoint(x: 8, y: 8), radius: 3,
                        startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false
                    )
                }
                .fill()
            }
        }
        .foregroundStyle(status.color.color)
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }
}
