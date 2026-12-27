import Foundation

extension String {
    public var plainLineEnds: String {
        utf8.contains(13) ? String(map { $0 == "\r\n" || $0 == "\r" ? "\n" : $0 }) : self
    }

    public var singleLine: String {
        split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public var cleanName: String {
        var scalars = unicodeScalars.drop { $0.isHiddenAtEnds }
        while let last = scalars.last, last.isHiddenAtEnds, !scalars.endsWithSignOfASymbol { scalars.removeLast() }
        return String(scalars)
    }

    public var homeRelativePath: String {
        var path = self
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        return (path as NSString).abbreviatingWithTildeInPath
    }

    public var fullPath: String { (self as NSString).expandingTildeInPath }

    @concurrent
    public func isMissingFolder() async -> Bool {
        var isFolder: ObjCBool = false
        return !FileManager.default.fileExists(atPath: fullPath, isDirectory: &isFolder) || !isFolder.boolValue
    }
}

private extension Substring.UnicodeScalarView {
    var endsWithSignOfASymbol: Bool {
        guard let last else { return false }
        if last.properties.isVariationSelector {
            guard let base = dropLast().last else { return false }
            return base.isSymbolicEmoji || base.properties.isUnifiedIdeograph
        }
        guard last == "\u{E007F}" else { return false }
        let tags = dropLast().reversed().prefix { ("\u{E0020}"..."\u{E007E}").contains($0) }
        return !tags.isEmpty && dropLast(tags.count + 1).last?.isSymbolicEmoji == true
    }
}

private extension Unicode.Scalar {
    var isSymbolicEmoji: Bool { properties.isEmoji && !isASCII }

    var isHiddenAtEnds: Bool {
        guard !CharacterSet.newlines.contains(self) else { return false }
        return properties.isWhitespace || properties.isDefaultIgnorableCodePoint
            || properties.generalCategory == .control || self == "\u{2800}"
    }
}
