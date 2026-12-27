import Foundation
import Synchronization

nonisolated enum WebAnswer: String, CaseIterable {
    case silent, half, slow, missing, image

    func session(_ data: Data) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [WebStub.self]
        WebStub.answer.withLock { $0 = (self, data) }
        return URLSession(configuration: configuration)
    }
}

nonisolated private final class WebStub: URLProtocol {
    static let answer = Mutex<(WebAnswer, Data)>((.silent, Data()))

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (answer, data) = Self.answer.withLock { $0 }
        guard answer != .silent, let url = request.url, let response = HTTPURLResponse(
            url: url, statusCode: answer == .missing ? 404 : 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/png", "Content-Length": "\(answer == .slow ? 1_000_000 : data.count)"]
        ) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        guard answer != .slow else { return sendByte() }
        client?.urlProtocol(self, didLoad: answer == .half ? data.prefix(data.count / 2) : data)
        if answer != .half { client?.urlProtocolDidFinishLoading(self) }
    }

    override func stopLoading() {
        NSObject.cancelPreviousPerformRequests(withTarget: self)
    }

    @objc private func sendByte() {
        client?.urlProtocol(self, didLoad: Data([0]))
        perform(#selector(sendByte), with: nil, afterDelay: 0.05)
    }
}

nonisolated final class HeldAnswers: Sendable {
    private let waiting = Mutex<[URL: CheckedContinuation<Data, Never>]>([:])

    func data(from url: URL) async -> Data {
        await withCheckedContinuation { answer in waiting.withLock { $0[url] = answer } }
    }

    func isAsked(for url: URL) -> Bool { waiting.withLock { $0[url] != nil } }

    func send(_ data: Data, for url: URL) {
        waiting.withLock { $0.removeValue(forKey: url) }?.resume(returning: data)
    }
}
