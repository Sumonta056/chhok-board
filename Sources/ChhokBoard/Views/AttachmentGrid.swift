import AppKit
import ChhokBoardKit
import SwiftUI
import UniformTypeIdentifiers

struct AttachmentGrid: View {
    let key: TaskKey

    @Environment(BoardModel.self) private var model
    @State private var zoomed: Attachment?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PanelHeading("Attachments")
            if !files.isEmpty {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: Space.md, alignment: .top), count: 2),
                    spacing: Space.md
                ) {
                    ForEach(files) { file in
                        AttachmentTile(file: file, open: { open(file) }) {
                            Task { await model.removeAttachment(file.name, from: key) }
                        }
                    }
                }
            }
            Text("Paste, drop or choose an image")
                .text(12, line: 16)
                .foregroundStyle(Color.muted)
                .padding(.vertical, Space.sm)
            Button(action: choose) {
                HStack(spacing: Space.sm) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 13, weight: .medium))
                        .accessibilityHidden(true)
                    Text("Add image")
                }
            }
            .buttonStyle(FieldButtonStyle())
            .focusRing(radius: 8)
        }
        .sheet(item: $zoomed) { ImageZoom(picture: LargePicture($0)) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Attachments")
    }

    private var files: [Attachment] { model.attachments[key] ?? [] }

    private func open(_ file: Attachment) {
        Task {
            switch await Self.openInApp(file) {
            case .image: zoomed = file
            case .app: break
            case .finder: NSWorkspace.shared.activateFileViewerSelecting([file.url])
            }
        }
    }

    @concurrent
    private static func openInApp(_ file: Attachment) async -> AttachmentOpening {
        let opening = file.opening
        guard opening == .app else { return opening }
        let app = try? await NSWorkspace.shared.open(file.url, configuration: NSWorkspace.OpenConfiguration())
        return app == nil ? .finder : .app
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.message = "Choose images for this task"
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { _ = await model.attach(filesAt: urls, to: key) }
    }
}

private struct AttachmentTile: View {
    let file: Attachment
    let open: () -> Void
    let remove: () -> Void

    @State private var image: CGImage?
    @State private var opening = AttachmentOpening.finder

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Button(action: open) { picture }
                .buttonStyle(BareButtonStyle())
                .focusRing(radius: 8)
                .help(help)
                .accessibilityLabel(file.name)
                .accessibilityHint(help)
                .overlay(alignment: .topTrailing) { removeButton }
            Text(file.name)
                .text(12, line: 16)
                .foregroundStyle(Color.muted)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(file.name)
                .accessibilityHidden(true)
        }
        .task(id: file.url) {
            opening = await Self.opening(of: file)
            image = opening == .image ? await Thumbnails.image(at: file.url) : nil
        }
    }

    @concurrent
    private static func opening(of file: Attachment) async -> AttachmentOpening { file.opening }

    private var picture: some View {
        Color.field
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(for: UTType(filenameExtension: file.url.pathExtension) ?? .data))
                        .resizable()
                        .frame(width: 48, height: 48)
                }
            }
            .frame(height: 112)
            .clipShape(.rect(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.hairline) }
    }

    private var removeButton: some View {
        Button(action: remove) {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.ink)
                .frame(width: 32, height: 32)
                .background(Color.card, in: .rect(cornerRadius: 8))
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 8)
        .padding(Space.sm)
        .help("Remove \(file.name)")
        .accessibilityLabel("Remove \(file.name)")
    }

    private var help: String {
        switch opening {
        case .image: "Show the image large"
        case .app: "Open in its default app"
        case .finder: "Show in Finder"
        }
    }
}

struct FileDrop: DropDelegate {
    let key: TaskKey
    let model: BoardModel
    @Binding var isTarget: Bool

    private var isFree: Bool { !model.isMovingToTrash(key) && !AttachmentPaste.hasSheet }

    var canWrite: Bool { !model.isMovingToTrash(key) && !model.isLocked(.description, of: key) }

    func enter() -> NSDragOperation {
        guard isFree else { return [] }
        if !isTarget { isTarget = true }
        return .copy
    }

    func leave() { isTarget = false }

    func take(from pasteboard: NSPasteboard, then finish: @escaping ([Attachment]) -> Void = { _ in }) -> Bool {
        isTarget = false
        guard isFree, let content = PastedContent(pasteboard), case .files = content else { return false }
        Task { finish(await model.paste(content, to: key)) }
        return true
    }

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.fileURL]) && isFree
    }

    func dropEntered(info: DropInfo) { _ = enter() }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .copy) }

    func dropExited(info: DropInfo) { leave() }

    func performDrop(info: DropInfo) -> Bool { take(from: NSPasteboard(name: .drag)) }
}

extension EnvironmentValues {
    @Entry var fileDrop: FileDrop?
}

private struct TakesFiles: ViewModifier {
    let key: TaskKey

    @Environment(BoardModel.self) private var model
    @State private var isTarget = false

    func body(content: Content) -> some View {
        let drop = FileDrop(key: key, model: model, isTarget: $isTarget)
        content
            .environment(\.fileDrop, drop)
            .overlay {
                if isTarget { Rectangle().strokeBorder(Color.accentInk, lineWidth: 2).allowsHitTesting(false) }
            }
            .onDrop(of: [.fileURL], delegate: drop)
    }
}

extension View {
    func takesFiles(for key: TaskKey) -> some View { modifier(TakesFiles(key: key)) }
}
