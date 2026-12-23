import SwiftUI

struct FieldLabel: View {
    private let text: String
    private let width: Double
    private let height: Double

    init(_ text: String, width: Double, height: Double = 32) {
        self.text = text
        self.width = width
        self.height = height
    }

    var body: some View {
        Text(text)
            .text(13, line: 20)
            .foregroundStyle(Color.second)
            .frame(width: width, height: height, alignment: .leading)
            .accessibilityHidden(true)
    }
}
