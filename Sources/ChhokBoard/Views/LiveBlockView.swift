import AppKit
import ChhokBoardKit
import SwiftUI

struct LivePage {
    let attachments: [Attachment]
    let zoom: (LargePicture) -> Void
}

final class LiveBlockView: NSView {
    enum Content: Equatable {
        case block(MarkdownBlock), box(Bool, name: String)
    }

    let content: Content
    var pressed: (NSEvent) -> Void = { _ in }
    var resized: () -> Void = {}

    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    private let page: (Double) -> AnyView
    private var measured: (width: Double, size: CGSize)?

    init(_ content: Content, page: @escaping (Double) -> AnyView) {
        self.content = content
        self.page = page
        super.init(frame: .zero)
        host.safeAreaRegions = []
        host.autoresizingMask = [.width, .height]
        addSubview(host)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    var isBox: Bool {
        if case .box = content { true } else { false }
    }

    private var isImage: Bool {
        if case .block(.image) = content { true } else { false }
    }

    func size(width: Double) -> CGSize {
        if let measured, measured.width == width { return measured.size }
        host.rootView = AnyView(
            page(width)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { [weak self] in self?.changeHeight(to: $0) }
        )
        let size = host.fittingSize
        measured = (width, size)
        return size
    }

    private func changeHeight(to height: Double) {
        guard let old = measured, abs(old.size.height - height) > 0.5 else { return }
        DispatchQueue.main.async {
            guard self.measured?.size == old.size else { return }
            self.measured = nil
            self.resized()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        let event = NSApp.currentEvent
        let passes = isBox || event?.type == .scrollWheel || isImage && event?.type == .leftMouseDown && event?.clickCount == 2
        return passes ? hit : self
    }

    override func mouseDown(with event: NSEvent) {
        pressed(event)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: isBox ? .arrow : .iBeam)
    }
}
