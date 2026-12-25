import SwiftUI

private struct ShownFrame: ViewModifier {
    let frame: @Sendable (GeometryProxy) -> CGRect
    let action: (CGRect?) -> Void

    @State private var last: CGRect?
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self, of: frame) {
                last = $0
                if isShown { action($0) }
            }
            .onAppear {
                isShown = true
                action(last)
            }
            .onDisappear {
                isShown = false
                action(nil)
            }
    }
}

extension View {
    func onShownFrameChange(
        of frame: @escaping @Sendable (GeometryProxy) -> CGRect, action: @escaping (CGRect?) -> Void
    ) -> some View {
        modifier(ShownFrame(frame: frame, action: action))
    }
}
