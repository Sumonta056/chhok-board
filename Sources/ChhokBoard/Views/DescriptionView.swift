import ChhokBoardKit
import SwiftUI

struct DescriptionView: View {
    let key: TaskKey
    let task: BoardTask

    @Environment(BoardModel.self) private var model
    @State private var isFocused = false
    @State private var zoomed: LargePicture?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeading("Description")
            LiveTextField(
                name: "Description", kind: .editor, value: task.description, isFocused: $isFocused,
                newest: { [model, key] in model.tasks[key]?.description },
                send: { [model, key] text, _ in model.setDescription(text, for: key) },
                page: LivePage(attachments: model.attachments[key] ?? []) { zoomed = $0 }
            )
            .locked(.description, of: key)
            .padding(.vertical, Space.md)
            .padding(.horizontal, 7)
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isFocused ? Color.accentInk : .hairline)
                    .allowsHitTesting(false)
            }
            Text("Paste a screenshot to put it in the text")
                .text(12, line: 16)
                .foregroundStyle(Color.muted)
                .padding(.top, Space.sm)
        }
        .sheet(item: $zoomed) { ImageZoom(picture: $0) }
    }
}
