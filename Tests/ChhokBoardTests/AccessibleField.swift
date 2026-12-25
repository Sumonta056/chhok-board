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
