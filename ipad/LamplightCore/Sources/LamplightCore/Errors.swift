import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

let unauthorized = 401

/// Turns a failure into a sentence that says what happened and what to check.
public func friendlyMessage(_ error: Error) -> String {
    if let refused = error as? HTTPStatusError {
        return refused.status == unauthorized
            ? "The server did not accept that sign-in. Check the username and password."
            : "The server answered with error \(refused.status)."
    }
    if error is PlexAddress {
        return "This address is a Plex server. It signs in with a Plex account."
    }
    if let failure = error as? Failure {
        return failure.message
    }
    return error is URLError ? "Can't reach the server. Check the address and your network." : "Something went wrong."
}

/// Runs a request whose answer is an extra. A failure gives nil and the screen carries on without it.
public func quietly<T>(_ request: () async throws -> T) async -> T? {
    do {
        return try await request()
    } catch {
        return nil
    }
}
