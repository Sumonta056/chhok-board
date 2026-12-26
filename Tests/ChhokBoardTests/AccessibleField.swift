import AppKit
@testable import ChhokBoard
import Testing

struct AccessibleField: Equatable {
    let role: String?
    let label: String?
    let value: String?
    let hint: String?
}

extension TestApplication {
    func setAccessibility(_ isOn: Bool) {
        _ = perform(
            NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: NSNumber(value: isOn), with: "AXEnhancedUserInterface"
        )
    }
}

extension Panel {
    func isEnabled(button name: String) -> Bool? {
        button(name).map { Self.ask($0, "isAccessibilityEnabled") }
    }

    func press(button name: String) -> Bool {
        button(name).map { Self.ask($0, "accessibilityPerformPress") } ?? false
    }

    private func button(_ name: String, in shown: NSWindow? = nil) -> NSObject? {
        (shown ?? window).contentView.flatMap { content in
            Self.elements(in: content).first { Self.text($0, "Role") == "AXButton" && [Self.text($0, "Label"), Self.text($0, "Title")].contains(name) }
        }
    }

    static func ask(_ element: NSObject, _ name: String) -> Bool {
        typealias Question = @convention(c) (NSObject, Selector) -> Bool
        let selector = NSSelectorFromString(name)
        guard element.responds(to: selector) else { return false }
        return unsafeBitCast(element.method(for: selector), to: Question.self)(element, selector)
    }

    func accessibleFields() -> [AccessibleField] {
        guard let content = window.contentView, let panel = Self.elements(in: content).first(where: { Self.text($0, "Label") == "Task" })
        else { return [] }
        return Self.elements(in: panel)
            .filter { ["AXTextField", "AXTextArea"].contains(Self.text($0, "Role")) }
            .map {
                AccessibleField(
                    role: Self.text($0, "Role"), label: Self.text($0, "Label"), value: Self.text($0, "Value"), hint: Self.text($0, "PlaceholderValue")
                )
            }
    }

    func shownTextSet() -> Set<String> {
        app.setAccessibility(true)
        defer { app.setAccessibility(false) }
        guard let content = window.contentView else { return [] }
        return Set(Self.elements(in: content).flatMap { element in
            ["Label", "Title", "Value"].compactMap { Self.text(element, $0) }
        })
    }

    func isEnabled(_ label: String) -> [Bool] {
        app.setAccessibility(true)
        defer { app.setAccessibility(false) }
        guard let content = window.contentView else { return [] }
        return Self.elements(in: content)
            .filter { [Self.text($0, "Label"), Self.text($0, "Title")].contains(label) && Self.text($0, "Role") != "AXStaticText" }
            .map { Self.ask($0, "isAccessibilityEnabled") }
    }

    func shownTexts() -> String {
        app.setAccessibility(true)
        defer { app.setAccessibility(false) }
        guard let content = window.contentView else { return "" }
        return Self.elements(in: content)
            .flatMap { [Self.text($0, "Label"), Self.text($0, "Value"), Self.text($0, "Title")] }
            .compactMap(\.self)
            .joined(separator: "\n")
    }

    func frame(ofButton label: String, in shown: NSWindow? = nil) -> NSRect? {
        typealias Question = @convention(c) (NSObject, Selector) -> NSRect
        app.setAccessibility(true)
        defer { app.setAccessibility(false) }
        let selector = NSSelectorFromString("accessibilityFrame")
        guard let button = button(label, in: shown), button.responds(to: selector) else { return nil }
        return unsafeBitCast(button.method(for: selector), to: Question.self)(button, selector)
    }

    func pressButton(_ label: String) throws {
        typealias Press = @convention(c) (NSObject, Selector) -> Bool
        app.setAccessibility(true)
        defer { app.setAccessibility(false) }
        let content = try #require(window.contentView)
        let button = try #require(Self.elements(in: content).first { Self.text($0, "Label") == label })
        let press = NSSelectorFromString("accessibilityPerformPress")
        try #require(button.responds(to: press))
        #expect(unsafeBitCast(button.method(for: press), to: Press.self)(button, press))
    }

    var checkBoxNames: [String] {
        app.setAccessibility(true)
        defer { app.setAccessibility(false) }
        guard let content = window.contentView else { return [] }
        return Self.elements(in: content).filter { Self.text($0, "Role") == "AXCheckBox" }.map { Self.text($0, "Label") ?? "" }
    }

    func preparedPress(_ label: String, action name: String? = nil) throws -> () -> Bool {
        typealias Press = @convention(c) (NSObject, Selector) -> Bool
        app.setAccessibility(true)
        let content = try #require(window.contentView)
        let elements = Self.elements(in: content).filter {
            let text = Self.text($0, "Label")
            return text == label || Self.text($0, "Role") == "AXCheckBox" && text?.hasPrefix(label) == true
        }
        guard let name else {
            let press = NSSelectorFromString("accessibilityPerformPress")
            let element = try #require(elements.first { $0.responds(to: press) })
            return { unsafeBitCast(element.method(for: press), to: Press.self)(element, press) }
        }
        let actions = elements.flatMap { Self.attribute($0, "CustomActions") as? [NSAccessibilityCustomAction] ?? [] }
        let action = try #require(actions.first { $0.name == name })
        return {
            if let handler = action.handler { return handler() }
            guard let target = action.target as? NSObject, let selector = action.selector else { return false }
            return unsafeBitCast(target.method(for: selector), to: (@convention(c) (NSObject, Selector, NSObject) -> Bool).self)(target, selector, action)
        }
    }

    static func elements(in element: NSObject) -> [NSObject] {
        let children = attribute(element, "Children") as? [NSObject] ?? []
        return [element] + children.flatMap(elements)
    }

    static func text(_ element: NSObject, _ name: String) -> String? {
        let value = attribute(element, name)
        return value as? String ?? (value as? NSAttributedString)?.string
    }

    private static func attribute(_ element: NSObject, _ name: String) -> Any? {
        let selector = NSSelectorFromString("accessibility\(name)")
        guard element.responds(to: selector) else { return nil }
        return element.perform(selector)?.takeUnretainedValue()
    }
}
