import AppKit
@testable import ChhokBoard
import ObjectiveC
import Testing

final class FakeClipboard {
    private typealias Make = @convention(c) (AnyClass, Selector) -> NSPasteboard

    private static var current: NSPasteboard?

    private static let isInstalled: Bool = {
        let selector = NSSelectorFromString("generalPasteboard")
        guard let method = class_getClassMethod(NSPasteboard.self, selector) else { return false }
        let system = unsafeBitCast(method_getImplementation(method), to: Make.self)
        let make: @convention(block) (AnyClass) -> NSPasteboard = { current ?? system($0, selector) }
        let new = imp_implementationWithBlock(make)
        method_setImplementation(method, new)
        return method_getImplementation(method) == new
    }()

    private let pasteboard = NSPasteboard.withUniqueName()

    init(_ item: NSPasteboardItem) throws {
        try #require(Self.isInstalled)
        Self.current = pasteboard
        try #require(NSPasteboard.general.name == pasteboard.name, "The real clipboard is not replaced")
        pasteboard.clearContents()
        try #require(pasteboard.writeObjects([item]))
    }

    func end() {
        Self.current = nil
        pasteboard.releaseGlobally()
    }
}

final class FakeDrag: NSObject, NSDraggingInfo {
    private typealias Make = @convention(c) (AnyClass, Selector, NSString) -> NSPasteboard

    private static var current: NSPasteboard?

    private static let isInstalled: Bool = {
        let selector = NSSelectorFromString("pasteboardWithName:")
        guard let method = class_getClassMethod(NSPasteboard.self, selector) else { return false }
        let system = unsafeBitCast(method_getImplementation(method), to: Make.self)
        let make: @convention(block) (AnyClass, NSString) -> NSPasteboard = { type, name in
            if name as String == NSPasteboard.Name.drag.rawValue, let current { return current }
            return system(type, selector, name)
        }
        let new = imp_implementationWithBlock(make)
        method_setImplementation(method, new)
        return method_getImplementation(method) == new
    }()

    private let pasteboard = NSPasteboard.withUniqueName()
    private let window: NSWindow
    private let place: NSPoint

    init(_ item: NSPasteboardItem, over view: NSView) throws {
        window = try #require(view.window)
        place = view.convert(NSPoint(x: 30, y: 10), to: nil)
        super.init()
        pasteboard.clearContents()
        try #require(pasteboard.writeObjects([item]))
        try #require(Self.isInstalled)
        Self.current = pasteboard
        try #require(NSPasteboard(name: .drag).name == pasteboard.name, "The real drag pasteboard is not replaced")
    }

    func end() {
        Self.current = nil
        pasteboard.releaseGlobally()
    }

    func drop() throws {
        let content = try #require(window.contentView)
        let target = destination(in: content)
        guard let target, target.draggingEntered(self) != [] else { return }
        guard target.draggingUpdated(self) != [], target.prepareForDragOperation(self) else {
            target.draggingExited(self)
            return
        }
        if target.performDragOperation(self) { target.concludeDragOperation(self) }
    }

    private func destination(in view: NSView) -> NSView? {
        guard !view.isHidden, view.convert(view.bounds, to: nil).contains(place) else { return nil }
        for child in view.subviews.reversed() {
            if let found = destination(in: child) { return found }
        }
        return pasteboard.availableType(from: view.registeredDraggedTypes) == nil ? nil : view
    }

    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .generic, .link] }
    var draggingLocation: NSPoint { place }
    var draggedImageLocation: NSPoint { place }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { nil }
    let draggingSequenceNumber = Int.random(in: 1...1_000_000)
    var draggingFormation = NSDraggingFormation.default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }

    func slideDraggedImage(to screenPoint: NSPoint) {}

    nonisolated override func namesOfPromisedFilesDropped(atDestination dropDestination: URL) -> [String]? { nil }

    func enumerateDraggingItems(
        options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
        searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
    ) {}

    func resetSpringLoading() {}
}
