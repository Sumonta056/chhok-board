import AppKit
import ChhokBoardKit
import SwiftUI

enum LiveLook {
    static let space = 4.0

    private static let codeInset = 12.0
    private static let tiny = NSFont.systemFont(ofSize: 0.01)
    private static let code = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

    static func left(of piece: LivePiece) -> Double {
        let quotes = Double(piece.lead.quotes) * LineLook.quoteStep
        return piece.showsLead ? quotes : quotes + Double(piece.lead.level) * LineLook.step
    }

    static func text(_ piece: LivePiece, height: Double, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        if piece.block != nil { return block(piece, height: height, attributes: attributes) }
        if piece.kind == .code { return code(piece, attributes: attributes) }
        let look = self.attributes(of: piece, height: height, attributes: attributes)
        let result = NSMutableAttributedString(string: piece.text, attributes: look.line)
        let signs = piece.signs
        for item in signs.styles { add(item.style, to: result, in: item.range) }
        for range in signs.hidden { hide(range, in: result) }
        return result
    }

    static func attributes(
        of piece: LivePiece, height: Double, attributes: [NSAttributedString.Key: Any]
    ) -> (line: [NSAttributedString.Key: Any], typing: NSFont) {
        var line = attributes
        let base = attributes[.font] as? NSFont ?? .systemFont(ofSize: 14)
        guard piece.kind != .code, piece.block == nil else { return (line, code) }
        var font = base, lift = 3.0, lineHeight = 24.0
        if case .heading(let level) = piece.kind {
            let look = PageLook.heading(level)
            font = NSFont(name: "AvenirNext-DemiBold", size: look.size) ?? .boldSystemFont(ofSize: look.size)
            lineHeight = max(look.line, 24)
            lift = max(0, (lineHeight - (font.ascender - font.descender + font.leading)) / 2)
        }
        let left = left(of: piece)
        var end = left
        if case .number(let number) = piece.lead.marker {
            end += max(LineLook.step, Double(number.count) * 9 - 3)
        } else if piece.lead.marker != nil {
            end += LineLook.step
        }
        line[.font] = font
        line[.paragraphStyle] = paragraph(height: lineHeight, first: piece.showsLead ? left : end, rest: end)
        if piece.lead.quotes > 0 { line[.foregroundColor] = NSColor(.second) }
        var sign: String?
        if !piece.showsLead {
            switch piece.lead.marker {
            case .bullet: sign = "•"
            case .number(let number): sign = number
            case .box, nil: break
            }
        }
        line[.lineLook] = LineLook(
            lift: lift, quotes: piece.lead.quotes, sign: sign, signEnd: end, font: base, ink: NSColor(.ink), back: NSColor(.raised)
        )
        return (line, font)
    }

    private static func block(_ piece: LivePiece, height: Double, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        var line = attributes
        let base = attributes[.font] as? NSFont ?? code
        let isShown = piece.cursor != nil
        line[.font] = isShown ? code : tiny
        if !isShown { line[.foregroundColor] = NSColor.clear }
        let full = height > 0 ? height + space * 2 : 0
        line[.paragraphStyle] = isShown ? paragraph(height: 24) : paragraph(height: 0.01, clips: true)
        line[.lineLook] = LineLook(lift: isShown ? 4 : 0, below: isShown ? full : 0, font: base, ink: NSColor(.ink), back: NSColor(.field))
        let result = NSMutableAttributedString(string: piece.text, attributes: line)
        if !isShown {
            let first = (piece.text as NSString).paragraphRange(for: NSRange())
            result.addAttribute(.paragraphStyle, value: paragraph(height: max(full, 24), clips: true), range: first)
        }
        return result
    }

    private static func code(_ piece: LivePiece, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        var base = attributes
        base[.font] = code
        let result = NSMutableAttributedString(string: piece.text, attributes: base)
        let text = piece.text as NSString
        let styles = piece.signs.styles
        var place = 0
        while place < text.length {
            let line = text.paragraphRange(for: NSRange(location: place, length: 0))
            let isFence = styles.contains { $0.style == .marker && $0.range.location == line.location }
            let isHidden = isFence && piece.cursor == nil
            let isLast = line.upperBound == text.length
            let position: LineLook.Place = place == 0 ? (isLast ? .only : .first) : isLast ? .last : .middle
            result.addAttributes([
                .paragraphStyle: paragraph(height: isHidden ? 8 : 20, first: codeInset, rest: codeInset, clips: isHidden),
                .foregroundColor: isHidden ? NSColor.clear : NSColor(isFence ? .muted : .ink),
                .lineLook: LineLook(lift: isHidden ? 0 : 2, code: position, font: code, ink: NSColor(.ink), back: NSColor(.field)),
            ], range: line)
            if isHidden { result.addAttribute(.font, value: tiny, range: line) }
            place = line.upperBound
        }
        return result
    }

    private static func paragraph(height: Double, first: Double = 0, rest: Double = 0, clips: Bool = false) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = height
        style.maximumLineHeight = height
        style.firstLineHeadIndent = first
        style.headIndent = rest
        if clips { style.lineBreakMode = .byClipping }
        return style
    }

    private static func hide(_ range: NSRange, in text: NSMutableAttributedString) {
        text.addAttributes([.font: tiny, .foregroundColor: NSColor.clear], range: range)
    }

    private static func add(_ style: MarkdownStyle, to text: NSMutableAttributedString, in range: NSRange) {
        switch style {
        case .heading: break
        case .bold: setFont(of: text, in: range, isBold: true)
        case .italic: setFont(of: text, in: range, isItalic: true)
        case .strike: text.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        case .code: text.addAttributes([.font: code, .foregroundColor: NSColor(.accentInk)], range: range)
        case .link: text.addAttribute(.foregroundColor, value: NSColor(.accentInk), range: range)
        case .marker: text.addAttribute(.foregroundColor, value: NSColor(.muted), range: range)
        }
    }

    private static func setFont(of text: NSMutableAttributedString, in range: NSRange, isBold: Bool = false, isItalic: Bool = false) {
        text.enumerateAttribute(.font, in: range) { font, range, _ in
            guard let font = font as? NSFont, !font.isFixedPitch else { return }
            let isBold = isBold || font.fontName.contains("DemiBold")
            let isItalic = isItalic || font.fontName.contains("Italic")
            let name = "AvenirNext-" + (isBold ? "DemiBold" : "Medium") + (isItalic ? "Italic" : "")
            text.addAttribute(.font, value: NSFont(name: name, size: font.pointSize) ?? font, range: range)
        }
    }
}
