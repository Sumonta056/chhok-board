import ChhokBoardKit
import SwiftUI

enum Appearance: String {
    case light, dark, system

    static let key = "appearance"

    var value: NSAppearance? {
        switch self {
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        case .system: nil
        }
    }
}

@main
struct ChhokBoardApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        let _ = delegate.window.openMain = { openWindow(id: "main") }
        Window("Chhok Board", id: "main") {
            WindowContent()
                .environment(delegate.model)
                .environment(delegate.window)
                .environment(delegate.reminders)
                .defaultAppStorage(AppPaths.defaults)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1472, height: 916)
        .commands { AppearanceCommands() }
        .restorationBehavior(AppPaths.isTest ? .disabled : .automatic)
        .commands { ProjectCommands(window: delegate.window, model: delegate.model) }
        .commands { TrashCommands(model: delegate.model) }
        Settings { SettingsView() }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = BoardModel(
        disk: BoardDisk(root: AppPaths.root), history: AppPaths.hasHistory ? GitHistory(root: AppPaths.root) : nil
    )
    let window = WindowState()
    lazy var reminders = Snapshot.reminders(for: model) ?? ReminderService(model: model)
    private var closeTimer: Timer?
    private var closeAttempt = 0

    func applicationWillFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [
            "NSAutomaticQuoteSubstitutionEnabled": false, "NSAutomaticDashSubstitutionEnabled": false,
        ])
        model.numbersTasks = true
        if AppPaths.isTest { NSWindow.forgetFrames() }
        if Snapshot.folder != nil { NSApp.setActivationPolicy(.accessory) }
        reminders.showWindow = { [window] in window.show() }
        reminders.start()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await reminders.updatePermission() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        FieldUndo.shared.start()
        BoardFocus.shared.start()
        if let folder = Snapshot.folder {
            Task { await Snapshot.run(in: folder, of: model, state: self.window) }
        } else {
            NSApp.windows.first { $0.identifier?.rawValue == "main" }?.fillScreen()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        LiveTextView.finishLetter()
        guard model.hasUnfinishedWork || reminders.canPlan else { return .terminateNow }
        guard closeTimer == nil else { return .terminateLater }
        closeAttempt += 1
        let attempt = closeAttempt
        let timer = Timer(timeInterval: 5, repeats: false) { _ in
            MainActor.assumeIsolated { self.finishClose(attempt) }
        }
        closeTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        finishWork(for: attempt, until: .now + .seconds(3.5))
        return .terminateLater
    }

    private func finishWork(for attempt: Int, until end: ContinuousClock.Instant) {
        Task {
            await model.finishWork()
            await reminders.finish(within: end - .now)
            await model.finishWork()
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { self.closeOrContinue(attempt, until: end) }
            }
        }
    }

    private func closeOrContinue(_ attempt: Int, until end: ContinuousClock.Instant) {
        guard attempt == closeAttempt, closeTimer?.isValid == true else { return }
        LiveTextView.finishLetter()
        let hasNewWork = model.hasUnfinishedWork && !model.waitsOnlyForHistory && model.saveError == nil
        if hasNewWork || (reminders.needsPlan && .now < end) {
            finishWork(for: attempt, until: end)
        } else {
            finishClose(attempt)
        }
    }

    private func finishClose(_ attempt: Int) {
        guard attempt == closeAttempt, let closeTimer, closeTimer.isValid else { return }
        closeTimer.invalidate()
        let closes = !model.hasUnfinishedWork || confirmsClose()
        self.closeTimer = nil
        if !closes { NSApp.windows.first { $0.identifier?.rawValue == "main" }?.makeKeyAndOrderFront(nil) }
        NSApp.reply(toApplicationShouldTerminate: closes)
    }

    private func confirmsClose() -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Close without saving?"
        alert.informativeText = model.saveError ?? "The disk does not answer. Your last changes are not saved."
        if model.waitsOnlyForHistory {
            alert.messageText = "Close before both versions are kept?"
            alert.informativeText = "You and an agent changed the same task, and git has not saved both versions in the history. If you close now, one version can be lost. Keep the app open and close it again later to try again."
        } else if !model.hasUnsavedEdits, model.isChangingProject {
            alert.messageText = "Close before the project is changed?"
            alert.informativeText = "The disk does not answer. The app still changes the project, so some of its tasks can have the old status."
        } else if !model.hasUnsavedEdits, model.isAnswering {
            alert.messageText = "Close before your answer is saved?"
            alert.informativeText = "The disk does not answer. If you close now, the file can keep the version on disk. "
                + (model.hasUnkeptVersions ? "Git has not saved your version in the history." : "Your version is in the git history.")
        } else if !model.hasUnsavedEdits, !model.isMovingTask {
            alert.messageText = "Close before the attachment is ready?"
            alert.informativeText = "The disk does not answer. The app still adds, removes or restores an attachment, so its file can be missing."
        } else if !model.hasUnsavedEdits {
            alert.messageText = "Close before the task is moved?"
            alert.informativeText = "The disk does not answer. The app still moves a task to or from the Trash, so its file and its attachments can be in different places."
        }
        alert.addButton(withTitle: "Keep open")
        alert.addButton(withTitle: "Close").hasDestructiveAction = true
        NSApp.activate()
        return alert.runModal() == .alertSecondButtonReturn
    }
}

private extension NSWindow {
    func fillScreen() {
        guard let screen = screen ?? .main else { return }
        setFrame(screen.visibleFrame, display: true)
    }

    static func forgetFrames() {
        let answer: @convention(block) (NSWindow, NSString) -> Bool = { _, _ in true }
        guard let method = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.setFrameAutosaveName)) else { return }
        method_setImplementation(method, imp_implementationWithBlock(answer))
    }
}

private struct WindowContent: View {
    @AppStorage(Appearance.key) private var appearance = Appearance.light
    @State private var titleBar = 0.0

    var body: some View {
        RootView()
            .frame(minWidth: Snapshot.width ?? 900, maxWidth: .infinity, minHeight: 560 - titleBar, maxHeight: .infinity)
            .ignoresSafeArea()
            .onGeometryChange(for: Double.self) { $0.safeAreaInsets.top } action: { titleBar = $0 }
            .onChange(of: appearance, initial: true) { NSApp.appearance = appearance.value }
    }
}
