import SwiftUI

struct AccentButtonStyle: ButtonStyle {
    var isSquare = false

    func makeBody(configuration: Configuration) -> some View {
        ButtonFace(configuration: configuration, isSquare: isSquare, ink: .white, fill: .accent, hoverFill: .accentHover)
    }
}

struct FieldButtonStyle: ButtonStyle {
    var isSquare = false

    func makeBody(configuration: Configuration) -> some View {
        ButtonFace(configuration: configuration, isSquare: isSquare, ink: .ink, fill: .field, hoverFill: .raised)
    }
}

private struct ButtonFace: View {
    let configuration: ButtonStyleConfiguration
    let isSquare: Bool
    let ink: Color
    let fill: Color
    let hoverFill: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .text(14, line: 20, .semibold)
            .foregroundStyle(ink)
            .padding(.horizontal, isSquare ? 0 : Space.md)
            .frame(width: isSquare ? 32 : nil, height: 32)
            .background(isHovered && isEnabled ? hoverFill : fill, in: .rect(cornerRadius: 8))
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .onHover { isHovered = $0 }
            .quickMotion(isHovered)
            .quickMotion(configuration.isPressed)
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
            .focusRing(radius: radius, isShown: isFocused)
    }
}

extension View {
    func quickMotion(_ value: some Equatable) -> some View {
        modifier(QuickMotion(value: value))
    }

    func focusRing(radius: Double) -> some View {
        modifier(FocusRing(radius: radius))
    }

    func focusRing(radius: Double, isShown: Bool) -> some View {
        overlay {
            if isShown {
                RoundedRectangle(cornerRadius: radius + 4)
                    .strokeBorder(Color.accentInk, lineWidth: 2)
                    .padding(-4)
            }
        }
    }
}
