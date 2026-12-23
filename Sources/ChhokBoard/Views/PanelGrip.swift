import SwiftUI

struct PanelWidth {
    static let key = "panelWidth"
    static let standard = 704.0
    static let overlayLimit = 1180.0

    private static let smallest = 440.0
    private static let step = 24.0
    private static let boardWidth = 320.0

    let limits: ClosedRange<Double>

    init(area: Double) {
        limits = Self.smallest...max(Self.smallest, area - Self.boardWidth)
    }

    func shown(_ width: Double) -> Double {
        min(max(width.rounded(), limits.lowerBound), limits.upperBound)
    }

    func next(_ width: Double, wider: Bool) -> Double {
        shown(shown(width) + (wider ? Self.step : -Self.step))
    }
}

struct PanelGrip: View {
    let area: Double
    @Binding var width: Double

    @FocusState private var isFocused: Bool
    @State private var isHovered = false
    @State private var startWidth: Double?

    var body: some View {
        Color.accent
            .opacity(isHovered || isFocused || startWidth != nil ? 0.5 : 0)
            .frame(width: 8)
            .contentShape(.rect)
            .pointerStyle(.columnResize)
            .onHover { isHovered = $0 }
            .gesture(drag)
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
                width = limits.next(width, wider: press.key == .leftArrow)
                return .handled
            }
            .accessibilityElement()
            .accessibilityLabel("Panel width")
            .accessibilityValue("\(Int(limits.shown(width))) points")
            .accessibilityAdjustableAction { width = limits.next(width, wider: $0 == .increment) }
    }

    private var limits: PanelWidth { PanelWidth(area: area) }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged(resize)
            .onEnded { value in
                resize(value)
                startWidth = nil
            }
    }

    private func resize(_ value: DragGesture.Value) {
        let start = startWidth ?? limits.shown(width)
        startWidth = start
        width = limits.shown(start - value.translation.width)
    }
}
