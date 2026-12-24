import AppKit
import ChhokBoardKit
import Combine
import SwiftUI

struct LiveText<Content: View>: View {
    private let value: String
    private let isFocused: Bool
    private let send: (String, String) -> String?
    private let content: (Binding<String>, Binding<TextSelection?>) -> Content

    @Environment(\.undoManager) private var undoManager
    @State private var text: String
    @State private var selection: TextSelection?
    @State private var accepted: String
    @State private var first: String
    @State private var waiting: (old: String, new: String)?
    @State private var cursorMoves = 0

    init(
        value: String, isFocused: Bool, send: @escaping (_ text: String, _ first: String) -> String?,
        @ViewBuilder content: @escaping (Binding<String>, Binding<TextSelection?>) -> Content
    ) {
        self.value = value
        self.isFocused = isFocused
        self.send = send
        self.content = content
        _text = State(initialValue: value)
        _accepted = State(initialValue: value)
        _first = State(initialValue: value)
    }

    var body: some View {
        content(Binding { shownText } set: { type($0) }, $selection)
            .onChange(of: value) {
                if value != accepted { showValue() }
            }
            .onChange(of: text) { showWaiting() }
            .onChange(of: cursorMoves) { showWaiting() }
            .onReceive(Self.cursorMove) { _ in
                if waiting != nil, unfinished == nil { cursorMoves += 1 }
            }
            .onChange(of: isFocused) {
                if !isFocused { showValue() }
            }
    }

    private static var cursorMove: some Publisher<Notification, Never> {
        NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification).receive(on: DispatchQueue.main)
    }

    private var shownText: String {
        guard let unfinished, !unfinished.isFieldEditor else { return text }
        return unfinished.string
    }

    private var unfinished: NSTextView? {
        guard isFocused else { return nil }
        return NSApp.windows
            .compactMap { $0.isSheet ? nil : $0.firstResponder as? NSTextView }
            .first { $0.hasMarkedText() }
    }

    private func type(_ new: String) {
        guard new != text else { return }
        text = new
        if let (old, agent) = waiting { waiting = (new, TextPlace.merged(new, over: old, into: agent).text) }
        accepted = send(waiting?.new ?? new, first) ?? accepted
    }

    private func showValue() {
        accepted = value
        first = value
        guard unfinished == nil else {
            waiting = (text, value)
            return
        }
        waiting = nil
        guard text != value else { return }
        show(value, selection: isFocused ? selection?.offsets(in: text).map { TextPlace.moved($0, from: text, to: value) } : nil)
    }

    private func showWaiting() {
        guard let (old, new) = waiting, unfinished == nil else { return }
        waiting = nil
        show(new, selection: selection?.offsets(in: old).map { TextPlace.moved($0, from: old, to: new) })
    }

    private func show(_ new: String, selection range: Range<Int>?) {
        let new = NSString(string: new) as String
        selection = range.map { TextSelection(offsets: $0, in: new) }
        text = new
        undoManager?.removeAllActions()
    }
}

private extension TextSelection {
    init(offsets: Range<Int>, in text: String) {
        self.init(range: String.Index(utf16Offset: offsets.lowerBound, in: text)..<String.Index(utf16Offset: offsets.upperBound, in: text))
    }

    func offsets(in text: String) -> Range<Int>? {
        guard case .selection(let range) = indices, range.upperBound <= text.endIndex else { return nil }
        return range.lowerBound.utf16Offset(in: text)..<range.upperBound.utf16Offset(in: text)
    }
}
