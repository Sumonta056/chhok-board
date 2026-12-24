import Foundation

extension String {
    public var singleLine: String {
        split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    public var cleanName: String {
        guard unicodeScalars.contains(where: { !$0.isBlank && !$0.properties.isDefaultIgnorableCodePoint }),
              let first = unicodeScalars.firstIndex(where: { !$0.isRemovedAtEnds }),
              let last = unicodeScalars.lastIndex(where: { !$0.isRemovedAtEnds })
        else { return "" }
        return String(unicodeScalars[first...last])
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

private extension Unicode.Scalar {
    var isBlank: Bool {
        properties.isWhitespace && !CharacterSet.newlines.contains(self)
    }

    var isRemovedAtEnds: Bool {
        let isPartOfEmoji = properties.isVariationSelector || (0xE0020...0xE007F).contains(value)
        return isBlank || properties.isDefaultIgnorableCodePoint && !isPartOfEmoji
    }
}
