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

    var body: some Scene {
        Window("Chhok Board", id: "main") {
            WindowContent()
                .environment(delegate.model)
                .environment(delegate.window)
                .defaultAppStorage(AppPaths.defaults)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1472, height: 916)
        .commands { AppearanceCommands() }
        .restorationBehavior(AppPaths.isTest ? .disabled : .automatic)
        .commands { ProjectCommands(window: delegate.window, model: delegate.model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = BoardModel(disk: BoardDisk(root: AppPaths.root))
    let window = WindowState()

    func applicationWillFinishLaunching(_ notification: Notification) {
        if Snapshot.folder != nil { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        FieldUndo.shared.start()
        if let folder = Snapshot.folder { Task { await Snapshot.run(in: folder, of: model, state: self.window) } }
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
