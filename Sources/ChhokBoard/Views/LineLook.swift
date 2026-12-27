import AppKit
import ChhokBoardKit

extension NSAttributedString.Key {
    nonisolated static let lineLook = NSAttributedString.Key("LineLook")
}

nonisolated final class LineLook: NSObject {
    enum Place: Sendable {
        case first, middle, last, only
    }

    static let step = 24.0
    static let quoteStep = 15.0

    let lift: Double
    let quotes: Int
    let sign: String?
    let signEnd: Double
    let code: Place?
    let below: Double
    let font: NSFont
    let ink: NSColor
    let back: NSColor

    init(
        lift: Double, quotes: Int = 0, sign: String? = nil, signEnd: Double = 0, code: Place? = nil, below: Double = 0,
        font: NSFont, ink: NSColor, back: NSColor
    ) {
        self.lift = lift
        self.quotes = quotes
        self.sign = sign
        self.signEnd = signEnd
        self.code = code
        self.below = below
        self.font = font
        self.ink = ink
        self.back = back
    }

    func draw(in frame: CGRect, padding: Double, baseline: Double, context: CGContext) {
        let left = frame.minX + padding
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(back.cgColor)
        if let code {
            let radius = 8.0
            var shape = CGRect(x: left, y: frame.minY, width: frame.width - padding * 2, height: frame.height)
            context.clip(to: shape)
            if code == .first || code == .middle { shape.size.height += radius }
            if code == .last || code == .middle {
                shape.origin.y -= radius
                shape.size.height += radius
            }
            let round = min(radius, shape.height / 2)
            context.addPath(CGPath(roundedRect: shape, cornerWidth: round, cornerHeight: round, transform: nil))
            context.fillPath()
        }
        for quote in 0..<quotes {
            context.fill(CGRect(x: left + Double(quote) * Self.quoteStep, y: frame.minY, width: 3, height: frame.height))
        }
        guard let sign else { return }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: sign, attributes: [.font: font, .foregroundColor: ink]))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.textPosition = CGPoint(x: left + signEnd - min(6, max(2, Self.step - width)) - width, y: baseline)
        CTLineDraw(line, context)
    }
}

nonisolated final class LiftedTextFragment: NSTextLayoutFragment {
    var lift = 0.0
    var look: LineLook?

    override var bottomMargin: CGFloat { look?.below ?? 0 }

    override var renderingSurfaceBounds: CGRect {
        let bounds = super.renderingSurfaceBounds.offsetBy(dx: 0, dy: -lift)
        return look == nil ? bounds : bounds.union(lineFrame)
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        if let look, let line = textLineFragments.first {
            let baseline = point.y + line.typographicBounds.minY + line.glyphOrigin.y - lift
            look.draw(in: lineFrame.offsetBy(dx: point.x, dy: point.y), padding: padding, baseline: baseline, context: context)
        }
        super.draw(at: CGPoint(x: point.x, y: point.y - lift), in: context)
    }

    private var padding: CGFloat { textLayoutManager?.textContainer?.lineFragmentPadding ?? 0 }

    private var lineFrame: CGRect {
        CGRect(
            x: -layoutFragmentFrame.minX, y: 0, width: textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width,
            height: layoutFragmentFrame.height - bottomMargin
        )
    }
}
