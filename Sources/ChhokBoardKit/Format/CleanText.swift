import Foundation

extension String {
    public var plainLineEnds: String {
        String(map { $0 == "\r\n" || $0 == "\r" ? "\n" : $0 })
    }

    public var singleLine: String {
        split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public var homeRelativePath: String {
        var path = self
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return (path as NSString).abbreviatingWithTildeInPath
    }
}
