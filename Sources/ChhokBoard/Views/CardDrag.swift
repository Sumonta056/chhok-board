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
    let move: (TaskKey, Double) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        drag.card?.project == project && info.hasItemsConforming(to: [.chhokTask])
    }

    func dropEntered(info: DropInfo) {
        drag.place = CardDrag.Place(status: status, y: info.location.y)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let place = CardDrag.Place(status: status, y: info.location.y)
        if drag.place != place { drag.place = place }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if drag.place?.status == status { drag.place = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        guard let card = drag.card else { return false }
        move(card, info.location.y)
        drag.end()
        return true
    }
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
