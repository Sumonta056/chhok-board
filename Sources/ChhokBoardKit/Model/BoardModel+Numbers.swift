import Foundation

extension BoardModel {
    func numberTasks() async {
        guard numbersTasks else { return }
        let waiting = keysWithoutOwnNumber()
        for (key, task) in tasks where !waiting.contains(key) { remember(task.number, of: key) }
        guard !waiting.isEmpty else { return }
        let dates = await disk.creationDates(of: waiting)
        let sorted = waiting.sorted {
            let first = dates[$0] ?? .distantFuture, second = dates[$1] ?? .distantFuture
            return first == second ? $0.id < $1.id : first < second
        }
        for key in sorted {
            guard let old = tasks[key] else { continue }
            let next = highestNumbers[key.project, default: 0] + 1
            guard let number = try? await disk.setNumber(next, replacing: old.number, for: key) else { continue }
            saveCount += 1
            tasks[key]?.number = number
            remember(number, of: key)
        }
    }

    private func keysWithoutOwnNumber() -> [TaskKey] {
        var waiting: [TaskKey] = []
        for (project, keys) in Dictionary(grouping: tasks.keys, by: \.project) {
            let groups = Dictionary(grouping: keys) { tasks[$0]?.number }
            for (number, keys) in groups where number == nil || keys.count > 1 {
                guard let number else {
                    waiting += keys
                    continue
                }
                let owner = keys.first { knownNumbers[$0] == number } ?? keys.min { $0.id < $1.id }
                waiting += keys.filter { $0 != owner }
            }
            let highest = groups.keys.compactMap(\.self).max() ?? 0
            highestNumbers[project] = max(highestNumbers[project, default: 0], highest)
        }
        return waiting
    }

    private func remember(_ number: Int?, of key: TaskKey) {
        knownNumbers[key] = number
        highestNumbers[key.project] = max(highestNumbers[key.project, default: 0], number ?? 0)
    }
}
