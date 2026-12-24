import ChhokBoardKit
import SwiftUI
import UniformTypeIdentifiers

@Observable
final class CardDrag {
    struct Place: Equatable {
        let status: String, y: Double
    }

    var card: TaskKey?
    var place: Place?
    @ObservationIgnored fileprivate var covers: [UUID: CGRect] = [:]

    func isCovered(_ point: CGPoint) -> Bool {
        covers.values.contains { $0.contains(point) }
    }

    func end() {
        card = nil
        place = nil
    }
}

nonisolated struct DraggedCard: Codable, Transferable {
    let project: String, id: String

    var key: TaskKey { TaskKey(project: project, id: id) }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .chhokTask).visibility(.ownProcess)
    }
}

extension UTType {
    nonisolated static let chhokTask = UTType(exportedAs: "local.chhokboard.task")
}

struct ColumnDrop: DropDelegate {
    let project: String
    let status: String
    let drag: CardDrag
    let corner: ColumnCorner
    let move: (TaskKey, Double) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        drag.card?.project == project && info.hasItemsConforming(to: [.chhokTask])
    }

    func dropEntered(info: DropInfo) {
        drag.place = place(info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let place = place(info)
        if drag.place != place { drag.place = place }
        return DropProposal(operation: place == nil ? .forbidden : .move)
    }

    func dropExited(info: DropInfo) {
        if drag.place?.status == status { drag.place = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let card = drag.card, let place = place(info) else { return false }
        move(card, place.y)
        drag.end()
        return true
    }

    private func place(_ info: DropInfo) -> CardDrag.Place? {
        let point = CGPoint(x: corner.point.x + info.location.x, y: corner.point.y + info.location.y)
        return drag.isCovered(point) ? nil : CardDrag.Place(status: status, y: info.location.y)
    }
}

final class ColumnCorner {
    var point = CGPoint.zero
}

private struct ColumnCover: ViewModifier {
    @Environment(WindowState.self) private var window
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { window.drag.covers[id] = $0 }
            .onDisappear { window.drag.covers[id] = nil }
    }
}

extension View {
    func coversColumns() -> some View { modifier(ColumnCover()) }
}

struct LandingLine: View {
    let color: StatusColor

    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color.color)
            .frame(height: 3)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
