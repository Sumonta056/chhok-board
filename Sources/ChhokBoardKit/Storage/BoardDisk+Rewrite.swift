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
            if let result = try replace(file.url, old, with: text, result, change) { return result }
        }
        throw DiskError.fileKeepsChanging
    }

    private func replace<Result>(
        _ file: URL, _ old: String, with new: String, _ result: Result,
        _ change: (String?) throws -> (text: String?, result: Result)
    ) throws -> Result? {
        let work = try SafeFile.makeWorkFolder(for: file)
        var hasLateText = false
        defer { if !hasLateText { try? FileManager.default.removeItem(at: work) } }

        var expected: Data? = Data(old.utf8)
        var placed: Data? = Data(new.utf8)
        var outcome = Swift.Result<Result, any Error>.success(result)
        var next = work.appending(component: "0-\(file.lastPathComponent)")
        guard try SafeFile.copy(file, Data(old.utf8), to: next, with: Data(new.utf8)) else { return nil }

        var round = 0
        while true {
            do {
                guard try SafeFile.swap(next, file) else { return nil }
            } catch POSIXError.ENOTSUP where round == 0 {
                return try SafeFile.replace(file, Data(old.utf8), with: Data(new.utf8)) ? result : nil
            } catch where round > 0 {
                hasLateText = true
                throw SafeFileError.notPutBack(next.path, reason: error.localizedDescription)
            }
            let late = try? SafeFile.read(next)
            if late == expected { return try outcome.get() }
            expected = placed
            placed = late
            round += 1
            outcome = Swift.Result {
                guard round < Self.maximumRounds else { throw DiskError.fileKeepsChanging }
                guard let data = try SafeFile.read(next), let text = String(validating: data, as: UTF8.self)
                else { throw DiskError.notUTF8 }
                let (new, result) = try change(text)
                guard let new, !new.hasSameBytes(as: text) else { return result }
                guard FileManager.default.isWritableFile(atPath: next.path) else { throw DiskError.readOnlyFile }
                let copy = work.appending(component: "\(round)-\(file.lastPathComponent)")
                guard try SafeFile.copy(next, data, to: copy, with: Data(new.utf8)) else { throw DiskError.fileKeepsChanging }
                next = copy
                placed = Data(new.utf8)
                return result
            }
        }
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
