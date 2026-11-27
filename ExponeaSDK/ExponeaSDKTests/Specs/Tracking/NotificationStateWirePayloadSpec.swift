//
//  NotificationStateWirePayloadSpec.swift
//  ExponeaSDKTests
//
//  Verifies what `notification_state` actually sends to the backend after a flush.
//  The SDK stores `notification_state` both as an event and as a customer update.
//  The device snapshot must only travel on the event, limited to the keys Android
//  sends, and must never become customer properties.
//

import Foundation
import Quick
import Nimble
import Mockingjay

@testable import ExponeaSDK
@testable import ExponeaSDKShared

final class NotificationStateWirePayloadSpec: QuickSpec {
    struct CapturedRequest {
        let path: String
        let body: [String: Any]
        var properties: [String: Any] { body["properties"] as? [String: Any] ?? [:] }
        var eventType: String? { body["event_type"] as? String }
    }

    static let projectToken = "mock-token"
    static let deviceSnapshotKeys: Set<String> = [
        "os_name", "os_version", "sdk", "sdk_version", "device_model", "device_type", "app_version"
    ]

    override func spec() {
        describe("notification_state wire payload") {
            var captured: [CapturedRequest] = []
            let lock = NSLock()

            beforeEach {
                captured = []
                let database = try! DatabaseManager()
                try! database.clear()
                IntegrationManager.shared.isStopped = false
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)

                Exponea.shared = ExponeaInternal()
                Exponea.shared.configure(
                    Exponea.ProjectSettings(
                        projectToken: Self.projectToken,
                        authorization: .token(Self.projectToken)
                    ),
                    pushNotificationTracking: .enabled(
                        appGroup: "mock-group",
                        delegate: nil,
                        requirePushAuthorization: false,
                        tokenTrackFrequency: .everyLaunch
                    ),
                    flushingSetup: Exponea.FlushingSetup(mode: .manual)
                )
                NetworkStubbing.stubNetwork(
                    forIntegrationType: .project(projectToken: Self.projectToken),
                    withStatusCode: 200,
                    withRequestHook: { request in
                        let data: Data = request.httpBodyStream?.readFully() ?? Data()
                        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
                        lock.lock()
                        captured.append(CapturedRequest(path: request.url?.path ?? "", body: body))
                        lock.unlock()
                    }
                )
            }

            afterEach {
                NetworkStubbing.unstubNetwork()
            }

            func trackTokenAndFlush() {
                Exponea.shared.trackPushToken("token")
                waitUntil(timeout: .seconds(10)) { done in
                    Exponea.shared.flushData { _ in done() }
                }
            }

            func customerUpdates() -> [CapturedRequest] {
                captured.filter { $0.path.hasSuffix("/projects/\(Self.projectToken)/customers") }
            }

            func events(_ type: String) -> [CapturedRequest] {
                captured.filter { $0.path.hasSuffix("/customers/events") && $0.eventType == type }
            }

            it("does not write the device snapshot to customer properties") {
                trackTokenAndFlush()

                expect(customerUpdates()).toNot(beEmpty())
                for update in customerUpdates() {
                    let leaked = Set(update.properties.keys).intersection(Self.deviceSnapshotKeys)
                    expect(leaked).to(beEmpty(), description: "Customer update leaks \(leaked.sorted())")
                }
            }

            it("sends only the Android-aligned keys on the notification_state event") {
                trackTokenAndFlush()

                // Other specs may leave pending events for the same mock project, so check every
                // notification_state event instead of relying on an exact count.
                let notificationState = events(Constants.EventTypes.notificationState)
                expect(notificationState).toNot(beEmpty())
                let expectedKeys = Self.deviceSnapshotKeys.union([
                    "application_id", "device_id", "platform", "push_notification_token", "valid", "description"
                ])
                for event in notificationState {
                    expect(Set(event.properties.keys)).to(equal(expectedKeys))
                    expect(event.properties["platform"] as? String).to(equal("ios"))
                }
            }
        }
    }
}
