import AppKit
import ChhokBoardKit
import SwiftUI

enum Space {
    static let xs = 4.0, sm = 8.0, md = 12.0, lg = 16.0, xl = 20.0, xxl = 24.0
}

nonisolated private struct Tone: Sendable {
    let red: Double, green: Double, blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(_ hex: UInt32) {
        red = Double(hex >> 16 & 0xff) / 255
        green = Double(hex >> 8 & 0xff) / 255
        blue = Double(hex & 0xff) / 255
    }

    func mixed(_ share: Double, with other: Tone) -> Tone {
        Tone(
            red: red * share + other.red * (1 - share),
            green: green * share + other.green * (1 - share),
            blue: blue * share + other.blue * (1 - share)
        )
    }

    func color(opacity: Double) -> NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: opacity)
    }
}

nonisolated private struct TonePair: Sendable {
    let light: Tone, dark: Tone

    static let page = TonePair(0xf8f8f8, 0x141415)
    static let card = TonePair(0xffffff, 0x1d1d1f)
    static let ink = TonePair(0x171717, 0xededed)

    init(_ light: UInt32, _ dark: UInt32) {
        self.init(light: Tone(light), dark: Tone(dark))
    }

    init(light: Tone, dark: Tone) {
        self.light = light
        self.dark = dark
    }

    func mixed(_ share: Double, with other: TonePair) -> TonePair {
        TonePair(light: light.mixed(share, with: other.light), dark: dark.mixed(share, with: other.dark))
    }

    func color(opacity: Double = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return (isDark ? dark : light).color(opacity: opacity)
        })
    }
}

extension Color {
    static let side = TonePair(0xeeeeef, 0x0f0f10).color()
    static let page = TonePair.page.color()
    static let card = TonePair.card.color()
    static let raised = TonePair(0xe4e4e6, 0x2a2a2d).color()
    static let field = TonePair(0xf1f1f2, 0x232325).color()
    static let hairline = TonePair.ink.color(opacity: 0.1)
    static let ink = TonePair.ink.color()
    static let second = TonePair(0x525252, 0xb0b0b5).color()
    static let muted = TonePair(0x6b6b6e, 0x929298).color()
    static let accent = TonePair(0xc23848, 0xc23848).color()
    static let accentHover = TonePair(0xa92e3d, 0xa92e3d).color()
    static let accentInk = TonePair(0xb32f3f, 0xf08a95).color()
    static let late = TonePair(0xa34a07, 0xe5a45c).color()
    static let stick = TonePair(0xc47d63, 0xc47d63).color()
    static let stickEdge = TonePair(0x171717, 0x171717).color()

    private static let tags = [0xd9705f, 0x4b8fb8, 0x4f9a78, 0xc4853f].map { TonePair($0, $0).color() }

    static func tag(_ name: String) -> Color {
        tags[TagHash.index(of: name, count: tags.count)]
    }
}

extension Font {
    static func ui(_ size: Double, _ weight: Font.Weight = .medium) -> Font {
        .custom("Avenir Next", fixedSize: size).weight(weight)
    }

    static func code(_ size: Double) -> Font {
        .system(size: size, design: .monospaced)
    }
}

extension View {
    func text(_ size: Double, line: Double, _ weight: Font.Weight = .medium) -> some View {
        font(.ui(size, weight)).lineHeight(.exact(points: line))
    }
}

extension StatusColor {
    private var tones: TonePair {
        switch self {
        case .blue: TonePair(0x4a86d8, 0x4a86d8)
        case .amber: TonePair(0xd99a1c, 0xd99a1c)
        case .green: TonePair(0x3f9d68, 0x3f9d68)
        case .purple: TonePair(0x9468c9, 0x9468c9)
        case .teal: TonePair(0x2f9c9c, 0x2f9c9c)
        case .pink: TonePair(0xc2608e, 0xc2608e)
        }
    }

    var color: Color { tones.color() }
    var ink: Color { tones.mixed(0.62, with: .ink).color() }
    var tint: Color { tones.mixed(0.18, with: .card).color() }
    var wash: Color { tones.mixed(0.09, with: .page).color() }
}
