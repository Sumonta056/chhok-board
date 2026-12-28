import Foundation

extension BoardDisk {
    func creationDates(of keys: [TaskKey]) -> [TaskKey: Date] {
        var dates: [TaskKey: Date] = [:]
        for key in keys {
            let file = root.appending(component: key.project).appending(component: "\(key.id).md")
            dates[key] = try? file.resourceValues(forKeys: [.creationDateKey]).creationDate
        }
        return dates
    }

    func setNumber(_ number: Int, replacing old: Int?, for key: TaskKey) throws -> Int? {
        let folder = try projectFolder(key.project)
        return try rewrite(find: { try taskFile(key.id, in: folder) }, creating: folder.appending(component: "\(key.id).md")) { text in
            guard let text else { return (nil, nil) }
            let (new, shown) = try TaskFile.numbered(text, number, replacing: old)
            return (new, shown)
        }
    }
}
