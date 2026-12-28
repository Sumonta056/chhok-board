import AppKit
import ChhokBoardKit
import SwiftUI

enum LiveTextKind {
    case title, tags, item, editor

    var field: TaskField {
        switch self {
        case .title: .title
        case .tags: .tags
        case .item: .checklist
        case .editor: .description
        }
    }

    var isField: Bool { self != .editor }
    var padding: Double { isField ? 2 : 5 }
    var lineHeight: Double { isField ? 0 : 24 }
    var lift: Double { isField ? 0 : 3 }
    var minHeight: Double { isField ? 0 : 216 }

    var font: NSFont {
        let (name, size) = self == .title ? ("AvenirNext-DemiBold", 20.0) : ("AvenirNext-Medium", 14.0)
        return NSFont(name: name, size: size) ?? .systemFont(ofSize: size)
    }

    var hint: NSAttributedString? {
        switch self {
        case .title: NSAttributedString(string: "Title", attributes: [.font: font, .foregroundColor: NSColor.placeholderTextColor])
        case .tags: NSAttributedString(string: "Bug, Design", attributes: [.font: font, .foregroundColor: NSColor(.muted)])
        case .item: NSAttributedString(string: "New item", attributes: [.font: font, .foregroundColor: NSColor(.muted)])
        case .editor: nil
        }
    }

    var paragraph: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        return style
    }

    var attributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: NSColor(.ink), .paragraphStyle: paragraph]
    }
}

struct LiveTextField: NSViewRepresentable {
    let name: String
    let kind: LiveTextKind
    let value: String
    @Binding var isFocused: Bool
    let newest: () -> String?
    let send: (_ text: String, _ first: String) -> Void
    var isMuted = false
    var wantsFocus = false
    var focusTaken: () -> Void = {}
    var item: UUID?
    var letterEnded: () -> Void = {}
    var handles: (Selector) -> Bool = { _ in false }
    var page: LivePage?

    func makeNSView(context: Context) -> LiveTextView {
        guard kind == .editor else { return LiveTextView(value, name: name, kind: kind) }
        return MarkdownTextView(value, name: name, kind: kind)
    }

    func updateNSView(_ view: LiveTextView, context: Context) {
        view.newest = newest
        view.send = send
        view.focusChanged = { [$isFocused] in $isFocused.wrappedValue = $0 }
        let isEnabled = context.environment.isEnabled
        if view.isEditable != isEnabled { view.isEditable = isEnabled }
        view.handles = handles
        view.isMuted = isMuted
        view.item = item
        view.letterEnded = letterEnded
        view.fileDrop = context.environment.fileDrop
        if view.accessibilityLabel() != name { view.setAccessibilityLabel(name) }
        view.focusTaken = focusTaken
        view.wantsFocus = wantsFocus
        view.showNewest()
        if let page, let view = view as? MarkdownTextView {
            view.show(page, loader: context.environment.webImageLoader)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: LiveTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? view.frame.width
        return CGSize(width: width, height: view.height(width: width > 0 && width.isFinite ? width : view.frame.width))
    }

    static func dismantleNSView(_ view: LiveTextView, coordinator: Void) {
        view.finishLetter()
    }
}
