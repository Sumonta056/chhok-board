import AppKit
import ChhokBoardKit
import SwiftUI

struct LargePicture: Identifiable {
    enum Source {
        case file(URL), data(Data)
    }

    let id = UUID()
    let name: String
    let source: Source

    func image() async -> CGImage? {
        switch source {
        case .file(let url): await Thumbnails.largeImage(at: url)
        case .data(let data): await Thumbnails.largeImage(in: data)
        }
    }
}

extension LargePicture {
    init(_ file: Attachment) {
        self.init(name: file.name, source: .file(file.url))
    }
}

struct ImageZoom: View {
    let picture: LargePicture

    @Environment(\.dismiss) private var dismiss
    @State private var image: CGImage?
    @State private var isBroken = false

    var body: some View {
        Button { dismiss() } label: {
            ZStack {
                if let image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: 8))
                } else if isBroken {
                    Text("This image cannot be read")
                        .text(14, line: 20)
                        .foregroundStyle(Color.second)
                }
            }
            .frame(width: size.width, height: size.height)
            .padding(Space.sm)
        }
        .buttonStyle(BareButtonStyle())
        .keyboardShortcut(.cancelAction)
        .focusEffectDisabled()
        .background(Color.card)
        .help("Close the image")
        .accessibilityLabel(picture.name)
        .accessibilityHint("Closes the image")
        .task {
            image = await picture.image()
            isBroken = image == nil
        }
    }

    private var size: CGSize {
        guard let image else { return CGSize(width: 320, height: 200) }
        let window = NSApp.windows.first { $0.identifier?.rawValue == "main" }?.frame.size ?? CGSize(width: 900, height: 560)
        let width = Double(image.width), height = Double(image.height)
        let scale = min(1, (window.width - 80) / width, (window.height - 80) / height)
        return CGSize(width: max(width * scale, 64), height: max(height * scale, 64))
    }
}
