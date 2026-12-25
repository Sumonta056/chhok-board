import Foundation

extension BoardDisk {
    static let maximumRounds = 20

    func rewrite<Result>(
        find: () throws -> DiskItem?, creating url: URL, _ change: (String?) throws -> (text: String?, result: Result)
    ) throws -> Result {
        for _ in 0..<Self.maximumRounds {
            let file = try find()
            let old = try file?.currentText()
            let (text, result) = try change(old)
            guard let text, old?.hasSameBytes(as: text) != true else { return result }
            guard let file, let old else {
                do {
                    try writeNewFile(text, to: url)
                    return result
                } catch CocoaError.fileWriteFileExists {
                    guard try find() != nil else { throw CocoaError(.fileWriteFileExists) }
                    continue
                }
            }
            let isWritable = FileManager.default.isWritableFile(atPath: file.url.path)
            guard let current = try find()?.currentText(), current.hasSameBytes(as: old) else { continue }
            guard isWritable else { throw DiskError.readOnlyFile }
            try Data(text.utf8).write(to: file.url, options: .atomic)
            return result
        }
        throw DiskError.fileKeepsChanging
    }
}

extension String {
    func hasSameBytes(as other: String) -> Bool {
        utf8.elementsEqual(other.utf8)
    }
}

private extension DiskItem {
    func currentText() throws -> String? {
        do {
            return try text()
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }
}
