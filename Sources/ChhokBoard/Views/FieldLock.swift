import ChhokBoardKit
import SwiftUI

private struct FieldLock: ViewModifier {
    let field: TaskField
    let key: TaskKey

    @Environment(BoardModel.self) private var model

    func body(content: Content) -> some View {
        let isLocked = model.isLocked(field, of: key)
        content
            .disabled(isLocked)
            .opacity(isLocked ? 0.65 : 1)
            .help(isLocked ? "Compare the versions to change the \(field.name)" : "")
            .accessibilityHint(isLocked ? "Compare the versions to change the \(field.name)" : "")
    }
}

extension View {
    func locked(_ field: TaskField, of key: TaskKey) -> some View {
        modifier(FieldLock(field: field, key: key))
    }
}
