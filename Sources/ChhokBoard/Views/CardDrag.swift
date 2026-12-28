import ChhokBoardKit
import SwiftUI
import UniformTypeIdentifiers

@Observable
final class CardDrag {
    struct Place: Equatable {
        let status: String, y: Double
    }

    enum CalendarPlace: Equatable {
        case day(Day), withoutDay
    }

    var card: TaskKey?
    var calendarPlace: CalendarPlace?
    var place: Place?
    @ObservationIgnored fileprivate var covers: [UUID: CGRect] = [:]

    func isCovered(_ point: CGPoint) -> Bool {
        covers.values.contains { $0.contains(point) }
    }

    func end() {
        card = nil
        place = nil
        calendarPlace = nil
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

struct CalendarDrop: DropDelegate {
    let place: CardDrag.CalendarPlace
    let drag: CardDrag
    let corner: ColumnCorner
    let canTake: (TaskKey) -> Bool
    let move: (TaskKey) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        drag.card.map(canTake) == true && info.hasItemsConforming(to: [.chhokTask])
    }

    func dropEntered(info: DropInfo) { update(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: isCovered(info) ? .forbidden : .move)
    }

    func dropExited(info: DropInfo) {
        if drag.calendarPlace == place { drag.calendarPlace = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let card = drag.card, !isCovered(info) else { return false }
        move(card)
        drag.end()
        return true
    }

    private func update(_ info: DropInfo) {
        let next = isCovered(info) ? nil : place
        if drag.calendarPlace != next { drag.calendarPlace = next }
    }

    private func isCovered(_ info: DropInfo) -> Bool {
        drag.isCovered(CGPoint(x: corner.point.x + info.location.x, y: corner.point.y + info.location.y))
    }
}

private struct CardDragSource: ViewModifier {
    @Environment(BoardModel.self) private var model
    @Environment(WindowState.self) private var window

    func body(content: Content) -> some View {
        content
            .onChange(of: isDraggedCardGone) {
                if isDraggedCardGone { window.drag.end() }
            }
            .dragContainer(for: DraggedCard.self, itemID: \.key) { (key: TaskKey) in
                window.drag.card = key
                return [DraggedCard(project: key.project, id: key.id)]
            }
            .dragConfiguration(DragConfiguration(
                operationsWithinApp: .init(allowCopy: false, allowMove: true),
                operationsOutsideApp: .init(allowCopy: false)
            ))
            .onDragSessionUpdated { session in
                if case .ended = session.phase { window.drag.end() }
            }
            .onDisappear { window.drag.end() }
    }

    private var isDraggedCardGone: Bool {
        window.drag.card.map { model.tasks[$0] == nil } ?? false
    }
}

final class ColumnCorner {
    var point = CGPoint.zero
}

private struct ColumnCover: ViewModifier {
    @Environment(WindowState.self) private var window
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content.onShownFrameChange { $0.frame(in: .global) } action: { window.drag.covers[id] = $0 }
    }
}

extension View {
    func coversColumns() -> some View { modifier(ColumnCover()) }
    func dragsCards() -> some View { modifier(CardDragSource()) }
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
