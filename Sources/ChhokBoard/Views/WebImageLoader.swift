import Foundation
import SwiftUI

nonisolated struct WebImageLoader: Sendable {
    var data: @Sendable (URL) async throws -> Data

    static func web(session: URLSession = .shared, timeout: Duration = .seconds(15)) -> WebImageLoader {
        WebImageLoader { url in
            try await withThrowingTaskGroup(of: Data.self) { group in
                group.addTask {
                    let (data, response) = try await session.data(from: url, delegate: SecureRedirects())
                    guard let status = (response as? HTTPURLResponse)?.statusCode, 200..<300 ~= status, !data.isEmpty else {
                        throw URLError(.badServerResponse)
                    }
                    return data
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    throw URLError(.timedOut)
                }
                defer { group.cancelAll() }
                guard let data = try await group.next() else { throw URLError(.unknown) }
                return data
            }
        }
    }
}

extension EnvironmentValues {
    @Entry var webImageLoader = WebImageLoader.web()
}

nonisolated private final class SecureRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
    ) async -> URLRequest? {
        request.url?.scheme?.lowercased() == "https" ? request : nil
    }
}
