import Foundation

struct GitCommandError: Error {
    let arguments: [String]
    let code: Int32
}

@discardableResult
func git(_ root: URL, _ arguments: String...) throws -> String {
    var text = String(decoding: try gitData(root, arguments), as: UTF8.self)
    if text.hasSuffix("\n") { text.removeLast() }
    return text
}

func gitData(_ root: URL, _ arguments: [String], environment: [String: String] = [:]) throws -> Data {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/git")
    process.arguments = ["-C", root.path] + arguments
    let clean = ["PATH": "/usr/bin:/bin", "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]
    process.environment = environment.isEmpty ? clean : environment
    let output = Pipe()
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    let data = try output.fileHandleForReading.readToEnd() ?? Data()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw GitCommandError(arguments: arguments, code: process.terminationStatus)
    }
    return data
}
