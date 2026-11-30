//
//  AnonymizeWithIntegrationAndCompletionSpec.swift
//  ExponeaSDKTests
//
//  Created by Bloomreach on 03/06/2026.
//  Copyright © 2026 Exponea. All rights reserved.
//

import Foundation
import Nimble
import Quick

@testable import ExponeaSDK
@testable import ExponeaSDKShared

final class AnonymizeWithIntegrationAndCompletionSpec: QuickSpec {

    override func spec() {
        describe("anonymize(exponeaIntegrationType:exponeaProjectMapping:completion:)") {

            beforeEach {
                IntegrationManager.shared.isStopped = false
                let database = try! DatabaseManager()
                try! database.clear()
            }

            afterEach {
                NetworkStubbing.unstubNetwork()
                IntegrationManager.shared.isStopped = false
            }

            context("Project mode switch") {

                it("invokes completion on the main thread after project switch") {
                    let exponea = ExponeaInternal()
                    Exponea.shared = exponea
                    Exponea.shared.configure(
                        Exponea.ProjectSettings(
                            projectToken: "mock-token",
                            authorization: .token("mock-token")
                        ),
                        pushNotificationTracking: .disabled,
                        flushingSetup: Exponea.FlushingSetup(mode: .manual)
                    )

                    waitUntil(timeout: .seconds(5)) { done in
                        Exponea.shared.anonymize(
                            exponeaIntegrationType: ExponeaProject(
                                projectToken: "other-mock-token",
                                authorization: .token("other-mock-token")
                            ),
                            exponeaProjectMapping: nil,
                            completion: {
                                expect(Thread.isMainThread).to(beTrue())
                                expect(
                                    (Exponea.shared.configuration?.integrationConfig as? Exponea.ProjectSettings)?.projectToken
                                ).to(equal("other-mock-token"))
                                done()
                            }
                        )
                    }
                }

                it("invokes completion exactly once") {
                    let exponea = ExponeaInternal()
                    Exponea.shared = exponea
                    Exponea.shared.configure(
                        Exponea.ProjectSettings(
                            projectToken: "mock-token",
                            authorization: .token("mock-token")
                        ),
                        pushNotificationTracking: .disabled,
                        flushingSetup: Exponea.FlushingSetup(mode: .manual)
                    )

                    var callCount = 0
                    Exponea.shared.anonymize(
                        exponeaIntegrationType: ExponeaProject(
                            projectToken: "other-mock-token",
                            authorization: .token("other-mock-token")
                        ),
                        exponeaProjectMapping: nil,
                        completion: {
                            callCount += 1
                        }
                    )

                    expect(callCount).toEventually(equal(1), timeout: .seconds(3))
                    // Drain the main runloop so any erroneously-queued additional
                    // DispatchQueue.main.async invocations of completion would be observed.
                    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
                    expect(callCount).to(equal(1))
                }

                it("invokes completion when a non-nil project mapping is supplied") {
                    let exponea = ExponeaInternal()
                    Exponea.shared = exponea
                    Exponea.shared.configure(
                        Exponea.ProjectSettings(
                            projectToken: "mock-token",
                            authorization: .token("mock-token")
                        ),
                        pushNotificationTracking: .disabled,
                        flushingSetup: Exponea.FlushingSetup(mode: .manual)
                    )

                    waitUntil(timeout: .seconds(5)) { done in
                        Exponea.shared.anonymize(
                            exponeaIntegrationType: ExponeaProject(
                                projectToken: "primary-mock-token",
                                authorization: .token("primary-mock-token")
                            ),
                            exponeaProjectMapping: [
                                .identifyCustomer: [
                                    ExponeaProject(
                                        projectToken: "secondary-mock-token",
                                        authorization: .token("secondary-mock-token")
                                    )
                                ]
                            ],
                            completion: {
                                done()
                            }
                        )
                    }
                }
            }

            context("Stream mode switch") {

                it("invokes completion on the main thread when no flush is required") {
                    let exponea = ExponeaInternal()
                    Exponea.shared = exponea
                    Exponea.shared.configure(
                        Exponea.StreamSettings(streamId: "mock-stream"),
                        pushNotificationTracking: .disabled,
                        flushingSetup: Exponea.FlushingSetup(mode: .manual)
                    )

                    waitUntil(timeout: .seconds(5)) { done in
                        Exponea.shared.anonymize(
                            exponeaIntegrationType: ExponeaIntegration(
                                streamId: "other-mock-stream"
                            ),
                            exponeaProjectMapping: nil,
                            completion: {
                                expect(Thread.isMainThread).to(beTrue())
                                expect(
                                    (Exponea.shared.configuration?.integrationConfig as? Exponea.StreamSettings)?.streamId
                                ).to(equal("other-mock-stream"))
                                done()
                            }
                        )
                    }
                }

                it("invokes completion on the main thread after the pre-anonymize flush") {
                    NetworkStubbing.stubNetwork(
                        forIntegrationType: .stream(streamId: "mock-stream"),
                        withStatusCode: 200,
                        withDelay: TimeInterval(0.1)
                    )

                    let exponea = ExponeaInternal()
                    Exponea.shared = exponea
                    Exponea.shared.configure(
                        Exponea.StreamSettings(streamId: "mock-stream"),
                        pushNotificationTracking: .disabled,
                        flushingSetup: Exponea.FlushingSetup(mode: .manual)
                    )
                    Exponea.shared.setSdkAuthToken(JwtAuthManagerSpec.createValidJwt())
                    expect(Exponea.shared.jwtAuthManager?.currentTokenSnapshot)
                        .toEventuallyNot(beNil(), timeout: .seconds(1))

                    waitUntil(timeout: .seconds(10)) { done in
                        Exponea.shared.anonymize(
                            exponeaIntegrationType: ExponeaIntegration(
                                streamId: "other-mock-stream"
                            ),
                            exponeaProjectMapping: nil,
                            completion: {
                                expect(Thread.isMainThread).to(beTrue())
                                done()
                            }
                        )
                    }
                }
            }

            context("When integration manager stops mid-anonymize") {

                it("invokes completion on the main thread via the in-flight isStopped guard") {
                    NetworkStubbing.stubNetwork(
                        forIntegrationType: .stream(streamId: "mock-stream"),
                        withStatusCode: 200,
                        withDelay: TimeInterval(0.5)
                    )

                    let exponea = ExponeaInternal()
                    Exponea.shared = exponea
                    Exponea.shared.configure(
                        Exponea.StreamSettings(streamId: "mock-stream"),
                        pushNotificationTracking: .disabled,
                        flushingSetup: Exponea.FlushingSetup(mode: .manual)
                    )
                    Exponea.shared.setSdkAuthToken(JwtAuthManagerSpec.createValidJwt())
                    expect(Exponea.shared.jwtAuthManager?.currentTokenSnapshot)
                        .toEventuallyNot(beNil(), timeout: .seconds(1))

                    waitUntil(timeout: .seconds(10)) { done in
                        Exponea.shared.anonymize(
                            exponeaIntegrationType: ExponeaIntegration(
                                streamId: "other-mock-stream"
                            ),
                            exponeaProjectMapping: nil,
                            completion: {
                                expect(Thread.isMainThread).to(beTrue())
                                done()
                            }
                        )
                        // Toggle isStopped while the pre-anonymize flush is still in flight,
                        // exercising the guard inside performAnonymize's completeAnonymize block.
                        IntegrationManager.shared.isStopped = true
                    }
                }
            }

            context("Default exponeaProjectMapping argument") {

                it("invokes the integration switch without explicit project mapping") {
                    let exponea = ExponeaInternal()
                    Exponea.shared = exponea
                    Exponea.shared.configure(
                        Exponea.ProjectSettings(
                            projectToken: "mock-token",
                            authorization: .token("mock-token")
                        ),
                        pushNotificationTracking: .disabled,
                        flushingSetup: Exponea.FlushingSetup(mode: .manual)
                    )

                    waitUntil(timeout: .seconds(5)) { done in
                        Exponea.shared.anonymize(
                            exponeaIntegrationType: ExponeaProject(
                                projectToken: "other-mock-token",
                                authorization: .token("other-mock-token")
                            ),
                            completion: {
                                done()
                            }
                        )
                    }
                }

                it("keeps the old project's token on the invalidation queued before the switch") {
                    let exponea = ExponeaInternal()
                    Exponea.shared = exponea
                    Exponea.shared.configure(
                        Exponea.ProjectSettings(
                            projectToken: "old-project-token",
                            authorization: .token("old-auth")
                        ),
                        pushNotificationTracking: .disabled,
                        flushingSetup: Exponea.FlushingSetup(mode: .manual)
                    )
                    Exponea.shared.trackPushToken("mock-push-token")
                    expect((try? DatabaseManager())?.currentCustomer.pushToken)
                        .toEventually(equal("mock-push-token"), timeout: .seconds(5))

                    waitUntil(timeout: .seconds(5)) { done in
                        Exponea.shared.anonymize(
                            exponeaIntegrationType: ExponeaProject(
                                projectToken: "new-project-token",
                                authorization: .token("new-auth")
                            ),
                            exponeaProjectMapping: nil,
                            completion: { done() }
                        )
                    }

                    let database = try! DatabaseManager()
                    let invalidation = try! database.fetchTrackEvent().first { event in
                        event.eventType == Constants.EventTypes.notificationState
                            && event.integrationId == "old-project-token"
                            && event.dataTypes.properties["valid"] as? Bool == false
                    }
                    expect(invalidation).toNot(beNil())
                    guard invalidation != nil else { return }
                    guard let configuration = Exponea.shared.configuration else {
                        fail("configuration missing after anonymize")
                        return
                    }
                    expect(configuration.mainProject.integrationId).to(equal("new-project-token"))

                    let flushingManager = try! FlushingManager(
                        database: database,
                        repository: ServerRepository(configuration: configuration),
                        customerIdentifiedHandler: {}
                    )
                    var oldProjectHeaders: [String?] = []
                    NetworkStubbing.stubNetwork(
                        forIntegrationType: .project(projectToken: "old-project-token"),
                        withStatusCode: 200,
                        withRequestHook: { request in
                            oldProjectHeaders.append(request.value(forHTTPHeaderField: "Authorization"))
                        }
                    )
                    NetworkStubbing.stubNetwork(
                        forIntegrationType: .project(projectToken: "new-project-token"),
                        withStatusCode: 200
                    )
                    waitUntil(timeout: .seconds(5)) { done in
                        flushingManager.flushData(completion: { _ in done() })
                    }
                    expect(oldProjectHeaders).toNot(beEmpty())
                    expect(oldProjectHeaders.allSatisfy { $0 == "Token old-auth" }).to(beTrue())
                    expect(try! database.fetchTrackEvent().contains { $0.integrationId == "old-project-token" }).to(beFalse())
                }
            }
        }
    }
}
