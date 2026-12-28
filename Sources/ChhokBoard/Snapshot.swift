import AppKit
import ChhokBoardKit

enum Snapshot {
    private typealias WindowImage = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

    private struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    private static let scale = 2.0

    private static var size: CGSize { CGSize(width: width ?? 1472, height: height ?? 916) }

    static var folder: URL? {
        guard AppPaths.isTest else { return nil }
        return ProcessInfo.processInfo.environment["APP_SNAPSHOT"].map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    static var width: Double? {
        folder.flatMap { _ in ProcessInfo.processInfo.environment["APP_WIDTH"].flatMap(Double.init) }
    }

    static func opensPicker(of elements: NSDatePicker.ElementFlags) -> Bool {
        guard folder != nil else { return false }
        return ProcessInfo.processInfo.environment["APP_SCENE"] == (elements == .hourMinute ? "time-picker" : "day-picker")
    }

    static func reminders(for model: BoardModel) -> ReminderService? {
        guard folder != nil, ProcessInfo.processInfo.environment["APP_SCENE"] == "reminders-off" else { return nil }
        return ReminderService(model: model, isTest: false, center: { BlockedReminderCenter() })
    }

    static var settingsTab: SettingsTab? {
        guard folder != nil, let scene = ProcessInfo.processInfo.environment["APP_SCENE"] else { return nil }
        return scene.hasPrefix("settings-general") ? .general : scene.hasPrefix("settings-agents") ? .agents : nil
    }

    private static var height: Double? {
        ProcessInfo.processInfo.environment["APP_HEIGHT"].flatMap(Double.init)
    }

    static func run(in folder: URL, of model: BoardModel, state: WindowState) async {
        let name = ProcessInfo.processInfo.environment["APP_SCENE"] ?? "board"
        do {
            let window = try await window()
            await model.start()
            arrange(model, for: name)
            try await breakFiles(of: model, for: name)
            try await startConflict(in: model, state: state, for: name)
            if name == "drag-search" {
                for search in ["no such task", ""] {
                    try await Task.sleep(for: .milliseconds(500))
                    model.filter.search = search
                }
                try await Task.sleep(for: .milliseconds(500))
            }
            arrange(state.drag, for: name)
            if name.hasPrefix("calendar") {
                state.look = .calendar
                try await Task.sleep(for: .milliseconds(500))
            }
            if name == "calendar-drag" {
                state.drag.card = TaskKey(project: "chhok-board", id: "k7m2")
                state.drag.calendarPlace = Day("2026-12-29").map { .day($0) }
            }
            if name == "calendar-add" {
                if let day = Day("2026-12-16") { model.startQuickAdd(on: day, in: "chhok-board") }
                model.quickAdd?.title = "Buy milk"
            }
            state.showsNewProject = name == "new-project"
            let showsList = name.hasPrefix("problem-list")
            if name == "quick-add" {
                state.startQuickAdd(in: model)
                try await Task.sleep(for: .milliseconds(500))
                model.quickAdd?.title = "Show the due date in the list"
            }
            try await openSettings(for: name, of: model, state: state)
            if name.hasPrefix("attachments") { try await scrollPanel(of: window) }
            if ["preview", "write"].contains(name) { try await scrollPanel(of: window, to: 275) }
            if name == "preview-end" { try await scrollPanel(of: window) }
            if name == "write" { try putCursor(in: window) }
            if settingsTab != nil { try await openSettingsWindow(over: window) }
            for appearance in [Appearance.light, .dark] {
                NSApp.appearance = appearance.value
                if let notice = notice(for: name) { model.notice = notice }
                state.showsProblems = showsList
                let data = try await settledImage(of: window)
                if notice(for: name) != nil, model.notice == nil { throw Failure(description: "no notice") }
                if state.showsNewProject || state.showsProjectSettings || state.comparedTask != nil, window.attachedSheet == nil { throw Failure(description: "no sheet") }
                if state.showsIconPicker, popover(of: window) == nil { throw Failure(description: "no popover") }
                if name.hasSuffix("-picker"), popover(of: window) == nil { throw Failure(description: "no picker") }
                if showsList, popover(of: window) == nil { throw Failure(description: "no list") }
                try data.write(to: folder.appending(path: "\(name)-\(appearance.rawValue).png"))
            }
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("snapshot \(name): \(error)\n".utf8))
            exit(1)
        }
    }

    private static func arrange(_ model: BoardModel, for scene: String) {
        switch scene {
        case "task", "task-narrow", "day-picker", "time-picker", "calendar-task", "calendar-narrow", "reminders-off", "folder-gone", "folder-gone-edit":
            let shown = TaskKey(project: "chhok-board", id: "w3f6")
            if model.tasks[shown] != nil { model.openTask = shown }
        case "attachments-none", "attachments-one", "attachments-many", "preview", "preview-end", "preview-wide",
             "preview-narrow", "write":
            model.openTask = TaskKey(project: "chhok-board", id: "w3f6")
        case "task-long":
            model.openTask = model.tasks.keys.first
        case "all", "all-narrow":
            model.page = .all
        case "filter":
            model.filter = BoardFilter(search: "file", priority: .high, tag: "Files")
        case "narrow-tag":
            model.filter.tag = model.allTags.first
        case "no-result":
            model.page = .all
            model.filter.search = "no such task"
        default:
            break
        }
    }

    private static func openSettings(for scene: String, of model: BoardModel, state: WindowState) async throws {
        if scene == "add-status", case .project(let project) = model.page {
            state.newStatus = NewStatus(project: project, name: "done", error: StatusError.duplicateName.localizedDescription)
        }
        state.showsIconPicker = scene == "icon-picker"
        state.showsProjectSettings = scene.hasPrefix("project-settings")
        guard state.showsProjectSettings, case .project(let project) = model.page else { return }
        try await Task.sleep(for: .milliseconds(500))
        if scene == "project-settings-remove", state.statusRemoval.start(model.statusID(of: "To Do", in: project)) {
            state.statusRemoval.finishCheck(asks: true)
        }
        do {
            switch scene {
            case "project-settings-empty": try await model.renameStatus("To Do", to: " ", in: project)
            case "project-settings-duplicate": try await model.renameStatus("To Do", to: "done", in: project)
            case "project-settings-character": try await model.renameStatus("To Do", to: "To | Do", in: project)
            case "project-settings-last-open":
                try await model.editProject(project) { project in
                    for status in project.statuses { try project.setClosed(true, for: status.name) }
                }
            case "project-settings-last-closed":
                try await model.editProject(project) { try $0.setClosed(false, for: "Done") }
            default: break
            }
        } catch {
            model.actionError = error.localizedDescription
        }
    }

    private static func putCursor(in window: NSWindow) throws {
        var views = window.contentView.map { [$0] } ?? []
        while let view = views.popLast() {
            if let editor = view as? MarkdownTextView {
                window.makeFirstResponder(editor)
                let word = (editor.string as NSString).range(of: "top**")
                return editor.setSelectedRange(NSRange(location: word.location, length: 0))
            }
            views += view.subviews
        }
        throw Failure(description: "no editor")
    }

    private static func scrollPanel(of window: NSWindow, to place: Double = .infinity) async throws {
        try await Task.sleep(for: .seconds(1))
        var views = window.contentView.map { [$0] } ?? []
        while let view = views.popLast() {
            if view is LiveTextView, let scroll = view.enclosingScrollView, let content = scroll.documentView {
                let end = max(content.frame.height - scroll.contentView.bounds.height, 0)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: min(place, end)))
                return scroll.reflectScrolledClipView(scroll.contentView)
            }
            views += view.subviews
        }
        throw Failure(description: "no task panel")
    }

    private static func openSettingsWindow(over window: NSWindow) async throws {
        guard let menu = NSApp.mainMenu?.items.first?.submenu,
              let index = menu.items.firstIndex(where: { $0.keyEquivalent == "," })
        else { throw Failure(description: "no menu item for the settings") }
        menu.performActionForItem(at: index)
        for _ in 0..<50 {
            if let settings = settingsWindow {
                settings.setFrameOrigin(CGPoint(
                    x: window.frame.midX - settings.frame.width / 2, y: window.frame.midY - settings.frame.height / 2
                ))
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Failure(description: "no settings window")
    }

    private static var settingsWindow: NSWindow? {
        guard settingsTab != nil else { return nil }
        return NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue.contains("Settings") == true }
    }

    private static func popover(of window: NSWindow) -> NSWindow? {
        window.childWindows?.first { $0.isVisible }
    }

    private static func notice(for scene: String) -> Notice? {
        switch scene {
        case "trash", "trash-narrow": Notice(text: "Task moved to the Trash") {}
        case "trash-failed": Notice(text: "The task was not moved to the Trash, because its last changes are not saved")
        default: nil
        }
    }

    private static func breakFiles(of model: BoardModel, for scene: String) async throws {
        let root = AppPaths.root
        switch scene {
        case "folder-gone", "folder-gone-edit":
            try FileManager.default.moveItem(at: root, to: root.deletingLastPathComponent().appending(path: "\(scene)-away"))
            if scene == "folder-gone-edit", let openTask = model.openTask {
                model.setTitle("Card jumps to the top", for: openTask)
                await model.flush()
            }
            await model.reload()
        case "all-broken":
            model.page = .all
            model.openTask = TaskKey(project: "chhok-board", id: "w3f6")
            try Data("---\nname: Ch".utf8).write(to: root.appending(path: "chhok-board/project.md"))
            await model.reload()
        default:
            break
        }
    }

    private static func startConflict(in model: BoardModel, state: WindowState, for scene: String) async throws {
        guard scene.hasPrefix("conflict") || scene == "preview-conflict" else { return }
        let key = TaskKey(project: "chhok-board", id: "b5n8")
        guard let task = model.tasks[key] else { throw Failure(description: "no task") }
        let isShort = ["conflict", "preview-conflict"].contains(scene)
        let more = scene == "conflict-long" ? String(repeating: "\nRead the file again before each write.\n", count: 40) : ""
        var theirs = task
        theirs.description = "Compare each field with the last git commit.\n\nAsk when the same field changed on **both** sides. Add a test for `updated` times.\n" + more
        let page = "## Plan\n\nCompare each field with the **last** commit in `GitHistory`.\n\n| Side | Result |\n|---|:-:|\n| Agent | Merged |\n\n- [x] Read the file again\n"
        if scene == "preview-conflict" { theirs.description = page + "- [ ] Ask the person\n\n> Agents do not close tasks.\n" }
        if !isShort, more.isEmpty { theirs.title = "Merge the changes of two agents" }
        _ = try await BoardDisk(root: AppPaths.root).save(theirs, base: task, in: key.project)
        model.edit(key) {
            if !isShort, more.isEmpty { $0.title = "Merge changes from you and an agent" }
            $0.description = task.description + "\nShow both versions side by side.\n" + more
            if scene == "preview-conflict" { $0.description = page + "- [ ] Show both versions side by side\n" }
        }
        await model.flush()
        guard model.conflicts[key] != nil else { throw Failure(description: "no conflict") }
        model.openTask = key
        if scene != "conflict-panel" { state.comparedTask = key }
    }

    private static func arrange(_ drag: CardDrag, for scene: String) {
        switch scene {
        case "drag", "drag-empty", "drag-search":
            drag.place = CardDrag.Place(status: "In Progress", y: 320)
        case "drag-end":
            drag.place = CardDrag.Place(status: "Done", y: .greatestFiniteMagnitude)
        default:
            return
        }
        drag.card = TaskKey(project: "chhok-board", id: "k7m2")
    }

    private static func window() async throws -> NSWindow {
        guard let screen = NSScreen.screens.first(where: { $0.backingScaleFactor == scale }) else {
            throw Failure(description: "no screen has scale \(Int(scale))")
        }
        for _ in 0..<50 {
            if let window = NSApp.windows.first(where: \.canBecomeMain) {
                window.setFrameAutosaveName("")
                window.setFrame(CGRect(origin: screen.visibleFrame.origin, size: size), display: true)
                window.orderFrontRegardless()
                guard window.frame.size == size else { throw Failure(description: "the window is \(window.frame.size)") }
                return window
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw Failure(description: "no window")
    }

    private static func settledImage(of window: NSWindow) async throws -> Data {
        try await Task.sleep(for: .seconds(1))
        var last: NSBitmapImageRep?
        for _ in 0..<40 {
            let next = image(of: window)
            if let next, let last, !Thumbnails.isLoading, isSame(next, last),
               let data = next.representation(using: .png, properties: [:]) { return data }
            last = next
            try await Task.sleep(for: .milliseconds(300))
        }
        throw Failure(description: last == nil ? "macOS gives no full-size image of the window" : "the window does not stop to change")
    }

    private static func isSame(_ first: NSBitmapImageRep, _ second: NSBitmapImageRep) -> Bool {
        let count = first.bytesPerPlane
        guard count == second.bytesPerPlane, let old = first.bitmapData, let new = second.bitmapData else { return false }
        return (0..<count).allSatisfy { abs(Int(old[$0]) - Int(new[$0])) <= 2 }
    }

    private static func image(of window: NSWindow) -> NSBitmapImageRep? {
        guard let sheet = window.attachedSheet ?? popover(of: window) ?? settingsWindow else { return picture(of: window) }
        guard let back = picture(of: window)?.cgImage, let front = picture(of: sheet)?.cgImage,
              let context = CGContext(
                  data: nil, width: back.width, height: back.height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: back.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        let corner = CGPoint(
            x: (sheet.frame.minX - window.frame.minX) * scale, y: (sheet.frame.minY - window.frame.minY) * scale
        )
        context.draw(back, in: CGRect(x: 0, y: 0, width: back.width, height: back.height))
        context.draw(front, in: CGRect(origin: corner, size: CGSize(width: front.width, height: front.height)))
        return context.makeImage().map { NSBitmapImageRep(cgImage: $0) }
    }

    private static func picture(of window: NSWindow) -> NSBitmapImageRep? {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let create = unsafeBitCast(symbol, to: WindowImage.self)
        let onlyThisWindow: UInt32 = 1 << 3
        let withoutShadowAtBestResolution: UInt32 = 1 << 0 | 1 << 3
        guard let image = create(.null, onlyThisWindow, UInt32(window.windowNumber), withoutShadowAtBestResolution) else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: image.takeRetainedValue())
        return bitmap.pixelsWide == Int(window.frame.width * scale) ? bitmap : nil
    }
}

private final class BlockedReminderCenter: ReminderCenter {
    func pending() async -> [String: Reminder?] { [:] }
    func change(removing ids: [String], adding reminders: [Reminder]) async {}
    func askForPermission() async {}
    func permission() async -> ReminderPermission { .off }
}
