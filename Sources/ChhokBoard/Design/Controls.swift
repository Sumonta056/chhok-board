import SwiftUI

struct AccentButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration)
    }

    private struct Face: View {
        let configuration: Configuration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .text(14, line: 20, .semibold)
                .foregroundStyle(.white)
                .padding(.horizontal, Space.md)
                .frame(height: 32)
                .background(isHovered ? Color.accentHover : .accent, in: .rect(cornerRadius: 8))
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
                .onHover { isHovered = $0 }
                .quickMotion(isHovered)
                .quickMotion(configuration.isPressed)
        }
    }
}

struct BareButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect)
    }
}

private struct QuickMotion<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: 0.14), value: value)
    }
}

private struct FocusRing: ViewModifier {
    let radius: Double
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .focusEffectDisabled()
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: radius + 4)
                        .strokeBorder(Color.accentInk, lineWidth: 2)
                        .padding(-4)
                }
            }
    }
}

extension View {
    func quickMotion(_ value: some Equatable) -> some View {
        modifier(QuickMotion(value: value))
    }

    func focusRing(radius: Double) -> some View {
        modifier(FocusRing(radius: radius))
    }
}
