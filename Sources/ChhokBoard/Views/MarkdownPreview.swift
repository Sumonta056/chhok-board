import ChhokBoardKit
import SwiftUI

struct MarkdownPreview: View {
    private let text: String
    private let page: Page

    @State private var zoomed: LargePicture?

    init(_ text: String, attachments: [Attachment], onToggle: ((Int, String, Bool) -> Void)?) {
        self.text = text
        page = Page(attachments: attachments, onToggle: onToggle)
    }

    var body: some View {
        let blocks = MarkdownParser.blocks(in: text)
        ZStack(alignment: .leading) {
            if blocks.isEmpty {
                Text("No description")
                    .text(14, line: 24)
                    .foregroundStyle(Color.muted)
            } else {
                PageBlocks(blocks: blocks, page: page, isLazy: true) { zoomed = $0 }
            }
        }
        .foregroundStyle(Color.ink)
        .tint(.accentInk)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $zoomed) { ImageZoom(picture: $0) }
    }
}

struct PageBlock: View {
    private let block: MarkdownBlock
    private let page: Page
    private let zoom: (LargePicture) -> Void

    init(_ block: MarkdownBlock, attachments: [Attachment], zoom: @escaping (LargePicture) -> Void) {
        self.block = block
        page = Page(attachments: attachments, onToggle: nil)
        self.zoom = zoom
    }

    var body: some View {
        PageBlocks(blocks: [block], page: page, zoom: zoom)
            .foregroundStyle(Color.ink)
            .tint(.accentInk)
    }
}

struct PageBox: View {
    let name: String
    let done: Bool
    let action: () -> Void

    var body: some View {
        Toggle(name, isOn: Binding { done } set: { _ in action() })
            .toggleStyle(.checkbox)
            .labelsHidden()
            .tint(.accent)
    }
}

private struct Page {
    let attachments: [Attachment]
    let onToggle: ((Int, String, Bool) -> Void)?
}

private struct PageBlocks: View {
    let blocks: [MarkdownBlock]
    let page: Page
    var isLazy = false
    let zoom: (LargePicture) -> Void

    var body: some View {
        if isLazy {
            LazyVStack(alignment: .leading, spacing: 0) { rows }
        } else {
            VStack(alignment: .leading, spacing: 0) { rows }
        }
    }

    private var rows: some View {
        ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
            view(of: block)
                .padding(.top, index == 0 ? 0 : max(blocks[index - 1].spaceBelow, block.spaceAbove))
        }
    }

    @ViewBuilder private func view(of block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            PageText(text, look: .heading(level))
                .accessibilityAddTraits(.isHeader)
                .accessibilityHeading(AccessibilityHeadingLevel(rawValue: UInt(level)) ?? .unspecified)
        case .paragraph(let text):
            PageText(text, look: .body)
        case .code(_, let text):
            CodeBlock(text: text)
        case .quote(let inner):
            PageBlocks(blocks: inner, page: page, zoom: zoom)
                .foregroundStyle(Color.second)
                .padding(.leading, 15)
                .overlay(alignment: .leading) { Color.raised.frame(width: 3) }
        case .list(let start, let items):
            PageList(start: start, items: items, page: page, zoom: zoom)
        case .table(let header, let sides, let rows):
            PageTable(rows: [header] + rows, sides: sides)
        case .image(let alt, let source):
            PageImage(alt: alt, image: PreviewImage(source: source, attachments: page.attachments), zoom: zoom)
        case .rule:
            Color.hairline.frame(height: 1)
        }
    }
}

private extension MarkdownBlock {
    var spaceAbove: Double {
        switch self {
        case .heading: Space.xxl
        case .rule: Space.xl
        case .list: Space.xs
        default: 0
        }
    }

    var spaceBelow: Double {
        switch self {
        case .heading: Space.sm
        case .rule: Space.xl
        default: Space.md
        }
    }
}

private struct PageText: View {
    let source: String
    let look: PageLook

    init(_ source: String, look: PageLook) {
        self.source = source
        self.look = look
    }

    var body: some View {
        Text(look.text(source))
            .text(look.size, line: look.line, look.weight)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct CodeBlock: View {
    let text: String

    var body: some View {
        ScrollView(.horizontal) {
            Text(text)
                .font(.code(13))
                .lineHeight(.exact(points: 20))
                .fixedSize()
                .padding(Space.md)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.field, in: .rect(cornerRadius: 8))
    }
}

private struct PageList: View {
    let start: Int?
    let items: [MarkdownBlock.ListItem]
    let page: Page
    let zoom: (LargePicture) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .top, spacing: 0) {
                    marker(of: item, at: index)
                        .frame(width: markerWidth, height: item.done == nil ? 24 : 20, alignment: item.done == nil ? .trailing : .leading)
                    VStack(alignment: .leading, spacing: 0) {
                        PageText(item.text, look: .body)
                        if let first = item.children.first {
                            PageBlocks(blocks: item.children, page: page, zoom: zoom)
                                .padding(.top, first.spaceAbove)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func marker(of item: MarkdownBlock.ListItem, at index: Int) -> some View {
        if let done = item.done {
            Toggle(name(of: item), isOn: Binding { done } set: { _ in page.onToggle?(item.line, item.text, done) })
                .toggleStyle(.checkbox)
                .labelsHidden()
                .tint(.accent)
                .disabled(page.onToggle == nil)
        } else {
            Text(start.map { "\($0 + index)." } ?? "•")
                .text(14, line: 24)
                .monospacedDigit()
                .fixedSize()
                .padding(.trailing, 6)
        }
    }

    private var markerWidth: Double {
        let digits = start.map { String($0 + items.count - 1).count } ?? 1
        return max(Space.xxl, Double(digits) * 9 + 10)
    }

    private func name(of item: MarkdownBlock.ListItem) -> String {
        String(MarkdownInline.attributed(item.text).characters)
    }
}

private struct PageTable: View {
    let rows: [[String]]
    let sides: [MarkdownBlock.ColumnAlignment]

    var body: some View {
        ScrollView(.horizontal) {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(rows.indices, id: \.self) { row in
                    GridRow {
                        ForEach(sides.indices, id: \.self) { column in
                            cell(rows[row][column], isHeader: row == 0, side: sides[column])
                        }
                    }
                }
            }
            .fixedSize()
            .overlay(alignment: .top) { Color.hairline.frame(height: 1) }
            .overlay(alignment: .leading) { Color.hairline.frame(width: 1) }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    private func cell(_ text: String, isHeader: Bool, side: MarkdownBlock.ColumnAlignment) -> some View {
        CellLayout(side: side) {
            PageText(text, look: isHeader ? .headerCell : .cell)
                .multilineTextAlignment(side == .leading ? .leading : side == .center ? .center : .trailing)
        }
        .background(isHeader ? Color.field : .clear)
        .overlay(alignment: .bottom) { Color.hairline.frame(height: 1) }
        .overlay(alignment: .trailing) { Color.hairline.frame(width: 1) }
    }
}

private struct CellLayout: Layout {
    let side: MarkdownBlock.ColumnAlignment

    private let maximumWidth = 320.0
    private let padding = CGSize(width: 12, height: 8)

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = textSize(subviews[0])
        return CGSize(
            width: max(size.width + padding.width * 2, proposal.replacingUnspecifiedDimensions(by: .zero).width),
            height: max(size.height + padding.height * 2, proposal.replacingUnspecifiedDimensions(by: .zero).height)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let size = textSize(subviews[0]), space = bounds.width - size.width - padding.width * 2
        let shift = side == .leading ? 0 : side == .center ? space / 2 : space
        subviews[0].place(
            at: CGPoint(x: bounds.minX + padding.width + shift, y: bounds.minY + padding.height), proposal: ProposedViewSize(size)
        )
    }

    private func textSize(_ text: LayoutSubview) -> CGSize {
        let ideal = text.sizeThatFits(.unspecified)
        return ideal.width > maximumWidth ? text.sizeThatFits(ProposedViewSize(width: maximumWidth, height: nil)) : ideal
    }
}

private struct PageImage: View {
    let alt: String
    let image: PreviewImage
    let zoom: (LargePicture) -> Void

    var body: some View {
        switch image {
        case .attachment(let file):
            FileImage(file: file, name: name ?? file.name) { zoom(LargePicture(file)) }
        case .web(let url):
            WebImage(url: url, alt: name, zoom: zoom)
        case .missing(let source):
            PageMessage("Image not found: \(source)")
        }
    }

    private var name: String? { alt.allSatisfy(\.isWhitespace) ? nil : alt }
}

private struct FileImage: View {
    let file: Attachment
    let name: String
    let open: () -> Void

    @State private var image: CGImage?
    @State private var isBroken = false

    var body: some View {
        ZStack(alignment: .leading) {
            if isBroken {
                PageMessage("This image cannot be read: \(file.name)")
            } else {
                PictureButton(image: image, name: name, action: open)
            }
        }
        .task(id: file.url) {
            let loaded = await Thumbnails.largeImage(at: file.url, longestSide: 2048)
            guard !Task.isCancelled else { return }
            image = loaded
            isBroken = loaded == nil
        }
    }
}

private struct WebImage: View {
    private struct Answer {
        let url: URL
        let content: (data: Data, image: CGImage)?
    }

    let url: URL
    let alt: String?
    let zoom: (LargePicture) -> Void

    @Environment(\.webImageLoader) private var loader
    @State private var answer: Answer?

    var body: some View {
        ZStack(alignment: .leading) {
            if let answer, answer.url == url {
                if let (data, image) = answer.content {
                    PictureButton(image: image, name: name) { zoom(LargePicture(name: name, source: .data(data))) }
                } else {
                    PageMessage("Image could not be loaded: \(url.absoluteString)")
                }
            } else {
                PagePlaceholder()
                    .accessibilityElement()
                    .accessibilityLabel("Loading image: \(alt ?? url.absoluteString)")
            }
        }
        .task(id: url) {
            guard answer?.url != url || answer?.content == nil else { return }
            let content = await content(of: url)
            guard !Task.isCancelled else { return }
            answer = Answer(url: url, content: content)
        }
    }

    private var name: String {
        let file = url.lastPathComponent
        return alt ?? (["", "/"].contains(file) ? url.absoluteString : file)
    }

    private func content(of url: URL) async -> (data: Data, image: CGImage)? {
        guard let data = try? await loader.data(url),
              let image = await Thumbnails.largeImage(in: data, longestSide: 2048) else { return nil }
        return (data, image)
    }
}

private struct PictureButton: View {
    let image: CGImage?
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if let image {
                PagePicture(image: Image(decorative: image, scale: 1))
            } else {
                PagePlaceholder()
            }
        }
        .buttonStyle(BareButtonStyle())
        .focusRing(radius: 8)
        .help("Show the image large")
        .accessibilityLabel(name)
    }
}

private struct PagePicture: View {
    let image: Image

    var body: some View {
        PictureLayout {
            image
                .resizable()
                .interpolation(.high)
                .clipShape(.rect(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.hairline) }
        }
    }
}

private struct PictureLayout: Layout {
    private let maximumHeight = 480.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(.unspecified)
        guard size.width > 0, size.height > 0 else { return .zero }
        let scale = min(1, (proposal.width ?? size.width) / size.width, maximumHeight / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

private struct PagePlaceholder: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(Color.field)
            .frame(height: 128)
    }
}

private struct PageMessage: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .text(14, line: 24)
            .foregroundStyle(Color.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
