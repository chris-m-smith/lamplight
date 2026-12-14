import Foundation

/// One request to a server. The query is added to the address when the request is sent.
public struct HTTPRequest: Equatable {
    public var method: String
    public var url: String
    public var query: [String: String]
    public var headers: [String: String]
    public var body: Data?
    /// Seconds to wait for an answer. Nil leaves it to the system.
    public var timeout: Double?

    public init(
        method: String = "GET",
        url: String,
        query: [String: String] = [:],
        headers: [String: String] = [:],
        body: Data? = nil,
        timeout: Double? = nil
    ) {
        self.method = method
        self.url = url
        self.query = query
        self.headers = headers
        self.body = body
        self.timeout = timeout
    }

    /// The address with its query attached.
    public var address: String {
        if query.isEmpty { return url }
        return url + (url.contains("?") ? "&" : "?") + queryString(query)
    }
}

public struct HTTPResponse {
    public let status: Int
    public let body: Data
    public let headers: [String: String]

    public init(status: Int = 200, body: Data = Data(), headers: [String: String] = [:]) {
        self.status = status
        self.body = body
        self.headers = headers
    }

    public var json: JSON {
        JSON.parse(body)
    }
}

/// Raised when a server answers with anything other than success.
public struct HTTPStatusError: Error, Equatable {
    public let status: Int
    /// What the server sent with the refusal, which sometimes says why.
    public let body: Data

    public init(status: Int, body: Data = Data()) {
        self.status = status
        self.body = body
    }
}

/// A failure the app describes itself, in a sentence fit to show.
public struct Failure: Error, Equatable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }
}

public protocol HTTPTransport: AnyObject {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

private let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

public func percentEncoded(_ text: String) -> String {
    text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
}

/// Name and value pairs for an address, in name order so the same request always reads the same.
public func queryString(_ parameters: [String: String]) -> String {
    parameters.keys.sorted()
        .map { "\(percentEncoded($0))=\(percentEncoded(parameters[$0] ?? ""))" }
        .joined(separator: "&")
}

/// Whether a status code means the request worked.
public func isSuccess(_ status: Int) -> Bool {
    status >= 200 && status < 300
}
