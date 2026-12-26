import ChhokBoardKit
import Foundation

enum AppPaths {
    private static let environment = ProcessInfo.processInfo.environment

    static var isTest: Bool { environment["APP_ROOT"] != nil }

    static var hasHistory: Bool { !isTest || environment["APP_HISTORY"] == "1" }

    static var root: URL {
        environment["APP_ROOT"].map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? .homeDirectory.appending(path: "ChhokBoard", directoryHint: .isDirectory)
    }

    static var home: URL {
        isTest ? root.appending(path: ".home", directoryHint: .isDirectory) : .homeDirectory
    }

    static var today: Day {
        environment["APP_TODAY"].flatMap { Day($0) } ?? Day(.now, calendar: .current)
    }

    static let defaults = isTest ? UserDefaults(suiteName: testSuite) ?? .standard : .standard

    private static var testSuite: String {
        let name = "local.chhokboard.app.test"
        return Snapshot.folder == nil ? name : "\(name).\(UUID().uuidString)"
    }
}
