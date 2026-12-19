import Foundation
@testable import ImmichAPI
import Testing

private struct Ping: Decodable, Equatable {
    let ok: Bool
}

private let apiKeyConfig = ImmichAPIConfig(baseURL: "http://immich.test", auth: .apiKey("secret"))
private let emailConfig = ImmichAPIConfig(
    baseURL: "http://immich.test",
    auth: .emailAndPassword(email: "me@immich.test", password: "hunter2")
)

private let okPing = StubReply.json(#"{"ok":true}"#)

/// Everything that reads or resets the process-wide session token: the email/password login
/// and the 401 retry. Serialized, and every test starts logged out, because the token lives in
/// `ImmichAPIAuthenticator.shared`.
@Suite(.serialized) struct ImmichAPISessionTests {
    private let login1 = StubReply.json(#"{"accessToken":"token-1"}"#, status: 201)
    private let login2 = StubReply.json(#"{"accessToken":"token-2"}"#, status: 201)

    init() async {
        await ImmichAPIAuthenticator.shared.logout()
    }

    private func apiKeyAPI(_ stub: StubRequestExecutor) -> ImmichAPI {
        ImmichAPI(executor: stub, configProvider: { apiKeyConfig })
    }

    private func emailAPI(_ stub: StubRequestExecutor) -> ImmichAPI {
        ImmichAPI(executor: stub, configProvider: { emailConfig })
    }

    private func isLogin(_ request: URLRequest) -> Bool {
        request.url?.path == "/api/auth/login"
    }

    private func sessionToken(_ request: URLRequest) -> String? {
        request.value(forHTTPHeaderField: "x-immich-session-token")
    }

    // MARK: 401 retry

    @Test func retriesOnceAfterUnauthorized() async throws {
        let stub = StubRequestExecutor([.status(401), okPing])
        let api = apiKeyAPI(stub)

        let ping: Ping = try await api.loadObject(path: "/api/ping", queryParams: [:])

        #expect(ping == Ping(ok: true))
        #expect(stub.requests.count == 2)
    }

    @Test func aSecondUnauthorizedIsThrown() async {
        let stub = StubRequestExecutor([.status(401), .status(401), okPing])
        let api = apiKeyAPI(stub)

        let error = await apiError { let _: Ping = try await api.loadObject(path: "/api/ping", queryParams: [:]) }

        #expect(error == .unauthorized)
        #expect(stub.requests.count == 2)
    }

    @Test func everyKindOfRequestRetriesOnceAfterUnauthorized() async throws {
        let stub = StubRequestExecutor([
            .status(401), okPing,
            .status(401), .json("[]"),
            .status(401), .body(Data([7])),
            .status(401), .status(204)
        ])
        let api = apiKeyAPI(stub)

        let posted: Ping = try await api.postObject(path: "/api/ping", jsonPayload: ["a": 1])
        let array: [Ping] = try await api.loadArray(path: "/api/pings", queryParams: nil)
        let media = try await api.loadMedia(path: "/api/media", queryParams: nil)
        try await api.sendRequest(httpMethod: "DELETE", path: "/api/thing")

        #expect(posted == Ping(ok: true))
        #expect(array.isEmpty)
        #expect(media == Data([7]))
        #expect(stub.requests.map(\.httpMethod) == ["POST", "POST", "GET", "GET", "GET", "GET", "DELETE", "DELETE"])
        // the retried POST carries its body again
        #expect(stub.requests[1].sentJSON?["a"] as? Int == 1)
    }

    // MARK: email and password

    @Test func logsInWithEmailAndPasswordThenSendsTheSessionToken() async throws {
        let stub = StubRequestExecutor([login1, okPing])
        let api = emailAPI(stub)

        let ping: Ping = try await api.loadObject(path: "/api/ping", queryParams: [:])

        #expect(ping == Ping(ok: true))
        try #require(stub.requests.count == 2)
        let login = stub.requests[0]
        #expect(login.httpMethod == "POST")
        #expect(login.url?.absoluteString == "http://immich.test/api/auth/login")
        #expect(login.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(login.sentJSON as? [String: String] == ["email": "me@immich.test", "password": "hunter2"])
        #expect(sessionToken(login) == nil)
        #expect(login.value(forHTTPHeaderField: "x-api-key") == nil)

        let request = stub.requests[1]
        #expect(request.url?.path == "/api/ping")
        #expect(sessionToken(request) == "token-1")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == nil)
    }

    @Test func reusesTheSessionTokenAcrossRequestsAndClients() async throws {
        let stub = StubRequestExecutor([login1, okPing, okPing, okPing])

        let _: Ping = try await emailAPI(stub).loadObject(path: "/api/ping", queryParams: nil)
        let _: Ping = try await emailAPI(stub).loadObject(path: "/api/ping", queryParams: nil)
        let _: Ping = try await emailAPI(stub).postObject(path: "/api/ping", jsonPayload: [:])

        #expect(stub.requests.count(where: isLogin) == 1)
        #expect(stub.requests.dropFirst().map(sessionToken) == ["token-1", "token-1", "token-1"])
    }

    @Test func logsInAgainAfterUnauthorized() async throws {
        let stub = StubRequestExecutor([login1, .status(401), login2, okPing])
        let api = emailAPI(stub)

        let ping: Ping = try await api.loadObject(path: "/api/ping", queryParams: nil)

        #expect(ping == Ping(ok: true))
        #expect(stub.requests.map(isLogin) == [true, false, true, false])
        #expect(sessionToken(stub.requests[1]) == "token-1")
        #expect(sessionToken(stub.requests[3]) == "token-2")
    }

    @Test func aSecondUnauthorizedAfterLoggingInAgainIsThrown() async {
        let stub = StubRequestExecutor([login1, .status(401), login2, .status(401), okPing])
        let api = emailAPI(stub)

        let error = await apiError { let _: Ping = try await api.loadObject(path: "/api/ping", queryParams: nil) }

        #expect(error == .unauthorized)
        #expect(stub.requests.count == 4)
    }

    @Test func aRejectedLoginIsTriedOnceMoreThenThrown() async {
        let stub = StubRequestExecutor([.status(401), .status(401), okPing])
        let api = emailAPI(stub)

        let error = await apiError { let _: Ping = try await api.loadObject(path: "/api/ping", queryParams: nil) }

        #expect(error == .unauthorized)
        #expect(stub.requests.map(isLogin) == [true, true])
    }

    @Test func aFailedLoginKeepsNoTokenSoTheNextRequestLogsIn() async throws {
        let stub = StubRequestExecutor([.status(500), login1, okPing])
        let api = emailAPI(stub)

        let error = await apiError { let _: Ping = try await api.loadObject(path: "/api/ping", queryParams: nil) }
        let ping: Ping = try await api.loadObject(path: "/api/ping", queryParams: nil)

        #expect(error == .httpErrorCode(500))
        #expect(ping == Ping(ok: true))
        #expect(stub.requests.map(isLogin) == [true, true, false])
        #expect(sessionToken(stub.requests[2]) == "token-1")
    }

    @Test func aLoginAnswerWithoutATokenIsABadJsonResponse() async {
        let stub = StubRequestExecutor([.json(#"{"userId":"u-1"}"#)])

        let error = await apiError { let _: Ping = try await emailAPI(stub).loadObject(path: "/p", queryParams: nil) }

        #expect(error == .badJsonResponse)
        #expect(stub.requests.count == 1)
    }

    @Test func logoutForgetsTheToken() async throws {
        let stub = StubRequestExecutor([login1, okPing, login2, okPing])
        let api = emailAPI(stub)

        let _: Ping = try await api.loadObject(path: "/api/ping", queryParams: nil)
        await ImmichAPIAuthenticator.shared.logout()
        let _: Ping = try await api.loadObject(path: "/api/ping", queryParams: nil)

        #expect(stub.requests.map(isLogin) == [true, false, true, false])
        #expect(sessionToken(stub.requests[3]) == "token-2")
    }

    @Test func concurrentRequestsShareOneLogin() async throws {
        let stub = StubRequestExecutor { request in
            guard request.url?.path == "/api/auth/login" else { return .json(#"{"ok":true}"#) }
            // keep the login in flight long enough for the other requests to queue up behind it
            try await Task.sleep(for: .milliseconds(50))
            return .json(#"{"accessToken":"token-1"}"#)
        }
        let api = emailAPI(stub)

        try await withThrowingTaskGroup(of: Ping.self) { group in
            for _ in 0 ..< 4 {
                group.addTask { try await api.loadObject(path: "/api/ping", queryParams: nil) }
            }
            for try await ping in group {
                #expect(ping == Ping(ok: true))
            }
        }

        #expect(stub.requests.count(where: isLogin) == 1)
        let pings = stub.requests.filter { !isLogin($0) }
        #expect(pings.count == 4)
        #expect(pings.allSatisfy { sessionToken($0) == "token-1" })
    }

    @Test func concurrentRequestsAllFailWhenTheLoginFails() async {
        let stub = StubRequestExecutor { request in
            guard request.url?.path == "/api/auth/login" else { return .json(#"{"ok":true}"#) }
            try await Task.sleep(for: .milliseconds(50))
            return .status(500)
        }
        let api = emailAPI(stub)

        let errors = await withTaskGroup(of: ImmichAPIFailure?.self) { group in
            for _ in 0 ..< 4 {
                group.addTask {
                    await apiError { let _: Ping = try await api.loadObject(path: "/api/ping", queryParams: nil) }
                }
            }
            var errors: [ImmichAPIFailure?] = []
            for await error in group {
                errors.append(error)
            }
            return errors
        }

        #expect(errors == Array(repeating: .httpErrorCode(500), count: 4))
        #expect(stub.requests.allSatisfy(isLogin))
    }

    @Test func queryAuthUsesTheSessionKey() async throws {
        let stub = StubRequestExecutor([login1])

        let url = try await emailAPI(stub).getUrlWithQueryAuth(
            path: "/api/assets/a/video/playback",
            queryParams: nil
        )

        #expect(url.absoluteString == "http://immich.test/api/assets/a/video/playback?sessionKey=token-1")
        #expect(stub.requests.map(isLogin) == [true])
    }

    @Test func mediaAuthHeadersCarryTheSessionToken() async throws {
        let stub = StubRequestExecutor([login1])

        let headers = try await emailAPI(stub).mediaAuthHeaders()

        #expect(headers == ["x-immich-session-token": "token-1"])
    }

    @Test func loggingInWithAnApiKeyConfigIsAnError() async {
        let stub = StubRequestExecutor([login1])

        let error = await apiError {
            _ = try await ImmichAPIAuthenticator.shared.login(config: apiKeyConfig, executor: stub)
        }

        #expect(error == .unknownError)
        #expect(stub.requests.isEmpty)
    }
}
