import AppKit
import ChhokBoardKit
import Combine
import SwiftUI

struct LiveText<Content: View>: View {
    private let value: String
    private let isFocused: Bool
    private let newest: () -> String?
    private let send: (String, String) -> Void
    private let content: (Binding<String>) -> Content

    @Environment(\.undoManager) private var undoManager
    @State private var typed: TypedText
    @State private var first: String
    @State private var anchor = NSView()

    init(
        value: String, isFocused: Bool, newest: @escaping () -> String?, send: @escaping (_ text: String, _ first: String) -> Void,
        @ViewBuilder content: @escaping (Binding<String>) -> Content
    ) {
        self.value = value
        self.isFocused = isFocused
        self.newest = newest
        self.send = send
        self.content = content
        _typed = State(initialValue: TypedText(value))
        _first = State(initialValue: value)
    }

    var body: some View {
        content(Binding { unfinished?.string ?? typed.text } set: { type($0) })
            .background(Anchor(view: anchor))
            .onChange(of: value) { showNewest() }
            .onReceive(Self.cursorMove) { move in
                if let editor, editor === move.object as? NSTextView { showNewest() }
            }
            .onChange(of: isFocused) {
                if !isFocused { leave() }
            }
    }

    private static var cursorMove: some Publisher<Notification, Never> {
        NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification).receive(on: DispatchQueue.main)
    }

    private var editor: NSTextView? {
        guard let editor = anchor.window?.firstResponder as? NSTextView else { return nil }
        let top = NSPoint(x: editor.bounds.midX, y: editor.bounds.minY + 1)
        return anchor.bounds.contains(anchor.convert(top, from: editor)) ? editor : nil
    }

    private var unfinished: NSTextView? {
        editor.flatMap { $0.hasMarkedText() ? $0 : nil }
    }

    private func type(_ new: String) {
        guard new != typed.text else { return }
        typed.type(new, newest: newest() ?? value) {
            send($0, first)
            return newest()
        }
    }

    private func showNewest() {
        let view = editor?.string ?? typed.text
        guard let new = typed.show(newest() ?? value, over: view, isUnfinished: unfinished != nil) else { return }
        first = new
        editor?.show(new)
        undoManager?.removeAllActions()
    }

    private func leave() {
        showNewest()
        first = newest() ?? value
        guard typed.text != first else { return }
        if typed.text.contains("\r\n") { undoManager?.removeAllActions() }
        typed = TypedText(first)
    }
}

private struct Anchor: NSViewRepresentable {
    let view: NSView

    func makeNSView(context: Context) -> NSView { view }

    func updateNSView(_ view: NSView, context: Context) {}
}

private extension NSTextView {
    func show(_ new: String) {
        let selected = selectedRange()
        let place = TextPlace.moved(selected.location..<NSMaxRange(selected), from: string, to: new)
        string = new
        didChangeText()
        undoManager?.removeAllActions()
        setSelectedRange(NSRange(location: place.lowerBound, length: place.count))
    }
}
