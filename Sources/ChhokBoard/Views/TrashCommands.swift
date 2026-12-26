import AppKit
import ChhokBoardKit
import SwiftUI

struct TrashCommands: Commands {
    let model: BoardModel

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Move to Trash", action: moveToTrash)
                .keyboardShortcut(.delete)
                .disabled(BoardFocus.shared.isOutsideBoard || key == nil)
        }
    }

    private var key: TaskKey? {
        Self.task(focusedCard: BoardFocus.shared.card, in: model)
    }

    static func task(focusedCard: TaskKey?, in model: BoardModel) -> TaskKey? {
        [focusedCard, model.openTask].lazy.compactMap(\.self).first { model.tasks[$0] != nil }
    }

    private func moveToTrash() {
        let window = NSApp.keyWindow
        let press = NSApp.currentEvent.flatMap { $0.type == .keyDown ? $0 : nil }
        guard !BoardFocus.shared.isOff(in: window) else {
            if let press { (window?.firstResponder as? NSText)?.keyDown(with: press) }
            return
        }
        guard press?.isARepeat != true, let key else { return }
        model.finishLetterAndTrash(key)
    }
}

extension BoardModel {
    func finishLetterAndTrash(_ key: TaskKey) {
        LiveTextView.finishLetter()
        Task { await trash(key) }
    }
}

@Observable
final class BoardFocus {
    static let shared = BoardFocus()

    var card: TaskKey?
    private(set) var isOutsideBoard = true
    @ObservationIgnored private var responder: NSKeyValueObservation?
    @ObservationIgnored private var clicks: Any?
    @ObservationIgnored private var isPaused = false

    func leave(_ fields: [TaskField]) {
        for window in NSApp.windows {
            let field = (window.firstResponder as? LiveTextView)?.field ?? (window.firstResponder is NSDatePicker ? .due : nil)
            guard let field, fields.contains(field) else { continue }
            pause()
            window.makeFirstResponder(nil)
        }
    }

    private func pause() {
        isPaused = true
        isOutsideBoard = true
        guard clicks == nil else { return }
        clicks = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { click in
            MainActor.assumeIsolated { self.resume() }
            return click
        }
    }

    func isOff(in window: NSWindow?) -> Bool {
        isPaused || Self.isOutsideBoard(window)
    }

    private func resume() {
        isPaused = false
        clicks.map(NSEvent.removeMonitor)
        clicks = nil
        if let window = NSApp.keyWindow { update(window) }
    }

    func start() {
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { self.watch(NSApp.keyWindow) }
        }
    }

    static func isOutsideBoard(_ window: NSWindow?) -> Bool {
        guard let window, window.identifier?.rawValue == "main" else { return true }
        return window.firstResponder is NSText || window.firstResponder is NSDatePicker
    }

    private func watch(_ window: NSWindow?) {
        responder = window?.observe(\.firstResponder, options: .initial) { window, _ in
            MainActor.assumeIsolated { self.update(window) }
        }
    }

    private func update(_ window: NSWindow) {
        if isPaused, window.identifier?.rawValue == "main", window.firstResponder !== window { return resume() }
        let isOutside = isOff(in: window)
        if isOutsideBoard != isOutside { isOutsideBoard = isOutside }
    }
}

private struct ReportsFocus: ViewModifier {
    let key: TaskKey
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .onChange(of: isFocused) { report(isFocused) }
            .onDisappear { report(false) }
    }

    private func report(_ isFocused: Bool) {
        if isFocused {
            BoardFocus.shared.card = key
        } else if BoardFocus.shared.card == key {
            BoardFocus.shared.card = nil
        }
    }
}

extension View {
    func reportsFocus(of key: TaskKey) -> some View {
        modifier(ReportsFocus(key: key))
    }
}
