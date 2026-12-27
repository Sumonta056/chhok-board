@testable import ChhokBoardKit
import Foundation
import Testing

@Suite struct PreviewImageTests {
    private func file(_ name: String, of task: String = "t1") -> ChhokBoardKit.Attachment {
        ChhokBoardKit.Attachment(name: name, url: URL(filePath: "/tmp/board/home/attachments/\(task)/\(name)"))
    }

    @Test("T13-11 An image that is an Attachment of this Task shows", arguments: [
        ("a.png", "attachments/t1/a.png"),
        ("Screen shot (1).png", "attachments/t1/Screen%20shot%20%281%29.png"),
        ("100% #2.png", "attachments/t1/100%25%20%232.png"),
        ("ছবি 😀.png", "attachments/t1/ছবি%20😀.png"),
    ])
    func attachment(_ name: String, _ source: String) {
        let files = [file("other.png"), file(name), file("last.png")]
        #expect(PreviewImage(source: source, attachments: files) == .attachment(file(name)))
    }

    @Test("T13-11 A source that is not exactly the link of an Attachment of this Task is not found", arguments: [
        "../a.png",
        "../../home/attachments/t1/a.png",
        "attachments/t1/../t1/a.png",
        "attachments/t1/../t2/a.png",
        "attachments/t1/%2e%2e/t2/a.png",
        "./attachments/t1/a.png",
        "/attachments/t1/a.png",
        "/tmp/board/home/attachments/t1/a.png",
        "~/a.png",
        "attachments/t2/a.png",
        "attachments/t1/b.png",
        "attachments/t1/a.png?x=1",
        "attachments/t1/a.png ",
        "attachments/t1/A.PNG",
        "attachments/t1/",
        "a.png",
        "t1/a.png",
        "",
        "ছবি.png",
    ])
    func missing(_ source: String) {
        #expect(PreviewImage(source: source, attachments: [file("a.png")]) == .missing(source))
    }

    @Test("T13-11 The name of an Attachment without its encoding is not its link") func nameWithoutEncoding() {
        let source = "attachments/t1/my shot.png"
        #expect(PreviewImage(source: source, attachments: [file("my shot.png")]) == .missing(source))
    }

    @Test("T13-11 Only a web address with https loads", arguments: [
        "http://example.com/a.png",
        "file:///tmp/board/home/attachments/t1/a.png",
        "ftp://example.com/a.png",
        "data:image/png;base64,iVBORw0KGgo=",
        "javascript:alert(1)",
        "//example.com/a.png",
        "example.com/a.png",
        "httpsx://example.com/a.png",
    ])
    func otherSchemes(_ source: String) {
        #expect(PreviewImage(source: source, attachments: [file("a.png")]) == .missing(source))
    }

    @Test("T13-11 An https image is a web image", arguments: [
        "https://example.com/a.png", "https://example.com/a%20b.png?size=2#top",
    ])
    func web(_ source: String) throws {
        let url = try #require(URL(string: source))
        #expect(PreviewImage(source: source, attachments: []) == .web(url))
        #expect(PreviewImage(source: source, attachments: [file("a.png")]) == .web(url))
    }

    @Test("T13-46 The scheme of a web image is not case-sensitive", arguments: ["HTTPS://a.b/c.png", "Https://a.b/c.png"])
    func schemeInCapitals(_ source: String) throws {
        #expect(PreviewImage(source: source, attachments: [file("a.png")]) == .web(try #require(URL(string: source))))
    }

    @Test("T13-46 A web image without a host is not found", arguments: [
        "https:", "https://", "https:a.png", "https:/a.b/c.png", "https:///c.png", "HTTPS:///c.png",
    ])
    func webWithoutAHost(_ source: String) {
        #expect(PreviewImage(source: source, attachments: [file("a.png")]) == .missing(source))
    }

    @Test("T13-11 An image of the page shows only for the Task that has the file")
    @MainActor
    func imagesOfTwoTasks() async throws {
        let board = TemporaryBoard()
        for id in ["t1", "t2"] { board.write("home/attachments/\(id)/my \(id).png", "image") }
        let model = try await makeModel(board)
        let first = TaskKey(project: "home", id: "t1"), second = TaskKey(project: "home", id: "t2")
        let file = try #require(model.attachments[first]?.first)
        let blocks = MarkdownParser.blocks(in: "![Shot](\(file.link))")
        guard case .image(_, let source) = try #require(blocks.first) else {
            Issue.record("The page has no image")
            return
        }
        #expect(PreviewImage(source: source, attachments: model.attachments[first] ?? []) == .attachment(file))
        #expect(PreviewImage(source: source, attachments: model.attachments[second] ?? []) == .missing(source))
        #expect(PreviewImage(source: source, attachments: []) == .missing(source))
    }
}
