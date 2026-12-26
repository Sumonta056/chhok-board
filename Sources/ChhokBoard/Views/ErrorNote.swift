import SwiftUI

struct ErrorNote: View {
    var title: String?
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let title {
                Text(title)
                    .text(14, line: 20, .semibold)
                    .foregroundStyle(Color.ink)
            }
            Text(message)
                .text(13, line: 20)
                .foregroundStyle(Color.second)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentInk) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, message].compactMap(\.self).joined(separator: ". "))
        .accessibilityAddTraits(.isStaticText)
    }
}
