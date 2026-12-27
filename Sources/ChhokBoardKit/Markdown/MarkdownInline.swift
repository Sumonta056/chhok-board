import Foundation

public enum MarkdownInline {
    static let address = #"\(\s*(?:<([^<>\n]+)>|((?:[^\s()<]|\([^\s()]*\))+))(?:\s+(?:"[^"]*"|'[^']*'|\([^()]*\)))?\s*\)"#

    private static let bareImage = expression(#"\\[^\n]|(?<!`)(`+)(?!`)(?s:.+?)(?<!`)\1(?!`)|!\[(\s*)\]"# + address)
    private static let safeSchemes: Set<String> = ["http", "https", "mailto"]
    private static let options = AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .inlineOnlyPreservingWhitespace,
        failurePolicy: .returnPartiallyParsedIfPossible
    )

    public static func attributed(_ text: String) -> AttributedString {
        guard var page = try? AttributedString(markdown: namingImages(in: text), options: options) else {
            return AttributedString(text)
        }
        for run in page.runs {
            guard let link = run.link, !safeSchemes.contains(link.scheme?.lowercased() ?? "") else { continue }
            page[run.range].link = nil
        }
        return page
    }

    private static func namingImages(in text: String) -> String {
        guard text.contains("![") else { return text }
        let old = text as NSString
        let new = NSMutableString(string: text)
        for match in bareImage.matches(in: text, range: NSRange(location: 0, length: old.length)).reversed() {
            let alt = match.range(at: 2)
            guard alt.location != NSNotFound, let source = [3, 4].map(match.range(at:)).first(where: { $0.location != NSNotFound }) else { continue }
            new.replaceCharacters(in: alt, with: escaped(old.substring(with: source)))
        }
        return new as String
    }

    private static func escaped(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar.isASCII, !scalar.properties.isAlphabetic, !("0"..."9").contains(scalar), scalar != " " { result.append("\\") }
            result.append(scalar)
        }
        return String(result)
    }
}
