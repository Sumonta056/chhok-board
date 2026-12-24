import Foundation

extension String {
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

    public var fullPath: String { (self as NSString).expandingTildeInPath }

    @concurrent
    public func isMissingFolder() async -> Bool {
        var isFolder: ObjCBool = false
        return !FileManager.default.fileExists(atPath: fullPath, isDirectory: &isFolder) || !isFolder.boolValue
    }
}
