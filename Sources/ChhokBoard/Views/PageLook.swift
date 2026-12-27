import ChhokBoardKit
import SwiftUI

struct PageLook {
    let size: Double
    let line: Double
    var weight = Font.Weight.medium

    static let body = PageLook(size: 14, line: 24)
    static let cell = PageLook(size: 13, line: 20)
    static let headerCell = PageLook(size: 13, line: 20, weight: .semibold)

    static func heading(_ level: Int) -> PageLook {
        switch level {
        case 1: PageLook(size: 20, line: 28, weight: .semibold)
        case 2: PageLook(size: 17, line: 24, weight: .semibold)
        case 3: PageLook(size: 15, line: 20, weight: .semibold)
        default: PageLook(size: 14, line: 20, weight: .semibold)
        }
    }

    func text(_ source: String) -> AttributedString {
        let page = MarkdownInline.attributed(source)
        var result = AttributedString()
        for run in page.runs {
            var part = AttributedString(String(page[run.range].characters))
            let intent = run.inlinePresentationIntent ?? []
            var font = Font.ui(size, intent.contains(.stronglyEmphasized) ? .semibold : weight)
            if intent.contains(.code) {
                font = .code(13)
                part.backgroundColor = .field
            }
            part.font = intent.contains(.emphasized) ? font.italic() : font
            if intent.contains(.strikethrough) { part.strikethroughStyle = .single }
            if let link = run.link {
                part.link = link
                part.foregroundColor = .accentInk
                part.underlineStyle = .single
            }
            result += part
        }
        return result
    }

    static func isSame(_ first: String, _ second: String, attachments: [Attachment]) -> Bool {
        let looks = [first, second].map { shown(MarkdownParser.blocks(in: $0), attachments) }
        return looks[0] == looks[1]
    }

    private static func shown(_ blocks: [MarkdownBlock], _ files: [Attachment]) -> [AttributedString] {
        blocks.flatMap { block -> [AttributedString] in
            switch block {
            case .heading(let level, let text): [heading(level).shown(text)]
            case .paragraph(let text): [body.shown(text)]
            case .code(_, let text): ["code", AttributedString(text)]
            case .quote(let inner): ["quote"] + shown(inner, files) + ["end"]
            case .list(let start, let items):
                ["list"] + items.enumerated().flatMap { index, item in
                    [AttributedString("item \(marker(of: item, at: index, from: start))"), body.shown(item.text)] + shown(item.children, files)
                } + ["end"]
            case .table(let header, let sides, let rows):
                [AttributedString("table \(sides)")] + header.map(headerCell.shown) + rows.joined().map(cell.shown)
            case .image(_, let source):
                switch PreviewImage(source: source, attachments: files) {
                case .attachment(let file): ["file", AttributedString(file.name)]
                case .web: ["web"]
                case .missing(let source): ["missing", AttributedString(source)]
                }
            case .rule: ["rule"]
            }
        }
    }

    private static func marker(of item: MarkdownBlock.ListItem, at index: Int, from start: Int?) -> String {
        if let done = item.done { return done ? "done" : "open" }
        return start.map { "\($0 + index)" } ?? "bullet"
    }

    private func shown(_ source: String) -> AttributedString {
        var text = text(source)
        text.link = nil
        return text
    }
}
