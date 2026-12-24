import AppKit
import ChhokBoardKit
import SwiftUI

struct LinkedFolderField: View {
    @Binding var folder: String?

    @State private var isMissing = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            controls
            if isMissing {
                Text("This folder no longer exists. Choose a new one.")
                    .text(13, line: 20)
                    .foregroundStyle(Color.late)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: folder) { isMissing = await folder?.isMissingFolder() ?? false }
    }

    private var controls: some View {
        HStack(spacing: Space.sm) {
            Button(action: choose) {
                Text(folder?.homeRelativePath ?? "Choose folder")
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(FieldButtonStyle())
            .focusRing(radius: 8)
            .help(folder ?? "Link the code folder of this project")
            .accessibilityLabel("Linked repository")
            .accessibilityValue(folder?.homeRelativePath ?? "None")
            if folder != nil {
                Button {
                    folder = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(FieldButtonStyle(isSquare: true))
                .focusRing(radius: 8)
                .help("Remove the linked repository")
                .accessibilityLabel("Remove the linked repository")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.message = "Choose the code folder of this project"
        panel.prompt = "Choose"
        if let folder { panel.directoryURL = URL(filePath: folder.fullPath, directoryHint: .isDirectory) }
        if panel.runModal() == .OK, let url = panel.url { folder = url.path }
    }
}
