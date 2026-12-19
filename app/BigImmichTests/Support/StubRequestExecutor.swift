import Foundation
@testable import ImmichAPI

/// What the stubbed server answers to one request.
enum StubReply: Sendable {
    case http(status: Int, body: Data)
    /// A response that is not an `HTTPURLResponse`.
    case nonHTTP
    /// A transport failure, thrown instead of returning a response.
    case failure(any Error)

    static func json(_ body: String, status: Int = 200) -> StubReply {
        .http(status: status, body: Data(body.utf8))
    }

    static func status(_ status: Int) -> StubReply {
        .http(status: status, body: Data())
    }

    static func body(_ body: Data) -> StubReply {
        .http(status: 200, body: body)
    }
}

/// Stands in for the network under `ImmichAPI`: answers every request from a script and
/// records what was sent.
final class StubRequestExecutor: RequestExecuting, @unchecked Sendable {
    typealias Route = @Sendable (URLRequest) async throws -> StubReply

    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    private var queue: [StubReply]
    private let route: Route?

    /// Answers requests in order with `replies`; a request beyond the script fails.
    init(_ replies: [StubReply] = []) {
        queue = replies
        route = nil
    }

    /// Answers each request by what it asks for, for callers that issue requests concurrently.
    init(route: @escaping Route) {
        queue = []
        self.route = route
    }

    var requests: [URLRequest] {
        lock.withLock { recorded }
    }

    func execute(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let scripted: StubReply? = lock.withLock {
            recorded.append(request)
            return queue.isEmpty ? nil : queue.removeFirst()
        }

        let reply: StubReply
        if let route {
            reply = try await route(request)
        } else if let scripted {
            reply = scripted
        } else {
            throw URLError(.resourceUnavailable)
        }

        let url = request.url ?? URL(fileURLWithPath: "/")
        switch reply {
        case let .http(status, body):
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
            return (body, response ?? URLResponse())
        case .nonHTTP:
            return (
                Data(),
                URLResponse(url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil)
            )
        case let .failure(error):
            throw error
        }
    }
}

extension URLRequest {
    /// The request's query items as a dictionary.
    var sentQuery: [String: String] {
        guard let url, let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            return [:]
        }
        return Dictionary(items.map { ($0.name, $0.value ?? "") }) { first, _ in first }
    }

    /// The request's JSON body as a dictionary, `nil` when there is none.
    var sentJSON: [String: Any]? {
        guard let httpBody else { return nil }
        return (try? JSONSerialization.jsonObject(with: httpBody)) as? [String: Any]
    }
}

/// `ImmichAPIError` without its payloads' details, so that a thrown error can be compared.
enum ImmichAPIFailure: Equatable {
    case missingConfig
    case badUrl
    case badResponse
    case badJsonResponse
    case httpErrorCode(Int)
    case unknownError
    case unauthorized
    case other(String)
}

/// The error `operation` throws, `nil` when it succeeds.
func apiError(of operation: () async throws -> Void) async -> ImmichAPIFailure? {
    do {
        try await operation()
        return nil
    } catch let error as ImmichAPIError {
        switch error {
        case .missingConfig: return .missingConfig
        case .badUrl: return .badUrl
        case .badResponse: return .badResponse
        case .badJsonResponse: return .badJsonResponse
        case let .httpErrorCode(statusCode): return .httpErrorCode(statusCode)
        case .unknownError: return .unknownError
        case .unauthorized: return .unauthorized
        }
    } catch {
        return .other(String(describing: type(of: error)))
    }
}
