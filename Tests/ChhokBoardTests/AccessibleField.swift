import AppKit
@testable import ChhokBoard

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

    private func button(_ name: String) -> NSObject? {
        window.contentView.flatMap { content in
            Self.elements(in: content).first { Self.text($0, "Role") == "AXButton" && [Self.text($0, "Label"), Self.text($0, "Title")].contains(name) }
        }
    }

    private static func ask(_ element: NSObject, _ name: String) -> Bool {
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

    private static func elements(in element: NSObject) -> [NSObject] {
        let children = attribute(element, "Children") as? [NSObject] ?? []
        return [element] + children.flatMap(elements)
    }

    private static func text(_ element: NSObject, _ name: String) -> String? { attribute(element, name) as? String }

    private static func attribute(_ element: NSObject, _ name: String) -> Any? {
        let selector = NSSelectorFromString("accessibility\(name)")
        guard element.responds(to: selector) else { return nil }
        return element.perform(selector)?.takeUnretainedValue()
    }
}
