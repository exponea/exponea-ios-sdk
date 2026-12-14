//
//  InAppMessagesCatalogShowSpec.swift
//  ExponeaSDKTests
//
//  Copyright © 2026 Exponea. All rights reserved.
//

import Foundation
import Quick
import Nimble
import Mockingjay
import UIKit

@testable import ExponeaSDK
@testable import ExponeaSDKShared

@MainActor
final class InAppMessagesCatalogShowSpec: QuickSpec {
    let configuration = try! Configuration(
        projectToken: "token",
        authorization: Authorization.none,
        baseUrl: "baseUrl"
    )

    override func spec() {
        let customer1 = ["fake": "user"]
        let triggerEvent = "catalog_event"

        var cache: MockInAppMessagesCache!
        var repository: MockRepository!
        var manager: InAppMessagesManager!
        var presenter: MockInAppMessagePresenter!
        var trackingManager: MockTrackingManager!
        var logger: MockLogger!
        var delegate: InAppMessageDelegate!
        var originalLogger: Logger!
        var originalDelegate: InAppMessageActionDelegate!
        var originalTrackingManager: TrackingManagerType?
        /// Index of the first stop callback registered by this test's manager; earlier ones belong to other specs.
        var stopCallbacksStart = 0

        func catalogEntry(
            id: String,
            priority: Int = 1,
            dateFilter: DateFilter = DateFilter(enabled: false, startDate: nil, endDate: nil),
            frequency: InAppMessageFrequency = .always
        ) -> InAppMessage {
            var entry = InAppMessage(
                id: id,
                name: "Catalog \(id)",
                rawMessageType: nil,
                rawFrequency: frequency.rawValue,
                variantId: 0,
                variantName: "",
                trigger: EventFilter(eventType: triggerEvent, filter: []),
                dateFilter: dateFilter,
                priority: priority,
                delayMS: 0,
                timeoutMS: nil,
                payloadHtml: nil,
                isHtml: nil,
                hasTrackingConsent: nil,
                consentCategoryTracking: nil,
                isRichText: false
            )
            entry.isCatalogEntry = true
            return entry
        }

        func content(id: String) -> InAppMessage {
            SampleInAppMessage.getSampleInAppMessage(
                id: id,
                trigger: EventFilter(eventType: triggerEvent, filter: []),
                frequency: .always,
                // No image: anonymize wipes the image cache, and no spec downloads.
                imageUrl: ""
            )
        }

        func seedCatalog(_ entries: [InAppMessage]) {
            cache.saveInAppMessages(inAppMessages: entries)
            cache.setInAppMessagesTimestamp(Date().timeIntervalSince1970)
        }

        func catalogEvent() -> [DataType] {
            [.eventType(triggerEvent), .customerIds(customer1), .timestamp(Date().timeIntervalSince1970)]
        }

        func fireCatalogEvent() {
            manager.onEventOccurred(of: .customEvent, for: catalogEvent())
        }

        func trackedErrors() -> [MockTrackingManager.CallData] {
            trackingManager.trackedInappEvents.filter {
                if case .error = $0.event { return true }
                return false
            }
        }

        /// Spins the run loop for `seconds`; false as soon as `condition` holds (Nimble 9 has no toNever).
        func never(for seconds: TimeInterval, _ condition: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if condition() { return false }
                RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            }
            return !condition()
        }

        beforeEach {
            IntegrationManager.shared.isStopped = false
            Exponea.shared.isAppForeground = true
            originalLogger = Exponea.logger
            logger = MockLogger()
            logger.logLevel = .verbose
            Exponea.logger = logger
            originalDelegate = Exponea.shared.inAppMessagesDelegate
            delegate = InAppMessageDelegate(overrideDefaultBehavior: false, trackActions: true)
            Exponea.shared.inAppMessagesDelegate = delegate

            cache = MockInAppMessagesCache()
            repository = MockRepository(configuration: self.configuration)
            repository.fetchInAppMessagesResult = .success(
                InAppMessagesResponse(success: true, data: [catalogEntry(id: "m1")])
            )
            presenter = MockInAppMessagePresenter()
            trackingManager = MockTrackingManager(onEventCallback: { _, _ in })
            stopCallbacksStart = IntegrationManager.shared.onIntegrationStoppedCallbacks.count
            manager = InAppMessagesManager(
                repository: repository,
                cache: cache,
                displayStatusStore: InAppMessageDisplayStatusStore(userDefaults: MockUserDefaults()),
                presenter: presenter,
                urlOpener: MockUrlOpener(),
                trackingConsentManager: TrackingConsentManager(trackingManager: trackingManager)
            )
            trackingManager.inAppManager = manager
            trackingManager.customerIds = customer1
            // The manager compares event customers against the SDK's current customer.
            originalTrackingManager = Exponea.shared.trackingManager
            Exponea.shared.trackingManager = trackingManager
        }

        afterEach {
            Exponea.shared.trackingManager = originalTrackingManager
            Exponea.shared.inAppMessagesDelegate = originalDelegate
            Exponea.logger = originalLogger
            Exponea.shared.isAppForeground = true
        }

        describe("showing a catalog entry") {
            it("should show the merged message after its content arrives") {
                seedCatalog([catalogEntry(id: "m1")])
                let loaded = content(id: "m1")
                repository.fetchInAppMessageContentResult = .success(loaded)

                fireCatalogEvent()

                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1"]))
                let shown = trackingManager.trackedInappEvents.first { $0.event == .show }?.message
                expect(shown?.name).to(equal("Catalog m1"))
                expect(shown?.rawFrequency).to(equal(InAppMessageFrequency.always.rawValue))
                expect(shown?.variantId).to(equal(loaded.variantId))
                expect(shown?.variantName).to(equal(loaded.variantName))
                expect(shown?.hasPayload()).to(beTrue())
            }

            it("should reuse loaded content on the next pick of the same message") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))

                fireCatalogEvent()
                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                fireCatalogEvent()
                expect(presenter.presentedMessages.count).toEventually(equal(2), timeout: .seconds(5))

                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1"]))
            }

            it("should download the image again when it was deleted after the content was loaded") {
                let imageUrl = "https://example.test/\(UUID().uuidString).png"
                let imageData = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { ctx in
                    UIColor.blue.setFill()
                    ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
                }.pngData()!
                let downloads = Atomic(wrappedValue: 0)
                MockingjayProtocol.addStub(
                    matcher: { $0.url?.absoluteString == imageUrl },
                    builder: { request in
                        downloads.changeValue { $0 += 1 }
                        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                        return .success(response, .content(imageData))
                    }
                )
                defer { MockingjayProtocol.removeAllStubs() }
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(
                    SampleInAppMessage.getSampleInAppMessage(
                        id: "m1",
                        trigger: EventFilter(eventType: triggerEvent, filter: []),
                        frequency: .always,
                        imageUrl: imageUrl
                    )
                )

                fireCatalogEvent()
                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                // A content block invalidate can delete a shared image while loaded content stays in memory.
                cache.deleteImages(except: [])
                fireCatalogEvent()

                expect(presenter.presentedMessages.count).toEventually(equal(2), timeout: .seconds(5))
                expect(downloads.wrappedValue).to(equal(2))
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1"]))
            }

            it("should not show kept content when the customer changed while its image downloaded again") {
                let imageUrl = "https://example.test/\(UUID().uuidString).png"
                let imageData = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { ctx in
                    UIColor.blue.setFill()
                    ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
                }.pngData()!
                let downloads = Atomic(wrappedValue: 0)
                MockingjayProtocol.addStub(
                    matcher: { $0.url?.absoluteString == imageUrl },
                    builder: { request in
                        downloads.changeValue { $0 += 1 }
                        if downloads.wrappedValue == 2 {
                            trackingManager.customerIds = ["fake": "other"]
                        }
                        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                        return .success(response, .content(imageData))
                    }
                )
                defer { MockingjayProtocol.removeAllStubs() }
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(
                    SampleInAppMessage.getSampleInAppMessage(
                        id: "m1",
                        trigger: EventFilter(eventType: triggerEvent, filter: []),
                        frequency: .always,
                        imageUrl: imageUrl
                    )
                )

                fireCatalogEvent()
                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                cache.deleteImages(except: [])
                fireCatalogEvent()

                expect(downloads.wrappedValue).toEventually(equal(2), timeout: .seconds(5))
                expect(never(for: 1) { presenter.presentedMessages.count > 1 }).to(beTrue())
            }

            it("should track a control group impression when the content has no payload") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(
                    SampleInAppMessage.getSampleInAppMessage(
                        payload: nil,
                        variantName: "Control group",
                        variantId: -1,
                        htmlPayload: nil
                    )
                )

                fireCatalogEvent()

                expect(trackingManager.trackedInappEvents.filter { $0.event == .show }.count)
                    .toEventually(equal(1), timeout: .seconds(5))
                let shown = trackingManager.trackedInappEvents.first { $0.event == .show }?.message
                expect(shown?.id).to(equal("m1"))
                expect(shown?.variantId).to(equal(-1))
                expect(presenter.presentedMessages).to(beEmpty())
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1"]))
            }

            it("should mark a message with empty content ineligible and try the next candidate") {
                seedCatalog([catalogEntry(id: "m1", priority: 2), catalogEntry(id: "m2", priority: 1)])
                repository.fetchInAppMessageContentResults = [
                    "m1": .success(nil),
                    "m2": .success(content(id: "m2"))
                ]

                fireCatalogEvent()

                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1", "m2"]))
                expect(logger.messages.contains { $0.contains("is not served to the customer") }).to(beTrue())
                let shown = trackingManager.trackedInappEvents.first { $0.event == .show }?.message
                expect(shown?.id).to(equal("m2"))

                // m1 stays ineligible, m2 is served from memory
                fireCatalogEvent()
                expect(presenter.presentedMessages.count).toEventually(equal(2), timeout: .seconds(5))
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1", "m2"]))
            }

            it("should drop a second pick while a content load is running") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))
                repository.fetchInAppMessageContentDelay = 1

                fireCatalogEvent()
                fireCatalogEvent()

                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                expect(never(for: 2) { presenter.presentedMessages.count > 1 }).to(beTrue())
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1"]))
            }

            it("should not show content that arrives more than 10 seconds after the event") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))
                repository.fetchInAppMessageContentDelay = 1

                Task {
                    await manager.startIdentifyCustomerFlow(
                        for: catalogEvent(),
                        receivedAt: Date().addingTimeInterval(-9.5)
                    )
                }

                expect(repository.fetchInAppMessageContentRequests).toEventually(equal(["m1"]), timeout: .seconds(5))
                expect(never(for: 3) { presenter.presentedMessages.count == 1 }).to(beTrue())
            }

            it("should drop the load without error tracking when the customer changes") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))
                repository.fetchInAppMessageContentDelay = 1

                fireCatalogEvent()
                expect(repository.fetchInAppMessageContentRequests).toEventually(equal(["m1"]), timeout: .seconds(5))
                trackingManager.customerIds = ["registered": "someone-else"]

                expect(never(for: 3) { presenter.presentedMessages.count == 1 }).to(beTrue())
                expect(trackedErrors()).to(beEmpty())
                expect(delegate.inAppMessageErrorCalled).to(beFalse())
            }

            it("should not let a load for the previous customer block the next customer after a catalog save") {
                let customer2 = ["registered": "someone-else"]
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))
                repository.fetchInAppMessageContentDelay = 1

                fireCatalogEvent()
                expect(repository.fetchInAppMessageContentRequests).toEventually(equal(["m1"]), timeout: .seconds(5))
                trackingManager.customerIds = customer2
                waitUntil(timeout: .seconds(5)) { done in
                    manager.fetchInAppMessages(for: [.customerIds(customer2)]) { done() }
                }
                manager.onEventOccurred(
                    of: .customEvent,
                    for: [.eventType(triggerEvent), .customerIds(customer2), .timestamp(Date().timeIntervalSince1970)]
                )

                expect(repository.fetchInAppMessageContentRequests).toEventually(equal(["m1", "m1"]), timeout: .seconds(5))
                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
            }

            it("should not show when the app goes to background during the load") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))
                repository.fetchInAppMessageContentDelay = 1

                fireCatalogEvent()
                expect(repository.fetchInAppMessageContentRequests).toEventually(equal(["m1"]), timeout: .seconds(5))
                Exponea.shared.isAppForeground = false

                expect(never(for: 3) { presenter.presentedMessages.count == 1 }).to(beTrue())
            }

            it("should drop a late result after anonymize and not block the next load") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))
                repository.fetchInAppMessageContentDelay = 1

                fireCatalogEvent()
                expect(repository.fetchInAppMessageContentRequests).toEventually(equal(["m1"]), timeout: .seconds(5))
                manager.anonymize()

                expect(never(for: 2) { presenter.presentedMessages.count == 1 }).to(beTrue())

                // anonymize refetches the catalog (m1 from the repository mock)
                repository.fetchInAppMessageContentDelay = 0
                fireCatalogEvent()
                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1", "m1"]))
            }

            it("should drop a late result after stop and not block the next load") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))
                repository.fetchInAppMessageContentDelay = 1

                fireCatalogEvent()
                expect(repository.fetchInAppMessageContentRequests).toEventually(equal(["m1"]), timeout: .seconds(5))
                IntegrationManager.shared.isStopped = true
                IntegrationManager.shared.onIntegrationStoppedCallbacks[stopCallbacksStart...].forEach { $0() }
                // The SDK is configured again before the late result arrives.
                IntegrationManager.shared.isStopped = false

                expect(never(for: 2) { presenter.presentedMessages.count == 1 }).to(beTrue())

                // stop cleared the cache
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentDelay = 0
                fireCatalogEvent()
                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1", "m1"]))
            }

            it("should log a failed content request and neither show nor retry") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .failure(RepositoryError.connectionError)

                fireCatalogEvent()

                expect(repository.fetchInAppMessageContentRequests).toEventually(equal(["m1"]), timeout: .seconds(5))
                expect(never(for: 2) { presenter.presentedMessages.count == 1 }).to(beTrue())
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1"]))
                expect(trackedErrors()).to(beEmpty())
            }

            it("should load again on the next pick after a failed content request") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .failure(RepositoryError.connectionError)

                fireCatalogEvent()
                expect(repository.fetchInAppMessageContentRequests).toEventually(equal(["m1"]), timeout: .seconds(5))
                expect(never(for: 1) { presenter.presentedMessages.count == 1 }).to(beTrue())

                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))
                fireCatalogEvent()

                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1", "m1"]))
            }

            it("should not show an only-once message again after its content loaded") {
                seedCatalog([catalogEntry(id: "m1", frequency: .onlyOnce)])
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))

                fireCatalogEvent()
                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                fireCatalogEvent()

                expect(never(for: 2) { presenter.presentedMessages.count > 1 }).to(beTrue())
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1"]))
            }

            it("should not request content for a message that already has it") {
                seedCatalog([content(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))

                fireCatalogEvent()

                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                expect(repository.fetchInAppMessageContentRequests).to(beEmpty())
            }

            it("should show content that arrives after a catalog save for the same customer") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))
                repository.fetchInAppMessageContentDelay = 1

                fireCatalogEvent()
                expect(repository.fetchInAppMessageContentRequests).toEventually(equal(["m1"]), timeout: .seconds(5))
                waitUntil(timeout: .seconds(5)) { done in
                    manager.fetchInAppMessages(for: [.customerIds(customer1)]) { done() }
                }

                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1"]))
            }

            it("should forget content and ineligible messages when a new catalog is saved") {
                seedCatalog([catalogEntry(id: "m1")])
                repository.fetchInAppMessageContentResult = .success(nil)

                fireCatalogEvent()
                expect(repository.fetchInAppMessageContentRequests).toEventually(equal(["m1"]), timeout: .seconds(5))
                expect(presenter.presentedMessages).to(beEmpty())

                // identify saves the catalog from the repository mock again
                repository.fetchInAppMessageContentResult = .success(content(id: "m1"))
                manager.onEventOccurred(of: .identifyCustomer, for: [.customerIds(customer1)])
                fireCatalogEvent()

                expect(presenter.presentedMessages.count).toEventually(equal(1), timeout: .seconds(5))
                expect(repository.fetchInAppMessageContentRequests).to(equal(["m1", "m1"]))
            }
        }

        describe("storing a catalog") {
            let past = Date().addingTimeInterval(-60)
            let future = Date().addingTimeInterval(3600)
            let fetched = [
                catalogEntry(id: "expired", dateFilter: DateFilter(enabled: true, startDate: nil, endDate: past)),
                catalogEntry(id: "disabledPastEnd", dateFilter: DateFilter(enabled: false, startDate: nil, endDate: past)),
                catalogEntry(id: "notYetStarted", dateFilter: DateFilter(enabled: true, startDate: future, endDate: nil)),
                catalogEntry(id: "open")
            ]
            let kept = ["disabledPastEnd", "notYetStarted", "open"]

            beforeEach {
                repository.fetchInAppMessagesResult = .success(InAppMessagesResponse(success: true, data: fetched))
            }

            it("should drop permanently expired messages in the fetch path") {
                waitUntil(timeout: .seconds(5)) { done in
                    manager.fetchInAppMessages(for: [.customerIds(customer1)]) { done() }
                }
                expect(cache.getInAppMessages().map(\.id)).to(equal(kept))
            }

            it("should drop permanently expired messages in the identify fetch path") {
                waitUntil(timeout: .seconds(5)) { done in
                    Task {
                        _ = try? await manager.isFetchInAppMessagesDone(for: [.customerIds(customer1)])
                        done()
                    }
                }
                expect(cache.getInAppMessages().map(\.id)).to(equal(kept))
            }
        }

        describe("fetch telemetry") {
            var upload: MockTelemetryUpload!
            var originalTelemetryManager: TelemetryManager?

            beforeEach {
                let userDefaults = TelemetryUtility.getUserDefaults(appGroup: nil)
                upload = MockTelemetryUpload(
                    installIdProvider: { TelemetryUtility.getInstallId(userDefaults: userDefaults) },
                    configGetter: { Exponea.shared.configuration }
                )
                originalTelemetryManager = Exponea.shared.telemetryManager
                Exponea.shared.telemetryManager = TelemetryManager(
                    appGroup: nil,
                    userId: nil,
                    storage: MockTelemetryStorage(),
                    upload: upload
                )
            }

            afterEach {
                Exponea.shared.telemetryManager = originalTelemetryManager
            }

            it("should report only the id of a catalog entry and type and style of a full message") {
                let full = content(id: "full")
                repository.fetchInAppMessagesResult = .success(
                    InAppMessagesResponse(success: true, data: [catalogEntry(id: "entry"), full])
                )

                waitUntil(timeout: .seconds(5)) { done in
                    manager.fetchInAppMessages(for: [.customerIds(customer1)]) { done() }
                }

                let fetchLogs = upload.uploadedEventLogs.filter { $0.name == TelemetryEventType.inappMessageFetch.rawValue }
                expect(fetchLogs.count).to(equal(1))
                expect(fetchLogs.first?.properties["count"]).to(equal("2"))
                let json = fetchLogs.first?.properties["data"]?.data(using: .utf8) ?? Data()
                let reported = (try? JSONSerialization.jsonObject(with: json)) as? [[String: String]]
                expect(reported).to(equal([
                    ["messageId": "entry"],
                    [
                        "type": full.rawMessageType ?? "",
                        "isRichStyle": full.isRichText.description,
                        "messageId": "full"
                    ]
                ]))
                expect(full.rawMessageType).toNot(beNil())
            }
        }
    }
}
