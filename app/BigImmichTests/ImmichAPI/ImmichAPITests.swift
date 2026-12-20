import Foundation
@testable import ImmichAPI
import Testing

private struct Ping: Decodable, Equatable {
    let ok: Bool
}

private func apiKeyAPI(_ stub: StubRequestExecutor, baseURL: String = "http://immich.test") -> ImmichAPI {
    ImmichAPI(executor: stub, configProvider: { ImmichAPIConfig(baseURL: baseURL, auth: .apiKey("secret")) })
}

private let okPing = StubReply.json(#"{"ok":true}"#)

/// Requests authenticated with an API key. None of these answers 401: that path resets the
/// shared session and lives in `ImmichAPISessionTests`.
struct ImmichAPIRequestTests {
    @Test func sendsApiKeyHeader() async throws {
        let stub = StubRequestExecutor([okPing])
        let api = apiKeyAPI(stub)

        let ping: Ping = try await api.loadObject(path: "/api/ping", queryParams: [:])

        #expect(ping == Ping(ok: true))
        #expect(stub.requests.first?.value(forHTTPHeaderField: "x-api-key") == "secret")
        #expect(stub.requests.first?.value(forHTTPHeaderField: "x-immich-session-token") == nil)
    }

    @Test func loadObjectSendsGetWithQueryAndNoBody() async throws {
        let stub = StubRequestExecutor([okPing])
        let api = apiKeyAPI(stub)

        let _: Ping = try await api.loadObject(path: "/api/ping", queryParams: ["shared": "true"])

        let request = try #require(stub.requests.first)
        #expect(stub.requests.count == 1)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "http://immich.test/api/ping?shared=true")
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Content-Type") == nil)
        // the api key travels in the header only
        #expect(request.sentQuery["apiKey"] == nil)
    }

    @Test func postObjectSendsJsonBody() async throws {
        let stub = StubRequestExecutor([okPing])
        let api = apiKeyAPI(stub)

        let ping: Ping = try await api.postObject(
            path: "/api/search/metadata",
            jsonPayload: ["albumIds": ["album-1"], "page": 2]
        )

        let request = try #require(stub.requests.first)
        #expect(ping == Ping(ok: true))
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "http://immich.test/api/search/metadata")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "secret")
        #expect(request.sentJSON?["albumIds"] as? [String] == ["album-1"])
        #expect(request.sentJSON?["page"] as? Int == 2)
        #expect(request.sentJSON?.count == 2)
    }

    @Test func aPayloadThatIsNotJsonFailsWithoutARequest() async {
        let stub = StubRequestExecutor([okPing])
        let api = apiKeyAPI(stub)

        let error = await apiError {
            let _: Ping = try await api.postObject(path: "/api/search/metadata", jsonPayload: ["when": Date()])
        }

        #expect(error == .unknownError)
        #expect(stub.requests.isEmpty)
    }

    @Test func loadArraySkipsInvalidElements() async throws {
        let stub = StubRequestExecutor([.json(#"[{"ok":true},{"nope":1},null,7,{"ok":false}]"#)])
        let api = apiKeyAPI(stub)

        let pings: [Ping] = try await api.loadArray(path: "/api/pings", queryParams: ["shared": "true"])

        #expect(pings == [Ping(ok: true), Ping(ok: false)])
        #expect(stub.requests.first?.httpMethod == "GET")
        #expect(stub.requests.first?.url?.absoluteString == "http://immich.test/api/pings?shared=true")
        #expect(stub.requests.first?.value(forHTTPHeaderField: "x-api-key") == "secret")
    }

    @Test func sendRequestUsesTheGivenMethodAndIgnoresTheBody() async throws {
        let stub = StubRequestExecutor([.status(204)])
        let api = apiKeyAPI(stub)

        try await api.sendRequest(httpMethod: "DELETE", path: "/api/sessions/s-1")

        let request = try #require(stub.requests.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.absoluteString == "http://immich.test/api/sessions/s-1")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "secret")
        #expect(request.httpBody == nil)
    }

    @Test func loadMediaReturnsTheBytesAndPrefersTheCache() async throws {
        let bytes = Data([0xFF, 0xD8, 0xFF, 0x00])
        let stub = StubRequestExecutor([.body(bytes)])
        let api = apiKeyAPI(stub)

        let data = try await api.loadMedia(path: "/api/assets/a/thumbnail", queryParams: ["size": "preview"])

        let request = try #require(stub.requests.first)
        #expect(data == bytes)
        #expect(request.httpMethod == "GET")
        #expect(request.url?.absoluteString == "http://immich.test/api/assets/a/thumbnail?size=preview")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "secret")
        #expect(request.cachePolicy == .returnCacheDataElseLoad)
    }

    @Test func jsonRequestsKeepTheDefaultCachePolicy() async throws {
        let stub = StubRequestExecutor([okPing])
        let api = apiKeyAPI(stub)

        let _: Ping = try await api.loadObject(path: "/api/ping", queryParams: nil)

        #expect(stub.requests.first?.cachePolicy == .useProtocolCachePolicy)
    }
}

struct ImmichAPIMediaRetryTests {
    private let bytes = Data([1, 2, 3])

    @Test func doesNotRetryAfterSuccess() async throws {
        let stub = StubRequestExecutor([.body(bytes)])
        let api = apiKeyAPI(stub)

        let data = try await api.loadMediaWithRetries(path: "/api/media", queryParams: nil, retries: 3)

        #expect(data == bytes)
        #expect(stub.requests.count == 1)
    }

    @Test func retriesAfterAServerErrorAndATransportError() async throws {
        let stub = StubRequestExecutor([.status(500), .failure(URLError(.timedOut)), .body(bytes)])
        let api = apiKeyAPI(stub)

        let data = try await api.loadMediaWithRetries(path: "/api/media", queryParams: ["size": "preview"], retries: 3)

        #expect(data == bytes)
        #expect(stub.requests.count == 3)
        #expect(stub.requests.allSatisfy { $0.url?.absoluteString == "http://immich.test/api/media?size=preview" })
    }

    @Test func givesUpAfterTheRequestedAttemptsWithTheLastError() async {
        let stub = StubRequestExecutor([.status(500), .status(503), .body(bytes)])
        let api = apiKeyAPI(stub)

        let error = await apiError {
            _ = try await api.loadMediaWithRetries(path: "/api/media", queryParams: nil, retries: 2)
        }

        #expect(error == .httpErrorCode(503))
        #expect(stub.requests.count == 2)
    }

    @Test(arguments: [408, 429, 500, 503])
    func retriesAStatusThatMayPass(status: Int) async throws {
        let stub = StubRequestExecutor([.status(status), .body(bytes)])
        let api = apiKeyAPI(stub)

        let data = try await api.loadMediaWithRetries(path: "/api/media", queryParams: nil, retries: 3)

        #expect(data == bytes)
        #expect(stub.requests.count == 2)
    }

    @Test(arguments: [400, 403, 404])
    func doesNotRetryAStatusThatCannotPass(status: Int) async {
        let stub = StubRequestExecutor([.status(status), .body(bytes)])
        let api = apiKeyAPI(stub)

        let error = await apiError {
            _ = try await api.loadMediaWithRetries(path: "/api/media", queryParams: nil, retries: 3)
        }

        #expect(error == .httpErrorCode(status))
        #expect(stub.requests.count == 1)
    }

    @Test func doesNotWaitToRetryWithoutAConfiguration() async {
        let api = ImmichAPI(executor: StubRequestExecutor(), configProvider: { nil })
        let clock = ContinuousClock()

        let start = clock.now
        let error = await apiError {
            _ = try await api.loadMediaWithRetries(path: "/api/media", queryParams: nil, retries: 3)
        }

        #expect(error == .missingConfig)
        // Each retry waits half a second; failing at once means none was attempted.
        #expect(clock.now - start < .milliseconds(400))
    }

    @Test func aSingleAttemptFailsWithoutRetrying() async {
        let stub = StubRequestExecutor([.status(404), .body(bytes)])
        let api = apiKeyAPI(stub)

        let error = await apiError {
            _ = try await api.loadMediaWithRetries(path: "/api/media", queryParams: nil, retries: 1)
        }

        #expect(error == .httpErrorCode(404))
        #expect(stub.requests.count == 1)
    }
}

struct ImmichAPIURLTests {
    private let noNetwork = StubRequestExecutor()

    @Test func queryAuthIncludesApiKey() async throws {
        let api = apiKeyAPI(noNetwork)

        let url = try await api.getUrlWithQueryAuth(
            path: "/api/asset/1/thumbnail",
            queryParams: ["size": "preview"]
        )

        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains(URLQueryItem(name: "apiKey", value: "secret")))
        #expect(query.contains(URLQueryItem(name: "size", value: "preview")))
        #expect(query.count == 2)
        #expect(noNetwork.requests.isEmpty)
    }

    @Test func queryAuthWithoutExtraParamsCarriesOnlyTheKey() async throws {
        let url = try await apiKeyAPI(noNetwork).getUrlWithQueryAuth(
            path: "/api/assets/a/video/playback",
            queryParams: nil
        )

        #expect(url.absoluteString == "http://immich.test/api/assets/a/video/playback?apiKey=secret")
    }

    @Test func mediaURLCarriesNoAuth() async throws {
        let api = apiKeyAPI(noNetwork)

        let plain = try await api.mediaURL(path: "/api/assets/a/video/stream/main.m3u8", queryParams: nil)
        let withQuery = try await api.mediaURL(path: "/api/media", queryParams: ["size": "preview"])

        #expect(plain.absoluteString == "http://immich.test/api/assets/a/video/stream/main.m3u8")
        #expect(withQuery.absoluteString == "http://immich.test/api/media?size=preview")
    }

    @Test func mediaAuthHeadersCarryTheApiKey() async throws {
        #expect(try await apiKeyAPI(noNetwork).mediaAuthHeaders() == ["x-api-key": "secret"])
    }

    @Test(arguments: [
        ("http://immich.test:2283", "http://immich.test:2283/api/ping"),
        ("http://immich.test/", "http://immich.test/api/ping"),
        ("https://home.test/immich", "https://home.test/immich/api/ping"),
        ("https://home.test/immich/", "https://home.test/immich/api/ping")
    ])
    func joinsThePathToTheBaseURL(baseURL: String, expected: String) async throws {
        let url = try await apiKeyAPI(noNetwork, baseURL: baseURL).mediaURL(path: "/api/ping", queryParams: nil)

        #expect(url.absoluteString == expected)
    }

    @Test func percentEncodesQueryValues() async throws {
        let url = try await apiKeyAPI(noNetwork).mediaURL(path: "/api/search", queryParams: ["q": "a b&c=d"])

        #expect(url.absoluteString == "http://immich.test/api/search?q=a%20b%26c%3Dd")
        #expect(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            == [URLQueryItem(name: "q", value: "a b&c=d")])
    }

    @Test(arguments: ["", "http://exa mple.test", "http://[::1"])
    func anUnparsableBaseURLIsABadUrl(baseURL: String) async {
        let stub = StubRequestExecutor([okPing])
        let api = apiKeyAPI(stub, baseURL: baseURL)

        #expect(await apiError { let _: Ping = try await api.loadObject(path: "/api/ping", queryParams: nil) } == .badUrl)
        #expect(await apiError { _ = try await api.loadMedia(path: "/api/media", queryParams: nil) } == .badUrl)
        #expect(await apiError { _ = try await api.mediaURL(path: "/api/media", queryParams: nil) } == .badUrl)
        #expect(await apiError { _ = try await api.getUrlWithQueryAuth(path: "/api/media", queryParams: nil) } == .badUrl)
        #expect(stub.requests.isEmpty)
    }
}

struct ImmichAPIErrorTests {
    private let missingConfigAPI = ImmichAPI(executor: StubRequestExecutor(), configProvider: { nil })

    @Test func missingConfigThrowsFromEveryEntryPoint() async {
        let api = missingConfigAPI

        #expect(await apiError { let _: Ping = try await api.loadObject(path: "/p", queryParams: nil) } == .missingConfig)
        #expect(await apiError { let _: Ping = try await api.postObject(path: "/p", jsonPayload: [:]) } == .missingConfig)
        #expect(await apiError { let _: [Ping] = try await api.loadArray(path: "/p", queryParams: nil) } == .missingConfig)
        #expect(await apiError { _ = try await api.loadMedia(path: "/p", queryParams: nil) } == .missingConfig)
        #expect(await apiError { try await api.sendRequest(httpMethod: "DELETE", path: "/p") } == .missingConfig)
        #expect(await apiError { _ = try await api.getUrlWithQueryAuth(path: "/p", queryParams: nil) } == .missingConfig)
        #expect(await apiError { _ = try await api.mediaURL(path: "/p", queryParams: nil) } == .missingConfig)
    }

    @Test func mediaAuthHeadersAreEmptyWithoutConfig() async throws {
        #expect(try await missingConfigAPI.mediaAuthHeaders().isEmpty)
    }

    @Test(arguments: [400, 403, 404, 500, 503])
    func mapsHttpErrorStatus(status: Int) async {
        let stub = StubRequestExecutor([.status(status), .status(status), .status(status), .status(status)])
        let api = apiKeyAPI(stub)

        #expect(await apiError { let _: Ping = try await api.loadObject(path: "/p", queryParams: nil) }
            == .httpErrorCode(status))
        #expect(await apiError { let _: Ping = try await api.postObject(path: "/p", jsonPayload: [:]) }
            == .httpErrorCode(status))
        #expect(await apiError { _ = try await api.loadMedia(path: "/p", queryParams: nil) } == .httpErrorCode(status))
        #expect(await apiError { try await api.sendRequest(httpMethod: "DELETE", path: "/p") } == .httpErrorCode(status))
        // an http error is final: only a 401 is retried
        #expect(stub.requests.count == 4)
    }

    @Test func statusesBelow400AreNotErrors() async throws {
        let stub = StubRequestExecutor([.json(#"{"ok":true}"#, status: 201), .status(304)])
        let api = apiKeyAPI(stub)

        let ping: Ping = try await api.postObject(path: "/p", jsonPayload: [:])
        try await api.sendRequest(httpMethod: "GET", path: "/p")

        #expect(ping == Ping(ok: true))
    }

    @Test func aNonHttpResponseIsABadResponse() async {
        let stub = StubRequestExecutor([.nonHTTP, .nonHTTP])
        let api = apiKeyAPI(stub)

        #expect(await apiError { let _: Ping = try await api.loadObject(path: "/p", queryParams: nil) } == .badResponse)
        #expect(await apiError { _ = try await api.loadMedia(path: "/p", queryParams: nil) } == .badResponse)
    }

    @Test func aTransportErrorIsPassedThrough() async {
        let stub = StubRequestExecutor([.failure(URLError(.notConnectedToInternet))])
        let api = apiKeyAPI(stub)

        await #expect(throws: URLError(.notConnectedToInternet)) {
            let _: Ping = try await api.loadObject(path: "/p", queryParams: nil)
        }
        #expect(stub.requests.count == 1)
    }

    @Test(arguments: [
        ("not json", "unexpected json response: Data corrupted"),
        ("", "unexpected json response: Data corrupted"),
        ("{}", "unexpected json response: Key 'ok' not found"),
        (#"{"ok":"yes"}"#, "unexpected json response: Type mismatch for type Bool"),
        ("null", "unexpected json response: Value not found")
    ])
    func describesWhyAnObjectCouldNotBeDecoded(body: String, expectedPrefix: String) async {
        let api = apiKeyAPI(StubRequestExecutor([.json(body)]))

        do {
            let _: Ping = try await api.loadObject(path: "/p", queryParams: nil)
            Issue.record("expected a bad json response")
        } catch let ImmichAPIError.badJsonResponse(description) {
            let message = ImmichAPIError.badJsonResponse(description: description).errorDescription ?? ""
            #expect(message.hasPrefix(expectedPrefix), "\(message)")
        } catch {
            Issue.record("unexpected error \(error)")
        }
    }

    @Test func aResponseThatIsNotAnArrayIsABadJsonResponse() async {
        let api = apiKeyAPI(StubRequestExecutor([okPing, .json("nope")]))

        #expect(await apiError { let _: [Ping] = try await api.loadArray(path: "/p", queryParams: nil) } == .badJsonResponse)
        #expect(await apiError { let _: [Ping] = try await api.loadArray(path: "/p", queryParams: nil) } == .badJsonResponse)
    }

    @Test func everyErrorHasADescription() {
        #expect(ImmichAPIError.missingConfig.errorDescription == "missing configuration")
        #expect(ImmichAPIError.badUrl.errorDescription == "broken url (possibly wrong configuration)")
        #expect(ImmichAPIError.badResponse.errorDescription == "bad response")
        #expect(ImmichAPIError.badJsonResponse(description: "boom").errorDescription == "unexpected json response: boom")
        #expect(ImmichAPIError.httpErrorCode(statusCode: 418).errorDescription == "http error code 418")
        #expect(ImmichAPIError.unknownError.errorDescription == "Unknown error")
        #expect(ImmichAPIError.unauthorized.errorDescription == "unauthorized")
        // what the UI shows for an error it did not expect
        #expect((ImmichAPIError.unauthorized as Error).localizedDescription == "unauthorized")
    }
}
