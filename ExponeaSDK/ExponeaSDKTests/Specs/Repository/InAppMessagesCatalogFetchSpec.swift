//
//  InAppMessagesCatalogFetchSpec.swift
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

final class InAppMessagesCatalogFetchSpec: QuickSpec {

    override func spec() {
        let customerIds = ["cookie": "c1"]

        func json(_ object: Any) -> Data {
            (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
        }

        func catalogEntry(id: String) -> [String: Any] {
            [
                "id": id,
                "name": "Catalog \(id)",
                "frequency": "always",
                "date_filter": ["enabled": false],
                "trigger": ["event_type": "session_start", "filter": [Any]()],
                "load_priority": 1,
                "load_delay": 0
            ]
        }

        func fullMessage(id: String) -> [String: Any] {
            let sample = SampleInAppMessage.samplePayload.data(using: .utf8) ?? Data()
            var message = (try? JSONSerialization.jsonObject(with: sample) as? [String: Any]) ?? [:]
            message["id"] = id
            // The sample keeps the non-rich payload under "oldPayload"; the backend sends it as "payload".
            message["payload"] = message.removeValue(forKey: "oldPayload")
            return message
        }

        /// Stubs one endpoint by path suffix and records every request it receives.
        func stub(
            pathSuffix: String,
            statusCode: Int = 200,
            body: Data,
            record: @escaping (URLRequest) -> Void = { _ in }
        ) {
            MockingjayProtocol.addStub(
                matcher: { $0.url?.path.hasSuffix(pathSuffix) == true },
                builder: { request in
                    record(request)
                    let response = HTTPURLResponse(
                        url: request.url ?? URL(string: "https://mock-url")!,
                        statusCode: statusCode,
                        httpVersion: nil,
                        headerFields: nil
                    )!
                    return .success(response, .content(body))
                }
            )
        }

        /// Stubs one endpoint by path suffix with a transport error.
        func stubNetworkError(pathSuffix: String) {
            MockingjayProtocol.addStub(
                matcher: { $0.url?.path.hasSuffix(pathSuffix) == true },
                builder: { _ in .failure(NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)) }
            )
        }

        func requestBody(_ request: URLRequest) -> [String: Any]? {
            let data: Data? = request.httpBodyStream?.readFully()
            return data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        }

        var logger: MockLogger!
        var originalLogger: Logger!

        beforeEach {
            originalLogger = Exponea.logger
            logger = MockLogger()
            logger.logLevel = .verbose
            Exponea.logger = logger
        }

        afterEach {
            NetworkStubbing.unstubNetwork()
            MobileBundleLoader.shared.clear()
            Exponea.logger = originalLogger
        }

        describe("In-app messages catalog fetch") {
            for configuration in TestConfigParams.configurations {
                context(configuration.integrationConfig.type.rawValue) {
                    var repository: ServerRepository!

                    beforeEach {
                        repository = ServerRepository(configuration: configuration)
                    }

                    func fetchCatalog() -> Result<InAppMessagesResponse>? {
                        var fetchResult: Result<InAppMessagesResponse>?
                        waitUntil(timeout: .seconds(5)) { done in
                            repository.fetchInAppMessages(for: customerIds) { result in
                                fetchResult = result
                                done()
                            }
                        }
                        return fetchResult
                    }

                    func fetchContent(id: String) -> Result<InAppMessage?>? {
                        var fetchResult: Result<InAppMessage?>?
                        waitUntil(timeout: .seconds(5)) { done in
                            repository.fetchInAppMessageContent(id: id, for: customerIds) { result in
                                fetchResult = result
                                done()
                            }
                        }
                        return fetchResult
                    }

                    context("when the bundle has a catalog") {
                        it("should return catalog entries without posting to inappmessages") {
                            var contentRequests = 0
                            stub(
                                pathSuffix: "/bundle-ios.json",
                                body: json(["success": true, "in_app_messages": [catalogEntry(id: "m1")]])
                            )
                            stub(
                                pathSuffix: "/inappmessages",
                                body: json(["success": true, "data": [fullMessage(id: "m1")]]),
                                record: { _ in contentRequests += 1 }
                            )
                            guard case let .success(response) = fetchCatalog() else {
                                return fail("Expected success")
                            }
                            expect(response.success).to(beTrue())
                            expect(response.data?.map(\.id)).to(equal(["m1"]))
                            expect(response.data?.first?.isCatalogEntry).to(beTrue())
                            expect(contentRequests).to(equal(0))
                        }

                        it("should share one bundle request with static content blocks") {
                            var bundleRequests = 0
                            stub(
                                pathSuffix: "/bundle-ios.json",
                                body: json([
                                    "success": true,
                                    "in_app_messages": [catalogEntry(id: "m1")],
                                    "in_app_content_blocks": [Any]()
                                ]),
                                record: { _ in bundleRequests += 1 }
                            )
                            var catalogResult: Result<InAppMessagesResponse>?
                            var blocksResult: Result<InAppContentBlocksDataResponse>?
                            waitUntil(timeout: .seconds(5)) { done in
                                let group = DispatchGroup()
                                group.enter()
                                group.enter()
                                repository.fetchInAppMessages(for: customerIds) { catalogResult = $0; group.leave() }
                                repository.getInAppContentBlocks { blocksResult = $0; group.leave() }
                                group.notify(queue: .main) { done() }
                            }
                            guard case .success = catalogResult, case .success = blocksResult else {
                                return fail("Expected both to succeed, got \(String(describing: catalogResult)), \(String(describing: blocksResult))")
                            }
                            expect(bundleRequests).to(equal(1))
                        }
                    }

                    context("when the bundle has no usable catalog") {
                        struct FallbackCase {
                            let name: String
                            let reason: String
                            let stubBundle: () -> Void
                        }
                        let cases: [FallbackCase] = [
                            FallbackCase(name: "a network error", reason: "bundle network error", stubBundle: {
                                stubNetworkError(pathSuffix: "/bundle-ios.json")
                            }),
                            FallbackCase(name: "HTTP 500", reason: "bundle code=500", stubBundle: {
                                stub(pathSuffix: "/bundle-ios.json", statusCode: 500, body: Data())
                            }),
                            FallbackCase(name: "invalid JSON", reason: "invalid in-app message catalog", stubBundle: {
                                stub(pathSuffix: "/bundle-ios.json", body: Data("not json".utf8))
                            }),
                            FallbackCase(name: "a malformed catalog entry", reason: "invalid in-app message catalog", stubBundle: {
                                stub(
                                    pathSuffix: "/bundle-ios.json",
                                    body: json(["success": true, "in_app_messages": [["id": "m1"]]])
                                )
                            }),
                            FallbackCase(name: "success false", reason: "bundle without in-app message catalog", stubBundle: {
                                stub(
                                    pathSuffix: "/bundle-ios.json",
                                    body: json(["success": false, "in_app_messages": [catalogEntry(id: "m1")]])
                                )
                            }),
                            FallbackCase(name: "no in_app_messages", reason: "bundle without in-app message catalog", stubBundle: {
                                stub(pathSuffix: "/bundle-ios.json", body: json(["success": true]))
                            })
                        ]
                        for fallbackCase in cases {
                            context("with \(fallbackCase.name)") {
                                var fullFetchBodies: [[String: Any]] = []
                                var fullFetchTimeouts: [TimeInterval] = []

                                beforeEach {
                                    fullFetchBodies = []
                                    fullFetchTimeouts = []
                                    fallbackCase.stubBundle()
                                    stub(
                                        pathSuffix: "/inappmessages",
                                        body: json(["success": true, "data": [fullMessage(id: "m1")]]),
                                        record: {
                                            fullFetchBodies.append(requestBody($0) ?? [:])
                                            fullFetchTimeouts.append($0.timeoutInterval)
                                        }
                                    )
                                }

                                it("should POST the full fetch once without message ids") {
                                    _ = fetchCatalog()
                                    expect(fullFetchTimeouts.first).toNot(equal(10))
                                    expect(fullFetchBodies.count).to(equal(1))
                                    expect(fullFetchBodies.first?["message_ids"]).to(beNil())
                                    expect(fullFetchBodies.first?["customer_ids"] as? [String: String])
                                        .to(equal(customerIds))
                                }

                                it("should return the full messages with content") {
                                    guard case let .success(response) = fetchCatalog() else {
                                        return fail("Expected success")
                                    }
                                    expect(response.data?.map(\.id)).to(equal(["m1"]))
                                    expect(response.data?.first?.isCatalogEntry).to(beFalse())
                                    expect(response.data?.first?.hasPayload()).to(beTrue())
                                }

                                it("should log the fallback reason") {
                                    _ = fetchCatalog()
                                    let expected = "[InApp] Fetching in-app messages with content (\(fallbackCase.reason))"
                                    expect(logger.messages.contains { $0.contains(expected) }).to(beTrue())
                                }
                            }
                        }

                        it("should still fail the content block fetch on invalid JSON") {
                            stub(pathSuffix: "/bundle-ios.json", body: Data("not json".utf8))
                            var fetchResult: Result<InAppContentBlocksDataResponse>?
                            waitUntil(timeout: .seconds(5)) { done in
                                repository.getInAppContentBlocks { result in
                                    fetchResult = result
                                    done()
                                }
                            }
                            guard case .failure = fetchResult else {
                                return fail("Expected failure")
                            }
                        }
                    }

                    context("when in-app messages offline mode is enabled") {
                        var bundleRequests = 0
                        var fullFetchBodies: [[String: Any]] = []

                        beforeEach {
                            bundleRequests = 0
                            fullFetchBodies = []
                            var offline = configuration
                            offline.inAppMessagesOfflineEnabled = true
                            repository = ServerRepository(configuration: offline)
                            stub(
                                pathSuffix: "/bundle-ios.json",
                                body: json(["success": true, "in_app_messages": [catalogEntry(id: "m1")]]),
                                record: { _ in bundleRequests += 1 }
                            )
                            stub(
                                pathSuffix: "/inappmessages",
                                body: json(["success": true, "data": [fullMessage(id: "m1")]]),
                                record: { fullFetchBodies.append(requestBody($0) ?? [:]) }
                            )
                        }

                        it("should not request the bundle") {
                            _ = fetchCatalog()
                            expect(bundleRequests).to(equal(0))
                        }

                        it("should POST the full fetch once without message ids") {
                            guard case let .success(response) = fetchCatalog() else {
                                return fail("Expected success")
                            }
                            expect(fullFetchBodies.count).to(equal(1))
                            expect(fullFetchBodies.first?["message_ids"]).to(beNil())
                            expect(response.data?.first?.hasPayload()).to(beTrue())
                        }

                        it("should log the catalog disabled reason") {
                            _ = fetchCatalog()
                            let expected = "[InApp] Fetching in-app messages with content (catalog disabled)"
                            expect(logger.messages.contains { $0.contains(expected) }).to(beTrue())
                        }
                    }

                    context("when fetching content for one message") {
                        it("should POST customer ids, device and the message id") {
                            var body: [String: Any]?
                            var timeout: TimeInterval?
                            stub(
                                pathSuffix: "/inappmessages",
                                body: json(["success": true, "data": [fullMessage(id: "m1")]]),
                                record: { body = requestBody($0); timeout = $0.timeoutInterval }
                            )
                            _ = fetchContent(id: "m1")
                            expect(timeout).to(equal(10))
                            expect(body?["customer_ids"] as? [String: String]).to(equal(customerIds))
                            expect(body?["device"] as? String).to(equal("ios"))
                            expect(body?["message_ids"] as? [String]).to(equal(["m1"]))
                        }

                        it("should return the message with the requested id") {
                            stub(
                                pathSuffix: "/inappmessages",
                                body: json(["success": true, "data": [fullMessage(id: "other"), fullMessage(id: "m1")]])
                            )
                            guard case let .success(message) = fetchContent(id: "m1") else {
                                return fail("Expected success")
                            }
                            expect(message?.id).to(equal("m1"))
                            expect(message?.hasPayload()).to(beTrue())
                        }

                        it("should return nil when data is empty") {
                            stub(pathSuffix: "/inappmessages", body: json(["success": true, "data": [Any]()]))
                            guard case let .success(message) = fetchContent(id: "m1") else {
                                return fail("Expected success")
                            }
                            expect(message).to(beNil())
                        }

                        it("should return nil when no message matches the id") {
                            stub(
                                pathSuffix: "/inappmessages",
                                body: json(["success": true, "data": [fullMessage(id: "other")]])
                            )
                            guard case let .success(message) = fetchContent(id: "m1") else {
                                return fail("Expected success")
                            }
                            expect(message).to(beNil())
                        }

                        it("should fail on an HTTP error") {
                            stub(pathSuffix: "/inappmessages", statusCode: 500, body: Data())
                            guard case .failure = fetchContent(id: "m1") else {
                                return fail("Expected failure")
                            }
                        }

                        it("should fail on a malformed response") {
                            stub(pathSuffix: "/inappmessages", body: Data("not json".utf8))
                            guard case .failure = fetchContent(id: "m1") else {
                                return fail("Expected failure")
                            }
                        }

                        it("should fail without a request when the request cannot be started") {
                            var contentRequests = 0
                            stub(
                                pathSuffix: "/inappmessages",
                                body: json(["success": true, "data": [fullMessage(id: "m1")]]),
                                record: { _ in contentRequests += 1 }
                            )
                            // A space in the project token makes the URL invalid.
                            var broken = configuration
                            broken.integrationConfig = Exponea.ProjectSettings(
                                projectToken: "bad token",
                                authorization: .none
                            )
                            repository = ServerRepository(configuration: broken)
                            guard case .failure = fetchContent(id: "m1") else {
                                return fail("Expected failure")
                            }
                            expect(contentRequests).to(equal(0))
                        }
                    }
                }
            }
        }
    }
}
