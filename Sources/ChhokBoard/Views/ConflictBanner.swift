import ChhokBoardKit
import SwiftUI

struct ConflictBanner: View {
    let conflict: TaskConflict

    @Environment(WindowState.self) private var window

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("You and an agent changed \(conflict.fieldNames)")
                .text(14, line: 20)
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            Button("Compare versions") { window.comparedTask = conflict.key }
                .buttonStyle(AccentButtonStyle())
                .focusRing(radius: 8)
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentInk) }
    }
}
