import AppKit
@testable import ChhokBoard

final class TestApplication: NSApplication {
    private static let root = FileManager.default.temporaryDirectory.appending(path: "ChhokBoardTests-app-\(UUID().uuidString)")

    private var launched: AppDelegate?
    var testWindow: NSWindow?
    var closeAnswers: [Bool] = []
    var alerts = 0

    static func start() -> TestApplication? {
        setenv("APP_ROOT", root.path, 1)
        unsetenv("APP_SNAPSHOT")
        guard AppPaths.root.path == root.path, let app = shared as? TestApplication else { return nil }
        app.setActivationPolicy(.prohibited)
        guard app.launched == nil else { return app }
        let delegate = AppDelegate()
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        app.launched = delegate
        return app
    }

    override var keyWindow: NSWindow? { testWindow }

    override var mainWindow: NSWindow? { testWindow }

    override var isFullKeyboardAccessEnabled: Bool { false }

    override func reply(toApplicationShouldTerminate shouldTerminate: Bool) {
        closeAnswers.append(shouldTerminate)
    }

    override func terminate(_ sender: Any?) {}

    override func activate() {}

    override func runModal(for window: NSWindow) -> NSApplication.ModalResponse {
        alerts += 1
        return .alertSecondButtonReturn
    }
}
