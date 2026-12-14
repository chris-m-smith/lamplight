import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sends requests with the system's own networking.
public final class URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let url = URL(string: request.address) else { throw Failure("That address is not valid.") }
        var call = URLRequest(url: url)
        call.httpMethod = request.method
        call.httpBody = request.body
        for (name, value) in request.headers {
            call.setValue(value, forHTTPHeaderField: name)
        }
        if let timeout = request.timeout {
            call.timeoutInterval = timeout
        }
        let (data, answer) = try await session.data(for: call)
        let http = answer as? HTTPURLResponse
        let status = http?.statusCode ?? 0
        guard isSuccess(status) else { throw HTTPStatusError(status: status, body: data) }
        return HTTPResponse(status: status, body: data, headers: headerText(http))
    }

    private func headerText(_ answer: HTTPURLResponse?) -> [String: String] {
        var result: [String: String] = [:]
        for (name, value) in answer?.allHeaderFields ?? [:] {
            result["\(name)".lowercased()] = "\(value)"
        }
        return result
    }
}
