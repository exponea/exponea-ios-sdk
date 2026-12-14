//
//  MobileBundleLoaderSpec.swift
//  ExponeaSDKTests
//
//  Copyright © 2026 Exponea. All rights reserved.
//

import Foundation
import Quick
import Nimble
import Mockingjay

@testable import ExponeaSDK
@testable import ExponeaSDKShared

final class MobileBundleLoaderSpec: QuickSpec {

    override func spec() {
        afterEach {
            NetworkStubbing.unstubNetwork()
        }

        describe("MobileBundleLoader") {
            for configuration in TestConfigParams.configurations {
                context(configuration.integrationConfig.type.rawValue) {
                    var repository: ServerRepository!
                    var loader: MobileBundleLoader!

                    beforeEach {
                        repository = ServerRepository(configuration: configuration)
                        loader = MobileBundleLoader()
                    }

                    func load() -> (result: Result<Data>?, onMainThread: Bool) {
                        var loadResult: Result<Data>?
                        var onMainThread = true
                        waitUntil(timeout: .seconds(5)) { done in
                            loader.load(
                                router: repository.makeRouter(for: .inAppContentBlocks),
                                session: repository.session
                            ) { result, _ in
                                loadResult = result
                                onMainThread = Thread.isMainThread
                                done()
                            }
                        }
                        return (loadResult, onMainThread)
                    }

                    it("should deliver the raw bundle body unchanged off the main thread") {
                        // Not JSON on purpose: the loader must not decode, each consumer decodes its own part
                        let body = "raw bundle body".data(using: .utf8)!
                        var request: URLRequest?
                        NetworkStubbing.stubNetwork(
                            forIntegrationType: configuration.integrationConfig.type,
                            withStatusCode: 200,
                            withResponseData: body,
                            withRequestHook: { request = $0 }
                        )
                        let loaded = load()
                        guard case let .success(data) = loaded.result else {
                            return fail("Expected success, got \(String(describing: loaded.result))")
                        }
                        expect(data).to(equal(body))
                        expect(loaded.onMainThread).to(beFalse())
                        expect(request?.httpMethod).to(equal("GET"))
                        expect(request?.url?.path).to(endWith("/bundle-ios.json"))
                        expect(request?.url?.query).to(equal("compatibility=3"))
                    }

                    it("should fail on a server error") {
                        NetworkStubbing.stubNetwork(
                            forIntegrationType: configuration.integrationConfig.type,
                            withStatusCode: 500,
                            withResponseData: Data()
                        )
                        let loaded = load()
                        guard case .failure = loaded.result else {
                            return fail("Expected failure, got \(String(describing: loaded.result))")
                        }
                        expect(loaded.onMainThread).to(beFalse())
                    }

                    describe("memo") {
                        let ttl: TimeInterval = 5
                        let validBody = (try? JSONSerialization.data(withJSONObject: ["success": true, "in_app_content_blocks": [Any]()])) ?? Data()
                        let otherBody = (try? JSONSerialization.data(withJSONObject: ["success": true, "in_app_messages": [Any]()])) ?? Data()
                        var now = Date(timeIntervalSince1970: 1_000)
                        var requests: RecordedRequests!
                        var memoLoader: MobileBundleLoader!

                        beforeEach {
                            now = Date(timeIntervalSince1970: 1_000)
                            requests = RecordedRequests()
                            memoLoader = MobileBundleLoader(now: { now })
                        }

                        /// Answers the n-th bundle request (0-based) with `respond(n, request)`.
                        func stubBundle(_ respond: @escaping (Int, URLRequest) -> StubResponse) {
                            MockingjayProtocol.addStub(
                                // Other specs' SDK instances can still load bundles; count only this spec's projects.
                                matcher: { request in
                                    guard let path = request.url?.path, path.hasSuffix("/bundle-ios.json") else { return false }
                                    let ownId: String
                                    switch configuration.integrationConfig.type {
                                    case .project(let projectToken): ownId = projectToken
                                    case .stream(let streamId): ownId = streamId
                                    }
                                    return path.contains(ownId) || path.contains("other-project-token")
                                },
                                builder: { request in
                                    let index = requests.append(request)
                                    let stubbed = respond(index, request)
                                    let response = HTTPURLResponse(
                                        url: request.url ?? URL(string: "https://mock-url")!,
                                        statusCode: stubbed.code,
                                        httpVersion: nil,
                                        headerFields: stubbed.headers
                                    )!
                                    return .success(response, stubbed.body.isEmpty ? .noContent : .content(stubbed.body))
                                }
                            )
                        }

                        func memoLoad(
                            router: RequestFactory? = nil,
                            times: Int = 1
                        ) -> [Result<Data>] {
                            var results: [Result<Data>] = []
                            waitUntil(timeout: .seconds(5)) { done in
                                for _ in 0..<times {
                                    memoLoader.load(
                                        router: router ?? repository.makeRouter(for: .inAppContentBlocks),
                                        session: repository.session
                                    ) { result, _ in
                                        DispatchQueue.main.async {
                                            results.append(result)
                                            if results.count == times { done() }
                                        }
                                    }
                                }
                            }
                            return results
                        }

                        func data(_ result: Result<Data>?) -> Data? {
                            if case let .success(data) = result { return data }
                            return nil
                        }

                        func ifNoneMatch(_ index: Int) -> String? {
                            requests.at(index)?.value(forHTTPHeaderField: "If-None-Match")
                        }

                        it("should share one request between concurrent loads") {
                            stubBundle { _, _ in StubResponse(code: 200, body: validBody, headers: [:]) }
                            let results = memoLoad(times: 3)
                            expect(requests.count).to(equal(1))
                            expect(results.map(data)).to(equal([validBody, validBody, validBody]))
                        }

                        it("should complete every joined caller on failure") {
                            stubBundle { _, _ in StubResponse(code: 500, body: Data(), headers: [:]) }
                            let results = memoLoad(times: 3)
                            expect(requests.count).to(equal(1))
                            expect(results.count).to(equal(3))
                            expect(results.allSatisfy { data($0) == nil }).to(beTrue())
                        }

                        it("should reuse a valid bundle within 5 s without a request") {
                            stubBundle { _, _ in StubResponse(code: 200, body: validBody, headers: [:]) }
                            _ = memoLoad()
                            now = now.addingTimeInterval(ttl - 0.1)
                            let second = memoLoad()
                            expect(requests.count).to(equal(1))
                            expect(data(second.first)).to(equal(validBody))
                        }

                        it("should not reuse a bundle without success true") {
                            let failed = (try? JSONSerialization.data(withJSONObject: ["success": false])) ?? Data()
                            stubBundle { _, _ in StubResponse(code: 200, body: failed, headers: [:]) }
                            _ = memoLoad()
                            _ = memoLoad()
                            expect(requests.count).to(equal(2))
                        }

                        it("should never reuse a failure") {
                            stubBundle { index, _ in index == 0 ? StubResponse(code: 500, body: Data(), headers: [:]) : StubResponse(code: 200, body: validBody, headers: [:]) }
                            _ = memoLoad()
                            let second = memoLoad()
                            expect(requests.count).to(equal(2))
                            expect(data(second.first)).to(equal(validBody))
                        }

                        it("should revalidate with If-None-Match after 5 s and reuse the body on 304") {
                            stubBundle { index, _ in
                                index == 0 ? StubResponse(code: 200, body: validBody, headers: ["ETag": "\"v1\""]) : StubResponse(code: 304, body: Data(), headers: [:])
                            }
                            _ = memoLoad()
                            now = now.addingTimeInterval(ttl + 0.1)
                            let second = memoLoad()
                            expect(requests.count).to(equal(2))
                            expect(ifNoneMatch(0)).to(beNil())
                            expect(ifNoneMatch(1)).to(equal("\"v1\""))
                            expect(data(second.first)).to(equal(validBody))
                        }

                        it("should bypass the URL cache so a 304 reaches the loader") {
                            stubBundle { index, _ in
                                index == 0 ? StubResponse(code: 200, body: validBody, headers: ["ETag": "\"v1\""]) : StubResponse(code: 304, body: Data(), headers: [:])
                            }
                            _ = memoLoad()
                            now = now.addingTimeInterval(ttl + 0.1)
                            _ = memoLoad()
                            expect(requests.count).to(equal(2))
                            expect(requests.at(0)?.cachePolicy).to(equal(.reloadIgnoringLocalCacheData))
                            expect(requests.at(1)?.cachePolicy).to(equal(.reloadIgnoringLocalCacheData))
                        }

                        it("should restart the 5 s window after a 304") {
                            stubBundle { index, _ in
                                index == 0 ? StubResponse(code: 200, body: validBody, headers: ["ETag": "\"v1\""]) : StubResponse(code: 304, body: Data(), headers: [:])
                            }
                            _ = memoLoad()
                            now = now.addingTimeInterval(ttl + 0.1)
                            _ = memoLoad()
                            now = now.addingTimeInterval(ttl - 0.1)
                            _ = memoLoad()
                            expect(requests.count).to(equal(2))
                        }

                        it("should fail on 304 to a request without ETag") {
                            stubBundle { _, _ in StubResponse(code: 304, body: Data(), headers: [:]) }
                            let results = memoLoad()
                            expect(requests.count).to(equal(1))
                            expect(data(results.first)).to(beNil())
                        }

                        it("should request again without ETag when the body was cleared before the 304") {
                            stubBundle { index, _ in
                                switch index {
                                case 0: return StubResponse(code: 200, body: validBody, headers: ["ETag": "\"v1\""])
                                case 1:
                                    memoLoader.clear()
                                    return StubResponse(code: 304, body: Data(), headers: [:])
                                default: return StubResponse(code: 200, body: otherBody, headers: ["ETag": "\"v2\""])
                                }
                            }
                            _ = memoLoad()
                            now = now.addingTimeInterval(ttl + 0.1)
                            let second = memoLoad()
                            expect(requests.count).to(equal(3))
                            expect(ifNoneMatch(1)).to(equal("\"v1\""))
                            expect(ifNoneMatch(2)).to(beNil())
                            expect(data(second.first)).to(equal(otherBody))
                        }

                        it("should not send an ETag after clear") {
                            stubBundle { _, _ in StubResponse(code: 200, body: validBody, headers: ["ETag": "\"v1\""]) }
                            _ = memoLoad()
                            memoLoader.clear()
                            _ = memoLoad()
                            expect(requests.count).to(equal(2))
                            expect(ifNoneMatch(1)).to(beNil())
                        }

                        it("should not store the response of a request started before clear") {
                            stubBundle { index, _ in
                                if index == 0 { memoLoader.clear() }
                                return StubResponse(code: 200, body: validBody, headers: ["ETag": "\"v1\""])
                            }
                            _ = memoLoad()
                            _ = memoLoad()
                            expect(requests.count).to(equal(2))
                            expect(ifNoneMatch(1)).to(beNil())
                        }

                        it("should not share between different keys") {
                            stubBundle { _, _ in StubResponse(code: 200, body: validBody, headers: [:]) }
                            let other = try! Configuration(
                                projectToken: "other-project-token",
                                authorization: .none,
                                baseUrl: configuration.baseUrl
                            )
                            _ = memoLoad()
                            _ = memoLoad(router: ServerRepository(configuration: other).makeRouter(for: .inAppContentBlocks))
                            expect(requests.count).to(equal(2))
                        }

                        describe("logs") {
                            var logger: MockLogger!
                            var originalLogger: Logger!

                            beforeEach {
                                originalLogger = Exponea.logger
                                logger = MockLogger()
                                logger.logLevel = .verbose
                                Exponea.logger = logger
                            }

                            afterEach {
                                Exponea.logger = originalLogger
                            }

                            func logged(_ text: String) -> Bool {
                                logger.messages.contains { $0.contains(text) }
                            }

                            it("should log a fresh fetch with its response code and ETag") {
                                stubBundle { _, _ in StubResponse(code: 200, body: validBody, headers: ["ETag": "\"v1\""]) }
                                _ = memoLoad()
                                expect(logged("[Bundle] Fetching bundle, revalidation=false")).to(beTrue())
                                expect(logged("[Bundle] Response code=200, etag=\"v1\"")).to(beTrue())
                            }

                            it("should log a caller that joins a running fetch") {
                                stubBundle { _, _ in StubResponse(code: 200, body: validBody, headers: [:]) }
                                _ = memoLoad(times: 2)
                                expect(requests.count).to(equal(1))
                                expect(logged("[Bundle] Joining running bundle fetch")).to(beTrue())
                            }

                            it("should log reuse of a bundle within the memo window") {
                                stubBundle { _, _ in StubResponse(code: 200, body: validBody, headers: [:]) }
                                _ = memoLoad()
                                now = now.addingTimeInterval(ttl - 1)
                                _ = memoLoad()
                                expect(logged("[Bundle] Reusing bundle fetched less than")).to(beTrue())
                            }

                            it("should log a revalidation and its 304") {
                                stubBundle { index, _ in
                                    index == 0
                                        ? StubResponse(code: 200, body: validBody, headers: ["ETag": "\"v1\""])
                                        : StubResponse(code: 304, body: Data(), headers: [:])
                                }
                                _ = memoLoad()
                                now = now.addingTimeInterval(ttl + 1)
                                _ = memoLoad()
                                expect(logged("[Bundle] Fetching bundle, revalidation=true")).to(beTrue())
                                expect(logged("[Bundle] Response code=304")).to(beTrue())
                            }

                            it("should log a request that cannot be started") {
                                // A space in the path makes the URL invalid, so the request is never sent.
                                let router = RequestFactory(
                                    exponeaIntegrationType: ExponeaProject(projectToken: "bad token", authorization: .none),
                                    route: .inAppContentBlocks
                                )
                                _ = memoLoad(router: router)
                                expect(logged("[Bundle] Unable to start bundle fetch")).to(beTrue())
                            }
                        }
                    }

                    it("should still load after clear") {
                        NetworkStubbing.stubNetwork(
                            forIntegrationType: configuration.integrationConfig.type,
                            withStatusCode: 200,
                            withResponseData: "body".data(using: .utf8)!
                        )
                        loader.clear()
                        guard case .success = load().result else {
                            return fail("Expected success after clear")
                        }
                    }

                    it("should complete every caller when the request cannot be started") {
                        // A space in the path makes the URL invalid, so the request is never sent.
                        let router = RequestFactory(
                            exponeaIntegrationType: ExponeaProject(projectToken: "bad token", authorization: .none),
                            route: .inAppContentBlocks
                        )
                        var requests = 0
                        NetworkStubbing.stubNetwork(
                            forIntegrationType: configuration.integrationConfig.type,
                            withStatusCode: 200,
                            withResponseData: Data(),
                            withRequestHook: { _ in requests += 1 }
                        )
                        for _ in 0..<2 {
                            var loadResult: Result<Data>?
                            waitUntil(timeout: .seconds(5)) { done in
                                loader.load(router: router, session: repository.session) { result, statusCode in
                                    expect(statusCode).to(beNil())
                                    loadResult = result
                                    done()
                                }
                            }
                            guard case .failure = loadResult else {
                                return fail("Expected failure, got \(String(describing: loadResult))")
                            }
                        }
                        expect(requests).to(equal(0))
                    }
                }
            }
        }
    }
}

/// Thread-safe record of stubbed requests; Mockingjay builders run off the main thread.
private final class RecordedRequests {
    private let lock = NSLock()
    private var items: [URLRequest] = []

    var count: Int {
        lock.lock(); defer { lock.unlock() }
        return items.count
    }

    /// Appends the request and returns its 0-based index.
    func append(_ request: URLRequest) -> Int {
        lock.lock(); defer { lock.unlock() }
        items.append(request)
        return items.count - 1
    }

    func at(_ index: Int) -> URLRequest? {
        lock.lock(); defer { lock.unlock() }
        return index < items.count ? items[index] : nil
    }
}

private struct StubResponse {
    let code: Int
    let body: Data
    let headers: [String: String]
}
