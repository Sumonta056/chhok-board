import SwiftUI

enum ProjectIcons {
    static let names = [
        "board", "pot", "server", "code", "book", "globe", "phone", "cart", "leaf", "home", "flask", "music",
    ]

    static func symbol(_ name: String) -> String {
        switch name {
        case "pot": "frying.pan"
        case "server": "server.rack"
        case "code": "chevron.left.forwardslash.chevron.right"
        case "book": "book"
        case "globe": "globe"
        case "phone": "iphone"
        case "cart": "cart"
        case "leaf": "leaf"
        case "home": "house"
        case "flask": "flask"
        case "music": "music.note"
        default: "rectangle.split.3x1"
        }
    }
}

struct ProjectIcon: View {
    private let name: String

    init(_ name: String) {
        self.name = name
    }

    var body: some View {
        Image(systemName: ProjectIcons.symbol(name))
            .font(.system(size: 13, weight: .medium))
            .frame(width: 16, height: 16)
    }
}
