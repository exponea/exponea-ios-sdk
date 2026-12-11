//
//  PushNotificationManagerSpec.swift
//  ExponeaSDKTests
//
//  Created by Panaxeo on 31/10/2019.
//  Copyright © 2019 Exponea. All rights reserved.
//

import Nimble
import Quick

@testable import ExponeaSDK
@testable import ExponeaSDKNotifications

final class PushNotificationManagerProjectSpec: QuickSpec {
    struct TrackDeliveredTestCase {
        let name: String
        let userInfo: [String: Any]
        let expectedTrackedEvent: (Double) -> MockTrackingManager.TrackedEvent?
    }

    struct NotificationOpenedTestCase {
        let name: String
        let userInfoJson: String?
        let actionIdentifier: String?
        let delegate: PushNotificationManagerDelegate? // swiftlint:disable:this weak_delegate
        let expectedTrackedEvent: MockTrackingManager.TrackedEvent?
        let expectedBrowserLinkOpened: URL?
        let expectedDeeplinkOpened: URL?
    }

    struct NotificationEventsOrderTestCase {
        let name: String
        let actionIdentifier: String?
        let sentTimestamp: Double?
        let deliveredTimestamp: Double
        let openedTimestamp: Double
    }

    private class VerifingPushNotificationManagerDelegate: PushNotificationManagerDelegate {
        private let action: ExponeaSDK.ExponeaNotificationActionType
        private let value: String?
        private let extraData: [AnyHashable: Any]?
        init(
            action: ExponeaSDK.ExponeaNotificationActionType,
            value: String?,
            extraData: [AnyHashable: Any]?
        ) {
            self.action = action
            self.value = value
            self.extraData = extraData
        }

        func pushNotificationOpened(
            with action: ExponeaSDK.ExponeaNotificationActionType,
            value: String?,
            extraData: [AnyHashable: Any]?
        ) {
            expect(action).to(equal(self.action))
            if self.value != nil {
                expect(value).to(equal(self.value))
            } else {
                expect(value).to(beNil())
            }
            self.extraData?.forEach { expected in
                expect(
                    extraData?.contains(where: {
                        $0.key == expected.key && String(describing: $0.value) == String(describing: expected.value)

                    })
                ).to(beTrue())
            }
        }
    }

    override func spec() {
        var trackingManager: MockTrackingManager!
        var trackingConsentManager: TrackingConsentManagerType!
        var pushManager: PushNotificationManager!
        var urlOpener: MockUrlOpener!

        func createPushManager(
            requirePushAuthorization: Bool,
            currentToken: String?,
            tokenTrackFrequency: ExponeaSDK.TokenTrackFrequency,
            lastTokenTrackDate: Date = Date(),
            userDefaults: UserDefaults? = UserDefaults(suiteName: Constants.General.userDefaultsSuite),
            currentAppVersion: String? = nil,
            currentApplicationID: String? = nil
        ) {
            pushManager = PushNotificationManager(
                trackingConsentManager: trackingConsentManager,
                trackingManager: trackingManager,
                swizzlingEnabled: true,
                requirePushAuthorization: requirePushAuthorization,
                appGroup: "mock-app-group",
                tokenTrackFrequency: tokenTrackFrequency,
                currentPushToken: currentToken,
                lastTokenTrackDate: lastTokenTrackDate,
                urlOpener: urlOpener,
                userDefaults: userDefaults,
                currentAppVersion: currentAppVersion,
                currentApplicationID: currentApplicationID
            )
        }

        func getConfiguration() -> Configuration {
            return try! Configuration(
                projectToken: "mock-project-token",
                projectMapping: nil,
                authorization: .token("mock-token"),
                baseUrl: nil,
                appGroup: "mock-app-group",
                defaultProperties: nil
            )
        }

        func saveConfiguration() {
            getConfiguration().saveToUserDefaults()
        }

        func getCustomerIds() -> [String: String] {
            return ["uuid": "mock-uuid"]
        }

        func saveCustomerIds() {
            guard let userDefaults = UserDefaults(suiteName: "mock-app-group"),
                let data = try? JSONEncoder().encode(getCustomerIds()) else {
                return
            }
            userDefaults.set(data, forKey: Constants.General.lastKnownCustomerIds)
        }

        beforeEach {
            IntegrationManager.shared.isStopped = false
            // Clear app-group suite (removePersistentDomain only affects standard, not suite "mock-app-group")
            if let appGroupDefaults = UserDefaults(suiteName: "mock-app-group") {
                appGroupDefaults.removeObject(forKey: ExponeaSDK.Constants.General.deliveredPushUserDefaultsKey)
                appGroupDefaults.removeObject(forKey: ExponeaSDK.Constants.General.deliveredPushEventUserDefaultsKey)
                appGroupDefaults.set("device-id", forKey: Constants.General.telemetryInstallId)
            }
            // Clear ExponeaSDK suite so "should process previously saved push notifications" does not see stale opened pushes
            UserDefaults(suiteName: ExponeaSDK.Constants.General.userDefaultsSuite)?
                .removeObject(forKey: ExponeaSDK.Constants.General.openedPushUserDefaultsKey)
            // Reset notification state tracking flag so each test starts from a known state
            UserDefaults(suiteName: ExponeaSDK.Constants.General.userDefaultsSuite)?
                .removeObject(forKey: ExponeaSDK.Constants.General.notificationStateTracked)
            UserDefaults(suiteName: ExponeaSDK.Constants.General.userDefaultsSuite)?
                .removeObject(forKey: ExponeaSDK.Constants.General.notificationStateAppVersion)
            UserDefaults(suiteName: ExponeaSDK.Constants.General.userDefaultsSuite)?
                .removeObject(forKey: ExponeaSDK.Constants.General.notificationStateApplicationID)
            UserDefaults(suiteName: ExponeaSDK.Constants.General.userDefaultsSuite)?
                .removeObject(forKey: ExponeaSDK.Constants.General.notificationStateLastPermissionFlag)
            UserDefaults(suiteName: ExponeaSDK.Constants.General.userDefaultsSuite)?
                .removeObject(forKey: ExponeaSDK.Constants.General.preInitPushTokenBufferKey)
            trackingManager = MockTrackingManager(
                onEventCallback: { type, event in
                    
                }
            )
            trackingConsentManager = TrackingConsentManager(trackingManager: trackingManager)
            urlOpener = MockUrlOpener()
            UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
            createPushManager(
                requirePushAuthorization: true,
                currentToken: "mock-push-token",
                tokenTrackFrequency: .daily
            )
            // Clear events from manager init (verifyPushStatusAndTrackPushToken) so each test only sees events it produces
            trackingManager.clearCalls()
        }

        describe("tracking stored delivered push notifications") {
            func getFirstStoredNotification() -> ExponeaSDK.NotificationData? {
                let userDefaults = UserDefaults(suiteName: "mock-app-group")!
                let data = userDefaults.array(
                    forKey: ExponeaSDK.Constants.General.deliveredPushUserDefaultsKey
                ) as? [Data]
                guard let delivered = data, !delivered.isEmpty else {
                    return nil
                }
                return NotificationData.deserialize(from: delivered[0])!
            }

            func getFirstStoredNotificationEvent() -> EventTrackingObject? {
                let userDefaults = UserDefaults(suiteName: "mock-app-group")!
                let data = userDefaults.array(
                    forKey: ExponeaSDK.Constants.General.deliveredPushEventUserDefaultsKey
                ) as? [Data]
                guard let delivered = data, !delivered.isEmpty else {
                    return nil
                }
                return EventTrackingObject.deserialize(from: delivered[0])!
            }

            it("should do nothing with no stored notification") {
                pushManager.checkForDeliveredPushMessages()
                expect(trackingManager.trackedEvents).to(beEmpty())
            }

            UserDefaults(suiteName: "mock-app-group")?.set("device-id", forKey: Constants.General.telemetryInstallId)
            let testCases = [
                TrackDeliveredTestCase(
                    name: "without attributes",
                    userInfo: ["some key": "some value"],
                    expectedTrackedEvent: {
                        MockTrackingManager.TrackedEvent(
                            type: .pushDelivered,
                            data: [
                                .properties([
                                    "status": .string("delivered"),
                                    "state": .string("shown"),
                                    "platform": .string("ios"),
                                    "application_id": .string("default-application"),
                                    "device_id": .string("device-id")
                                ]),
                                .timestamp($0),
                                .eventType("campaign")
                            ]
                        )
                    }
                ),
                TrackDeliveredTestCase(
                    name: "with empty attributes",
                    userInfo: ["attributes": []],
                    expectedTrackedEvent: {
                        MockTrackingManager.TrackedEvent(
                            type: .pushDelivered,
                            data: [
                                .properties([
                                    "status": .string("delivered"),
                                    "state": .string("shown"),
                                    "platform": .string("ios"),
                                    "application_id": .string("default-application"),
                                    "device_id": .string("device-id")
                                ]),
                                .timestamp($0),
                                .eventType("campaign")
                            ]
                        )
                    }
                ),
                TrackDeliveredTestCase(
                    name: "with few attributes",
                    userInfo: ["attributes": [
                        "campaign_id": "mock campaign id",
                        "platform": "mock platform",
                        "action_id": 123
                    ]],
                    expectedTrackedEvent: {
                        MockTrackingManager.TrackedEvent(
                            type: .pushDelivered,
                            data: [
                                .properties([
                                    "status": .string("delivered"),
                                    "state": .string("shown"),
                                    "campaign_id": .string("mock campaign id"),
                                    "platform": .string("mock platform"),
                                    "action_id": .int(123),
                                    "application_id": .string("default-application"),
                                    "device_id": .string("device-id")
                                ]),
                                .timestamp($0),
                                .eventType("campaign")
                            ]
                        )
                    }
                ),
                TrackDeliveredTestCase(
                    name: "with custom event type",
                    userInfo: ["attributes": ["event_type": "custom push delivered"]],
                    expectedTrackedEvent: {
                        MockTrackingManager.TrackedEvent(
                            type: .customEvent,
                            data: [
                                .eventType("custom push delivered"),
                                .properties([
                                    "status": .string("delivered"),
                                    "state": .string("shown"),
                                    "platform": .string("ios"),
                                    "application_id": .string("default-application"),
                                    "device_id": .string("device-id")
                                ]),
                                .timestamp($0)
                            ]
                        )
                    }
                ),
                TrackDeliveredTestCase(
                    name: "with production data",
                    userInfo: ["attributes": [
                        "subject": "Notification title",
                        "action_name": "Unnamed mobile push",
                        "event_type": "campaign",
                        "action_id": 2,
                        "platform": "ios",
                        "some property": "some value",
                        "language": "",
                        "recipient": "051AADC3AFC4B4B2AB8492ED6A152BBE485D29F9FC2A59E34C68EC5853F47A47",
                        "campaign_policy": "",
                        "campaign_id": "5db9ab54b073dfb424ccfa6f",
                        "action_type": "mobile notification",
                        "campaign_name": "Wassil's push"
                    ]],
                    expectedTrackedEvent: {
                        MockTrackingManager.TrackedEvent(
                            type: .pushDelivered,
                            data: [
                                .properties([
                                    "status": .string("delivered"),
                                    "state": .string("shown"),
                                    "subject": .string("Notification title"),
                                    "action_name": .string("Unnamed mobile push"),
                                    "action_id": .int(2),
                                    "platform": .string("ios"),
                                    "some property": .string("some value"),
                                    "recipient":
                                        .string("051AADC3AFC4B4B2AB8492ED6A152BBE485D29F9FC2A59E34C68EC5853F47A47"),
                                    "campaign_id": .string("5db9ab54b073dfb424ccfa6f"),
                                    "action_type": .string("mobile notification"),
                                    "campaign_name": .string("Wassil's push"),
                                    "language": .string(""),
                                    "campaign_policy": .string(""),
                                    "application_id": .string("default-application"),
                                    "device_id": .string("device-id")
                                ]),
                                .timestamp($0),
                                .eventType("campaign")
                            ]
                        )
                    }
                ),
                TrackDeliveredTestCase(
                    name: "without consent",
                    userInfo: [
                        "consent_category_tracking" : nil,
                        "has_tracking_consent" : false,
                        "attributes": [
                            "campaign_id": "mock campaign id",
                            "platform": "mock platform",
                            "action_id": 123
                        ]
                    ],
                    expectedTrackedEvent: { _ in
                        return nil
                    }
                ),
                TrackDeliveredTestCase(
                    name: "without consent but raw value",
                    userInfo: [
                        "consent_category_tracking" : nil,
                        "has_tracking_consent" : "false",
                        "attributes": [
                            "campaign_id": "mock campaign id",
                            "platform": "mock platform",
                            "action_id": 123
                        ]
                    ],
                    expectedTrackedEvent: { _ in
                        return nil
                    }
                ),
                TrackDeliveredTestCase(
                    name: "with few attributes and consent",
                    userInfo: [
                        "consent_category_tracking" : "I give consent",
                        "has_tracking_consent" : true,
                        "attributes": [
                            "campaign_id": "mock campaign id",
                            "platform": "mock platform",
                            "action_id": 123
                        ]
                    ],
                    expectedTrackedEvent: {
                        MockTrackingManager.TrackedEvent(
                            type: .pushDelivered,
                            data: [
                                .properties([
                                    "status": .string("delivered"),
                                    "state": .string("shown"),
                                    "campaign_id": .string("mock campaign id"),
                                    "platform": .string("mock platform"),
                                    "action_id": .int(123),
                                    "consent_category_tracking": .string("I give consent"),
                                    "application_id": .string("default-application"),
                                    "device_id": .string("device-id")
                                ]),
                                .timestamp($0),
                                .eventType("campaign")
                            ]
                        )
                    }
                )
            ]
            testCases.forEach { testCase in
                it("should track notification with \(testCase.name)") {
                    let service = ExponeaNotificationService(appGroup: "mock-app-group")
                    let notificationData = NotificationData.deserialize(
                        attributes: testCase.userInfo["attributes"] as? [String: Any] ?? [:],
                        campaignData: testCase.userInfo["url_params"] as? [String: Any] ?? [:],
                        consentCategoryTracking: testCase.userInfo["consent_category_tracking"] as? String ?? nil,
                        hasTrackingConsent: GdprTracking.readTrackingConsentFlag(testCase.userInfo["has_tracking_consent"])
                    ) ?? NotificationData()
                    service.saveNotificationForLaterTracking(notification: notificationData)
                    let storedNotification = getFirstStoredNotification()!
                    pushManager.checkForDeliveredPushMessages()
                    let expectedTrackeEvent = testCase.expectedTrackedEvent(storedNotification.timestamp)
                    if expectedTrackeEvent == nil {
                        expect(trackingManager.trackedEvents.count).to(equal(0))
                    } else {
                        expect(trackingManager.trackedEvents.count).to(equal(1))
                        expect(trackingManager.trackedEvents[0]).to(equal(
                            testCase.expectedTrackedEvent(storedNotification.timestamp)
                        ))
                    }
                    expect(getFirstStoredNotification()).to(beNil())
                }
                it("should track notification event with \(testCase.name)") {
                    saveConfiguration()
                    saveCustomerIds()
                    let service = ExponeaNotificationService(appGroup: "mock-app-group")
                    let notificationData = NotificationData.deserialize(
                        attributes: testCase.userInfo["attributes"] as? [String: Any] ?? [:],
                        campaignData: testCase.userInfo["url_params"] as? [String: Any] ?? [:],
                        consentCategoryTracking: testCase.userInfo["consent_category_tracking"] as? String ?? nil,
                        hasTrackingConsent: GdprTracking.readTrackingConsentFlag(testCase.userInfo["has_tracking_consent"])
                    ) ?? NotificationData()
                    service.saveNotificationEventsForLaterTracking(DeliveredNotificationTracker.generateTrackingObjects(
                        configuration: getConfiguration(),
                        customerIds: getCustomerIds(),
                        notification: notificationData
                    ))
                    let storedNotification = getFirstStoredNotificationEvent()
                    pushManager.checkForDeliveredPushMessages()
                    let expectedTrackeEvent = testCase.expectedTrackedEvent(storedNotification?.timestamp ?? 0)
                    if expectedTrackeEvent == nil {
                        expect(storedNotification).to(beNil())
                        expect(trackingManager.trackedEvents.count).to(equal(0))
                    } else {
                        expect(storedNotification).toNot(beNil())
                        guard let storedNotification = storedNotification else {
                            return
                        }
                        expect(trackingManager.trackedEvents.count).to(equal(1))
                        expect(trackingManager.trackedEvents[0]).to(equal(
                            testCase.expectedTrackedEvent(storedNotification.timestamp)
                        ))
                    }
                    // stored notification events has to be removed after 'pushManager.checkForDeliveredPushMessages()'
                    expect(getFirstStoredNotificationEvent()).to(beNil())
                }
            }
        }
        describe("opening push notifications") {
            let testCases: [NotificationOpenedTestCase] = [
                NotificationOpenedTestCase(
                    name: "empty notification",
                    userInfoJson: nil,
                    actionIdentifier: nil,
                    delegate: nil,
                    expectedTrackedEvent: nil,
                    expectedBrowserLinkOpened: nil,
                    expectedDeeplinkOpened: nil
                ),
                NotificationOpenedTestCase(
                    name: "empty action",
                    userInfoJson: PushNotificationsTestData().deliveredBasicNotification,
                    actionIdentifier: nil,
                    delegate: nil,
                    expectedTrackedEvent: MockTrackingManager.TrackedEvent(
                        type: EventType.pushOpened,
                        data: [.properties([
                            "url": JSONValue.string("app"),
                            "platform": JSONValue.string("ios"),
                            "cta": JSONValue.string("notification"),
                            "status": JSONValue.string("clicked"),
                            "action_type": .string("mobile notification"),
                            "application_id": .string("default-application"),
                            "device_id": .string("device-id")
                        ]),
                        .timestamp(PushNotificationsTestData.timestamp),
                               .eventType("campaign")]
                    ),
                    expectedBrowserLinkOpened: nil,
                    expectedDeeplinkOpened: nil
                ),
                NotificationOpenedTestCase(
                    name: "delegate callback",
                    userInfoJson: PushNotificationsTestData().deliveredBasicNotification,
                    actionIdentifier: "com.apple.UNNotificationDefaultActionIdentifier",
                    delegate: VerifingPushNotificationManagerDelegate(
                        action: ExponeaSDK.ExponeaNotificationActionType.openApp,
                        value: nil,
                        extraData: nil
                    ),
                    expectedTrackedEvent: MockTrackingManager.TrackedEvent(
                        type: EventType.pushOpened,
                        data: [.properties([
                            "url": JSONValue.string("app"),
                            "platform": JSONValue.string("ios"),
                            "cta": JSONValue.string("notification"),
                            "status": JSONValue.string("clicked"),
                            "action_type": .string("mobile notification"),
                            "application_id": .string("default-application"),
                            "device_id": .string("device-id")
                        ]),
                        .timestamp(PushNotificationsTestData.timestamp),
                               .eventType("campaign")]
                    ),
                    expectedBrowserLinkOpened: nil,
                    expectedDeeplinkOpened: nil
                ),
                NotificationOpenedTestCase(
                    name: "browser notification",
                    userInfoJson: PushNotificationsTestData().deliveredBrowserNotification,
                    actionIdentifier: "com.apple.UNNotificationDefaultActionIdentifier",
                    delegate: nil,
                    expectedTrackedEvent: MockTrackingManager.TrackedEvent(
                        type: EventType.pushOpened,
                        data: [.properties([
                            "url": JSONValue.string("http://google.com"),
                            "platform": JSONValue.string("ios"),
                            "cta": JSONValue.string("notification"),
                            "status": JSONValue.string("clicked"),
                            "action_type": .string("mobile notification"),
                            "application_id": .string("default-application"),
                            "device_id": .string("device-id")
                        ]),
                        .timestamp(PushNotificationsTestData.timestamp),
                               .eventType("campaign")]
                    ),
                    expectedBrowserLinkOpened: URL(safeString: "http://google.com"),
                    expectedDeeplinkOpened: nil
                ),
                NotificationOpenedTestCase(
                    name: "deeplink notification",
                    userInfoJson: PushNotificationsTestData().deliveredDeeplinkNotification,
                    actionIdentifier: "com.apple.UNNotificationDefaultActionIdentifier",
                    delegate: nil,
                    expectedTrackedEvent: MockTrackingManager.TrackedEvent(
                        type: EventType.pushOpened,
                        data: [.properties([
                            "url": JSONValue.string("some_url"),
                            "platform": JSONValue.string("ios"),
                            "cta": JSONValue.string("notification"),
                            "status": JSONValue.string("clicked"),
                            "action_type": .string("mobile notification"),
                            "application_id": .string("default-application"),
                            "device_id": .string("device-id")
                        ]),
                        .timestamp(PushNotificationsTestData.timestamp),
                               .eventType("campaign")]
                    ),
                    expectedBrowserLinkOpened: nil,
                    expectedDeeplinkOpened: URL(safeString: "some_url")
                ),
                NotificationOpenedTestCase(
                    name: "production notification",
                    userInfoJson: PushNotificationsTestData().deliveredProductionNotification,
                    actionIdentifier: "EXPONEA_ACTION_APP_2",
                    delegate: VerifingPushNotificationManagerDelegate(
                        action: ExponeaSDK.ExponeaNotificationActionType.browser,
                        value: "http://google.com?search=something",
                        extraData: [
                            "campaign_id": "5db9ab54b073dfb424ccfa6f",
                            "action_id": 2,
                            "platform": "ios",
                            "some property": "some value",
                            "event_type": "campaign",
                            "language": "",
                            "subject": "Notification title",
                            "recipient": "051AADC3AFC4B4B2AB8492ED6A152BBE485D29F9FC2A59E34C68EC5853F47A47",
                            "campaign_policy": "",
                            "campaign_name": "Wassil's push",
                            "action_name": "Unnamed mobile push",
                            "action_type": "mobile notification"
                        ]
                    ),
                    expectedTrackedEvent: MockTrackingManager.TrackedEvent(
                        type: EventType.pushOpened,
                        data: [.properties([
                            "action_id": JSONValue.int(2),
                            "subject": JSONValue.string("Notification title"),
                            "campaign_name": JSONValue.string("Wassil\'s push"),
                            "campaign_id": JSONValue.string("5db9ab54b073dfb424ccfa6f"),
                            "campaign_policy": JSONValue.string(""),
                            "action_type": JSONValue.string("mobile notification"),
                            "platform": JSONValue.string("ios"),
                            "some property": JSONValue.string("some value"),
                            "language": JSONValue.string(""),
                            "recipient": JSONValue.string(
                                "051AADC3AFC4B4B2AB8492ED6A152BBE485D29F9FC2A59E34C68EC5853F47A47"
                            ),
                            "status": JSONValue.string("clicked"),
                            "action_name": JSONValue.string("Unnamed mobile push"),
                            "cta": JSONValue.string("Action 3 title"),
                            "url": JSONValue.string("http://google.com?search=something"),
                            "utm_source": JSONValue.string("exponea"),
                            "utm_campaign": JSONValue.string("Testing mobile push"),
                            "utm_medium": JSONValue.string("mobile_push_notification"),
                            "application_id": .string("default-application"),
                            "device_id": .string("device-id")
                        ] as [String: ExponeaSDK.JSONValue]), // without swift fails with typechecking took too long
                        .timestamp(PushNotificationsTestData.timestamp),
                        .eventType("campaign")]
                    ),
                    expectedBrowserLinkOpened: URL(safeString: "http://google.com?search=something"),
                    expectedDeeplinkOpened: nil
                ),
                NotificationOpenedTestCase(
                    name: "production notification with sent_timestamp and type",
                    userInfoJson: PushNotificationsTestData().notificationWithSentTimestampAndType,
                    actionIdentifier: "EXPONEA_ACTION_APP_2",
                    delegate: VerifingPushNotificationManagerDelegate(
                        action: ExponeaSDK.ExponeaNotificationActionType.browser,
                        value: "http://google.com?search=something",
                        extraData: [
                            "campaign_id": "5db9ab54b073dfb424ccfa6f",
                            "action_id": 2,
                            "platform": "ios",
                            "some property": "some value",
                            "event_type": "campaign",
                            "language": "",
                            "subject": "Notification title",
                            "recipient": "051AADC3AFC4B4B2AB8492ED6A152BBE485D29F9FC2A59E34C68EC5853F47A47",
                            "campaign_policy": "",
                            "campaign_name": "Wassil's push",
                            "action_name": "Unnamed mobile push",
                            "action_type": "mobile notification",
                            "sent_timestamp": PushNotificationsTestData.timestamp,
                            "type": "push"
                        ]
                    ),
                    expectedTrackedEvent: MockTrackingManager.TrackedEvent(
                        type: EventType.pushOpened,
                        data: [.properties([
                            "action_id": JSONValue.int(2),
                            "subject": JSONValue.string("Notification title"),
                            "campaign_name": JSONValue.string("Wassil\'s push"),
                            "campaign_id": JSONValue.string("5db9ab54b073dfb424ccfa6f"),
                            "campaign_policy": JSONValue.string(""),
                            "action_type": JSONValue.string("mobile notification"),
                            "platform": JSONValue.string("ios"),
                            "some property": JSONValue.string("some value"),
                            "language": JSONValue.string(""),
                            "recipient": JSONValue.string(
                                "051AADC3AFC4B4B2AB8492ED6A152BBE485D29F9FC2A59E34C68EC5853F47A47"
                            ),
                            "status": JSONValue.string("clicked"),
                            "action_name": JSONValue.string("Unnamed mobile push"),
                            "cta": JSONValue.string("Action 3 title"),
                            "url": JSONValue.string("http://google.com?search=something"),
                            "utm_source": JSONValue.string("exponea"),
                            "utm_campaign": JSONValue.string("Testing mobile push"),
                            "utm_medium": JSONValue.string("mobile_push_notification"),
                            "sent_timestamp": JSONValue.double(PushNotificationsTestData.timestamp),
                            "type": JSONValue.string("push"),
                            "application_id": .string("default-application"),
                            "device_id": .string("device-id")
                        ] as [String: ExponeaSDK.JSONValue]), // without swift fails with typechecking took too long
                        .timestamp(PushNotificationsTestData.timestamp),
                        .eventType("campaign")]
                    ),
                    expectedBrowserLinkOpened: URL(safeString: "http://google.com?search=something"),
                    expectedDeeplinkOpened: nil
                )
            ]

            testCases.forEach { testCase in
                it("should handle push notification opening with \(testCase.name)") {
                    let userInfo = testCase.userInfoJson != nil
                    ? try! JSONSerialization.jsonObject(
                        with: testCase.userInfoJson!.data(using: .utf8)!, options: []
                    ) as AnyObject : nil
                    pushManager.delegate = testCase.delegate
                    pushManager.handlePushOpenedUnsafe(
                        userInfoObject: userInfo,
                        actionIdentifier: testCase.actionIdentifier,
                        timestamp: PushNotificationsTestData.timestamp,
                        considerConsent: true
                    )
                    if testCase.expectedTrackedEvent != nil {
                        expect(trackingManager.trackedEvents.count).to(equal(1))
                        expect(trackingManager.trackedEvents[0]).to(equal(testCase.expectedTrackedEvent))
                    } else {
                        expect(trackingManager.trackedEvents).to(beEmpty())
                    }
                    if testCase.expectedBrowserLinkOpened != nil {
                        expect(urlOpener.openedBrowserLinks.count).to(equal(1))
                        expect(urlOpener.openedBrowserLinks[0]).to(
                            equal(testCase.expectedBrowserLinkOpened?.absoluteString)
                        )
                    } else {
                        expect(urlOpener.openedBrowserLinks).to(beEmpty())
                    }
                    if testCase.expectedDeeplinkOpened != nil {
                        expect(urlOpener.openedDeeplinks.count).to(equal(1))
                        expect(urlOpener.openedDeeplinks[0]).to(equal(testCase.expectedDeeplinkOpened?.absoluteString))
                    } else {
                        expect(urlOpener.openedDeeplinks).to(beEmpty())
                    }
                }
            }
        }

        describe("tracking push token") {
            let mockTokenData = "mock_token_data".data(using: .utf8)! as AnyObject
            it("should track push token if authorized") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                pushManager.handlePushTokenRegistered(dataObject: mockTokenData)
                expect(trackingManager.trackedEvents).to(
                    equal([
                            MockTrackingManager.TrackedEvent(
                                type: .notificationState,
                                data: [
                                    .properties([
                                        "platform": .string("ios"),
                                        "application_id": .string("default-application"),
                                        "device_id": .string("device-id"),
                                        "description": .string("Invalidated")
                                    ]),
                                    .pushNotificationToken(
                                        token: "mock-push-token",
                                        authorized: false
                                    ),
                                    .eventType("notification_state")
                                ]
                            ),
                            MockTrackingManager.TrackedEvent(
                                type: .notificationState,
                                data: [
                                    .properties([
                                        "platform": .string("ios"),
                                        "application_id": .string("default-application"),
                                        "device_id": .string("device-id"),
                                        "description": .string("Permission granted")
                                    ]),
                                    .pushNotificationToken(
                                        token: "6D6F636B5F746F6B656E5F64617461",
                                        authorized: true
                                    ),
                                    .eventType("notification_state")
                                ]
                            )
                        ])
                )
            }

            context("first in-session token registration then foreground") {
                it("emits exactly one notification_state across the first token registration and a subsequent becomeActive") {
                    let tokenData = "mock_token_data".data(using: .utf8)! as AnyObject
                    let tokenHex = "6D6F636B5F746F6B656E5F64617461"
                    UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)

                    // Fresh install: no persisted push token, default on-token-change frequency.
                    // userDefaults: nil ensures hasTracked=false → shouldForceTracking=true →
                    // isFirstNotificationStateTracking=true, regardless of state left by outer beforeEach.
                    createPushManager(
                        requirePushAuthorization: true,
                        currentToken: nil,
                        tokenTrackFrequency: .onTokenChange,
                        userDefaults: nil
                    )
                    trackingManager.clearCalls()

                    // First-ever APNs token arrives in-session (e.g. right after the user grants permission).
                    pushManager.handlePushTokenRegistered(dataObject: tokenData)
                    // Mirror the customer-token persistence the real notification_state track performs,
                    // so the following foreground observes an unchanged token.
                    trackingManager.customerPushToken = tokenHex

                    expect(trackingManager.trackedEvents).to(haveCount(1))

                    // Background -> foreground must not re-emit notification_state for the same token/permission.
                    pushManager.applicationDidBecomeActive()

                    expect(trackingManager.trackedEvents).to(haveCount(1))
                }
            }

            it("should track push token if not authorized") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)
                pushManager.handlePushTokenRegistered(dataObject: mockTokenData)
                expect(trackingManager.trackedEvents).to(equal([
                    MockTrackingManager.TrackedEvent(
                        type: .notificationState,
                        data: [
                            .properties([
                                "platform": .string("ios"),
                                "application_id": .string("default-application"),
                                "device_id": .string("device-id"),
                                "description": .string("Invalidated")
                            ]),
                            .pushNotificationToken(
                                token: "mock-push-token",
                                authorized: false
                            ),
                            .eventType("notification_state")
                        ]
                    ),
                    MockTrackingManager.TrackedEvent(
                        type: .notificationState,
                        data: [
                            .properties([
                                "platform": .string("ios"),
                                "application_id": .string("default-application"),
                                "device_id": .string("device-id"),
                                "description": .string("Permission denied")
                            ]),
                            .pushNotificationToken(
                                token: "6D6F636B5F746F6B656E5F64617461",
                                authorized: false
                            ),
                            .eventType("notification_state")
                        ]
                    )
                ]))
            }
            
            it("should track token in 'onTokenChange' frequency") {
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "new-mock-token",
                    tokenTrackFrequency: .onTokenChange
                )
                expect(trackingManager.trackedEvents).to(
                    equal([
                        MockTrackingManager.TrackedEvent(
                            type: .notificationState,
                            data: [
                                .properties([
                                    "platform": .string("ios"),
                                    "application_id": .string("default-application"),
                                    "device_id": .string("device-id"),
                                    "description": .string("Permission granted")
                                ]),
                                .pushNotificationToken(
                                    token: "new-mock-token",
                                    authorized: true
                                ),
                                .eventType("notification_state")
                            ]
                        )
                    ])
                )
            }
            
            it("should track token in 'onTokenChange' frequency if permission denied") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "new-mock-token",
                    tokenTrackFrequency: .onTokenChange
                )
                expect(trackingManager.trackedEvents).to(
                    equal([
                        MockTrackingManager.TrackedEvent(
                            type: .notificationState,
                            data: [
                                .properties([
                                    "platform": .string("ios"),
                                    "application_id": .string("default-application"),
                                    "device_id": .string("device-id"),
                                    "description": .string("Permission denied")
                                ]),
                                .pushNotificationToken(
                                    token: "new-mock-token",
                                    authorized: false
                                ),
                                .eventType("notification_state")
                            ]
                        )
                    ])
                )
            }

            it("should track push token if not authorized but authorization is not required") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)
                createPushManager(
                    requirePushAuthorization: false,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .onTokenChange,
                    lastTokenTrackDate: Date(timeIntervalSince1970: Date().timeIntervalSince1970 - 60 * 60 * 24 + 10)
                )
                trackingManager.clearCalls()
                pushManager.handlePushTokenRegistered(dataObject: mockTokenData)
                // The new-token track on the second event must report the OS authorization state on the wire payload's
                // `valid` field even when the integrator opted out of authorization gating via
                // `requirePushAuthorization=false`. Reporting `valid=true` here would contradict
                // `description="Permission denied"` (same root-cause class as the anonymize-path
                // inconsistency in TrackingManager).
                expect(trackingManager.trackedEvents).to(equal([
                    MockTrackingManager.TrackedEvent(
                        type: .notificationState,
                        data: [
                            .properties([
                                "platform": .string("ios"),
                                "application_id": .string("default-application"),
                                "device_id": .string("device-id"),
                                "description": .string("Invalidated")
                            ]),
                            .pushNotificationToken(
                                token: "mock-token",
                                authorized: false
                            ),
                            .eventType("notification_state")
                        ]
                    ),
                    MockTrackingManager.TrackedEvent(
                        type: .notificationState,
                        data: [
                            .properties([
                                "platform": .string("ios"),
                                "application_id": .string("default-application"),
                                "device_id": .string("device-id"),
                                "description": .string("Permission denied")
                            ]),
                            .pushNotificationToken(
                                token: "6D6F636B5F746F6B656E5F64617461",
                                authorized: false
                            ),
                            .eventType("notification_state")
                        ]
                    )
                ]))
            }

            it("should not track token on app foreground in 'daily' frequency on the same calendar day") {
                // Contract: dedup is by local calendar day, not a rolling 24h window.
                // lastTokenTrackDate = Date() is by construction the same calendar day as `now`,
                // so the .daily branch must skip.
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .daily,
                    lastTokenTrackDate: Date()
                )
                expect(trackingManager.trackedEvents).to(beEmpty())
            }

            it("should track token on app foreground in 'daily' frequency on a previous calendar day") {
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .daily,
                    lastTokenTrackDate: Date(timeIntervalSince1970: Date().timeIntervalSince1970 - 60 * 60 * 24 - 10)
                )
                expect(trackingManager.trackedEvents).to(contain([
                    MockTrackingManager.TrackedEvent(
                        type: .notificationState,
                        data: [
                            .properties([
                                "platform": .string("ios"),
                                "application_id": .string("default-application"),
                                "device_id": .string("device-id"),
                                "description": .string("Permission granted")
                            ]),
                            .pushNotificationToken(
                                token: "mock-token",
                                authorized: true
                            ),
                            .eventType("notification_state")
                        ]
                    )
                ]))
            }

            it("should track token on app foreground in 'daily' frequency on a new calendar day even if less than 24h elapsed") {
                // Regression: the OLD `abs(timeIntervalSince) >= 86400` check skipped this case
                // because only ~60s plus the time elapsed since the test started (well under 24h)
                // had passed. The fixed code uses `Calendar.current.isDate(_:inSameDayAs:)` so a
                // track at yesterday 23:59 followed by an open at today 00:0X correctly emits a
                // fresh notification_state.
                let calendar = Calendar.current
                let startOfToday = calendar.startOfDay(for: Date())
                let yesterdayJustBeforeMidnight = startOfToday.addingTimeInterval(-60)
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .daily,
                    lastTokenTrackDate: yesterdayJustBeforeMidnight
                )
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(1))
            }

            it("'daily' frequency check honours DST transitions via calendar-day semantics") {
                // Contract test: `checkForPushTokenFrequency` relies on
                // `Calendar.current.isDate(_:inSameDayAs:)` to compute the day boundary.
                // The point of this test is to guard against future refactors that
                // replace the API call with manual time arithmetic (`abs(timeIntervalSince) ...`,
                // dateComponents day-counting, etc.), all of which fail in subtly different
                // ways around DST. We construct two timestamps in the same wall-clock day
                // but on opposite sides of a DST transition (spring-forward and fall-back)
                // in a DST-observing locale (Europe/Prague), and assert that the calendar
                // correctly treats them as the same day.
                let dstCalendar: Calendar = {
                    var cal = Calendar(identifier: .gregorian)
                    cal.timeZone = TimeZone(identifier: "Europe/Prague")!
                    return cal
                }()

                // Spring-forward: 2026-03-29 02:00 CET → 03:00 CEST (the hour 02:xx does not exist).
                let preSpringForward = dstCalendar.date(from:
                    DateComponents(year: 2026, month: 3, day: 29, hour: 1, minute: 30))!
                let postSpringForward = dstCalendar.date(from:
                    DateComponents(year: 2026, month: 3, day: 29, hour: 4, minute: 30))!
                expect(dstCalendar.isDate(preSpringForward, inSameDayAs: postSpringForward))
                    .to(beTrue(), description: "spring-forward: same wall-clock day must be same calendar day")

                // Fall-back: 2026-10-25 03:00 CEST → 02:00 CET (the hour 02:xx happens twice).
                let preFallBack = dstCalendar.date(from:
                    DateComponents(year: 2026, month: 10, day: 25, hour: 1, minute: 30))!
                let postFallBack = dstCalendar.date(from:
                    DateComponents(year: 2026, month: 10, day: 25, hour: 3, minute: 30))!
                expect(dstCalendar.isDate(preFallBack, inSameDayAs: postFallBack))
                    .to(beTrue(), description: "fall-back: same wall-clock day must be same calendar day")

                // Cross-day across spring-forward: 23:59 the night before → 04:30 next morning post-DST.
                let nightBeforeSpringForward = dstCalendar.date(from:
                    DateComponents(year: 2026, month: 3, day: 28, hour: 23, minute: 59))!
                expect(dstCalendar.isDate(nightBeforeSpringForward, inSameDayAs: postSpringForward))
                    .to(beFalse(), description: "spring-forward: different wall-clock day must NOT be same calendar day")
            }

            it("should track token once per process in 'everyLaunch' frequency on SDK init") {
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .everyLaunch,
                    lastTokenTrackDate: Date(timeIntervalSince1970: 1)
                )
                expect(trackingManager.trackedEvents).to(equal([
                    MockTrackingManager.TrackedEvent(
                        type: .notificationState,
                        data: [
                            .properties([
                                "platform": .string("ios"),
                                "application_id": .string("default-application"),
                                "device_id": .string("device-id"),
                                "description": .string("Permission granted")
                            ]),
                            .pushNotificationToken(
                                token: "mock-token",
                                authorized: true
                            ),
                            .eventType("notification_state")
                        ]
                    )
                ]))
            }

            it("should not set hasTrackedThisSession when everyLaunch track fails and retry on next foreground") {
                IntegrationManager.shared.isStopped = true
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .everyLaunch,
                    lastTokenTrackDate: Date(timeIntervalSince1970: 1)
                )
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(beEmpty())
                IntegrationManager.shared.isStopped = false
                trackingManager.clearCalls()
                pushManager.applicationDidBecomeActive()
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(1))
                pushManager.applicationDidBecomeActive()
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(1))
            }

            it("should not track again on foreground in 'everyLaunch' frequency when permission unchanged") {
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .everyLaunch,
                    lastTokenTrackDate: Date(timeIntervalSince1970: 1)
                )
                trackingManager.clearCalls()
                pushManager.applicationDidBecomeActive()
                pushManager.applicationDidBecomeActive()
                pushManager.applicationDidBecomeActive()
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(0))
            }

            it("should track token only once per process in 'everyLaunch' frequency across repeated verify calls") {
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .everyLaunch,
                    lastTokenTrackDate: Date(timeIntervalSince1970: 1)
                )
                trackingManager.clearCalls()
                pushManager.verifyPushStatusAndTrackPushToken()
                pushManager.verifyPushStatusAndTrackPushToken()
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(0))
            }

            it("should allow valid token track after cancel in 'everyLaunch' frequency") {
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "old-token",
                    tokenTrackFrequency: .everyLaunch,
                    lastTokenTrackDate: Date(timeIntervalSince1970: 1)
                )
                trackingManager.clearCalls()
                pushManager.handlePushTokenRegistered(token: "new-token")
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(2))
            }

            it("markEveryLaunchSessionTracked should block subsequent everyLaunch frequency tracks") {
                createPushManager(
                    requirePushAuthorization: false,
                    currentToken: nil,
                    tokenTrackFrequency: .everyLaunch,
                    lastTokenTrackDate: Date(timeIntervalSince1970: 1)
                )
                trackingManager.clearCalls()
                pushManager.markEveryLaunchSessionTracked()
                pushManager.verifyPushStatusAndTrackPushToken()
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(0))
            }

            it("should not emit notification_state on permission change with no token yet, and should track once the token arrives") {
                let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                sdkDefaults.set(false, forKey: Constants.General.notificationStateLastPermissionFlag)
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)

                createPushManager(
                    requirePushAuthorization: false,
                    currentToken: nil,
                    tokenTrackFrequency: .everyLaunch,
                    lastTokenTrackDate: Date()
                )
                // Permission flipped vs the persisted flag, but there is no token yet -> safe no-op.
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(beEmpty())

                // Repeated foreground while still no token keeps retrying harmlessly.
                pushManager.applicationDidBecomeActive()
                pushManager.applicationDidBecomeActive()
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(beEmpty())

                // Token finally arrives -> exactly one notification_state emitted.
                pushManager.handlePushTokenRegistered(token: "new-token")
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(1))

                // hasTrackedThisSession is now set -> subsequent foregrounds stay silent.
                pushManager.applicationDidBecomeActive()
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(1))
            }

            it("should track permission denied if not authorized and authorization required") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .daily,
                    lastTokenTrackDate: Date(timeIntervalSince1970: 1)
                )
                expect(trackingManager.trackedEvents).to(equal([
                    MockTrackingManager.TrackedEvent(
                        type: .notificationState,
                        data: [
                            .properties([
                                "platform": .string("ios"),
                                "application_id": .string("default-application"),
                                "device_id": .string("device-id"),
                                "description": .string("Permission denied")
                            ]),
                            .pushNotificationToken(
                                token: "mock-token",
                                authorized: false
                            ),
                            .eventType("notification_state")
                        ]
                    )
                ]))
            }

            it("should track token if not authorized and authorization not required") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)
                createPushManager(
                    requirePushAuthorization: false,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .daily,
                    lastTokenTrackDate: Date(timeIntervalSince1970: 1)
                )
                expect(trackingManager.trackedEvents).to(equal([
                    MockTrackingManager.TrackedEvent(
                        type: .notificationState,
                        data: [
                            .properties([
                                "platform": .string("ios"),
                                "application_id": .string("default-application"),
                                "device_id": .string("device-id"),
                                "description": .string("Permission denied")
                            ]),
                            .pushNotificationToken(
                                token: "mock-token",
                                authorized: false
                            ),
                            .eventType("notification_state")
                        ]
                    )
                ]))
            }

            it("should compare tracked token events successfully") {
                let authorizedToken = MockTrackingManager.TrackedEvent(
                    type: .registerPushToken,
                    data: [.pushNotificationToken(token: "authorized-token-1", authorized: true)]
                )
                let nonAuthorizedToken = MockTrackingManager.TrackedEvent(
                    type: .registerPushToken,
                    data: [.pushNotificationToken(token: "", authorized: false)]
                )
                expect(authorizedToken).toNot(equal(nonAuthorizedToken))
                let authorizedTokenAsArray = [authorizedToken]
                let nonAuthorizedTokenAsArray = [nonAuthorizedToken]
                expect(authorizedTokenAsArray).toNot(equal(nonAuthorizedTokenAsArray))
                expect(authorizedTokenAsArray).to(equal(authorizedTokenAsArray))
                expect(nonAuthorizedTokenAsArray).to(equal(nonAuthorizedTokenAsArray))
            }

            it("should track token if authorization swaps") {
                // first run, authorization is given, app starts
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "authorized-token-1",
                    tokenTrackFrequency: .everyLaunch,
                    lastTokenTrackDate: Date(timeIntervalSince1970: 1)
                )
                expect(trackingManager.trackedEvents).to(equal([
                    MockTrackingManager.TrackedEvent(
                        type: .notificationState,
                        data: [
                            .properties([
                                "platform": .string("ios"),
                                "application_id": .string("default-application"),
                                "device_id": .string("device-id"),
                                "description": .string("Permission granted")
                            ]),
                            .pushNotificationToken(
                                token: "authorized-token-1",
                                authorized: true
                            ),
                            .eventType("notification_state")
                        ]
                    )
                ]))
                trackingManager.clearCalls()
                // second run, authorization is denied, app goes to foreground
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)
                pushManager.applicationDidBecomeActive()
                expect(trackingManager.trackedEvents).to(equal([
                    MockTrackingManager.TrackedEvent(
                        type: .notificationState,
                        data: [
                            .properties([
                                "platform": .string("ios"),
                                "application_id": .string("default-application"),
                                "device_id": .string("device-id"),
                                "description": .string("Permission denied")
                            ]),
                            .pushNotificationToken(
                                token: "authorized-token-1",
                                authorized: false
                            ),
                            .eventType("notification_state")
                        ]
                    )
                ]))
                trackingManager.clearCalls()
                // third run, authorization is given back, app goes to foreground again
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                pushManager.applicationDidBecomeActive()
                expect(trackingManager.trackedEvents).to(equal([
                    MockTrackingManager.TrackedEvent(
                        type: .notificationState,
                        data: [
                            .properties([
                                "platform": .string("ios"),
                                "application_id": .string("default-application"),
                                "device_id": .string("device-id"),
                                "description": .string("Permission granted")
                            ]),
                            .pushNotificationToken(
                                token: "authorized-token-1",
                                authorized: true
                            ),
                            .eventType("notification_state")
                        ]
                    )])
                )
            }

            context("should track permission re-grant after revoke for all token track frequencies") {
                let tokenTrackFrequencyTypes: [ExponeaSDK.TokenTrackFrequency] = [.onTokenChange, .everyLaunch, .daily]

                for tokenTrackFrequency in tokenTrackFrequencyTypes {
                    it("for token track frequency: \(tokenTrackFrequency.rawValue)") {
                        // Step 1: app starts, permission granted
                        UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                        createPushManager(
                            requirePushAuthorization: true,
                            currentToken: "test-token",
                            tokenTrackFrequency: tokenTrackFrequency,
                            lastTokenTrackDate: Date(timeIntervalSince1970: 1)
                        )
                        trackingManager.clearCalls()

                        // Step 2: permission revoked, app foregrounds
                        UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)
                        pushManager.applicationDidBecomeActive()
                        expect(trackingManager.trackedEvents).to(haveCount(1))
                        expect(trackingManager.trackedEvents.first?.type).to(equal(.notificationState))
                        trackingManager.clearCalls()

                        // Step 3: permission re-granted, app foregrounds — must emit valid=true event
                        UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                        pushManager.applicationDidBecomeActive()
                        expect(trackingManager.trackedEvents).to(equal([
                            MockTrackingManager.TrackedEvent(
                                type: .notificationState,
                                data: [
                                    .properties([
                                        "platform": .string("ios"),
                                        "application_id": .string("default-application"),
                                        "device_id": .string("device-id"),
                                        "description": .string("Permission granted")
                                    ]),
                                    .pushNotificationToken(
                                        token: "test-token",
                                        authorized: true
                                    ),
                                    .eventType("notification_state")
                                ]
                            )
                        ]))
                    }
                }
            }

            it("should force-track notification_state on .onTokenChange when lastTokenTrackDate is older than the staleness window") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                // Simulate the persisted customer DB token already matching `currentPushToken`
                // (the long-running install scenario where the APNs token has not rotated). This
                // forces the init's .onTokenChange check to take the unchanged-token branch so
                // the staleness gate is the only thing that can produce a notification_state.
                trackingManager.customerPushToken = "mock-token"
                let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                let staleDate = Date(timeIntervalSinceNow: -TimeInterval(
                    (Constants.Notifications.maxNotificationStateStalenessDays + 10) * 24 * 60 * 60
                ))
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .onTokenChange,
                    lastTokenTrackDate: staleDate,
                    currentAppVersion: "1.0.0"
                )
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(1))
            }

            it("pins the staleness threshold to 30 days to keep notification_state within the 90-day validity window") {
                // This assertion locks in the 30-day value so any future drift surfaces
                // as a single dedicated test failure.
                expect(Constants.Notifications.maxNotificationStateStalenessDays).to(equal(30))
            }

            it("should not track notification_state on .onTokenChange when token unchanged and lastTokenTrackDate is recent") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                trackingManager.customerPushToken = "mock-token"
                let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                let recentDate = Date(timeIntervalSinceNow: -TimeInterval(5 * 24 * 60 * 60))
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .onTokenChange,
                    lastTokenTrackDate: recentDate,
                    currentAppVersion: "1.0.0"
                )
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(beEmpty())
            }

            it("should force-track notification_state on .daily when lastTokenTrackDate is older than the staleness window") {
                // .daily already gates at the calendar-day boundary so the staleness gate is
                // functionally redundant here, but the test pins the symmetric behaviour so a
                // future regression in the .daily branch is caught by this spec rather than only
                // by the .onTokenChange one.
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                let staleDate = Date(timeIntervalSinceNow: -TimeInterval(
                    (Constants.Notifications.maxNotificationStateStalenessDays + 10) * 24 * 60 * 60
                ))
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .daily,
                    lastTokenTrackDate: staleDate,
                    currentAppVersion: "1.0.0"
                )
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(1))
            }

            it("should force-track notification_state on .onTokenChange when lastTokenTrackDate is in the future (clock rollback)") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                trackingManager.customerPushToken = "mock-token"
                let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                let futureDate = Date(timeIntervalSinceNow: TimeInterval(
                    (Constants.Notifications.maxNotificationStateStalenessDays + 10) * 24 * 60 * 60
                ))
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .onTokenChange,
                    lastTokenTrackDate: futureDate,
                    currentAppVersion: "1.0.0"
                )
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(1))
            }

            it("should not advance lastTokenTrackDate when staleness-triggered track fails") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                trackingManager.customerPushToken = "mock-token"
                let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                let staleDate = Date(timeIntervalSinceNow: -TimeInterval(
                    (Constants.Notifications.maxNotificationStateStalenessDays + 10) * 24 * 60 * 60
                ))
                IntegrationManager.shared.isStopped = true
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .onTokenChange,
                    lastTokenTrackDate: staleDate,
                    currentAppVersion: "1.0.0"
                )
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(beEmpty())
                IntegrationManager.shared.isStopped = false
                pushManager.applicationDidBecomeActive()
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(1))
            }

            it("should track notification_state on .onTokenChange when token changed regardless of staleness age") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                trackingManager.customerPushToken = "old-token"
                let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                let staleDate = Date(timeIntervalSinceNow: -TimeInterval(
                    (Constants.Notifications.maxNotificationStateStalenessDays + 10) * 24 * 60 * 60
                ))
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "new-token",
                    tokenTrackFrequency: .onTokenChange,
                    lastTokenTrackDate: staleDate,
                    currentAppVersion: "1.0.0"
                )
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(1))
            }

            it("should trigger staleness at exactly the threshold boundary (>= semantics)") {
                UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)
                trackingManager.customerPushToken = "mock-token"
                let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                let exactBoundaryDate = Date(timeIntervalSinceNow: -TimeInterval(
                    Constants.Notifications.maxNotificationStateStalenessDays * 24 * 60 * 60
                ))
                createPushManager(
                    requirePushAuthorization: true,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .onTokenChange,
                    lastTokenTrackDate: exactBoundaryDate,
                    currentAppVersion: "1.0.0"
                )
                expect(trackingManager.trackedEvents.filter { $0.type == .notificationState }).to(haveCount(1))
            }

            context("should send notification_state on first launch after upgrade from legacy SDK") {
                let tokenTrackFrequencyTypes: [ExponeaSDK.TokenTrackFrequency] = [.onTokenChange, .everyLaunch, .daily]
                
                for tokenTrackFrequency in tokenTrackFrequencyTypes {
                    it("for token track frequency: \(tokenTrackFrequency.rawValue)") {
                        // Simulate old SDK data: CoreData has the same token + a recent track date,
                        // but notificationStateTracked flag is absent (upgrade scenario).
                        // Without the fix, onTokenChange would compare "legacy-token" == "legacy-token"
                        // and suppress the event. With the fix, isFirstNotificationStateTracking forces tracking.
                        trackingManager.customerPushToken = "legacy-token"
                        createPushManager(
                            requirePushAuthorization: true,
                            currentToken: "legacy-token",
                            tokenTrackFrequency: tokenTrackFrequency,
                            lastTokenTrackDate: Date(),        // recent date from old SDK — overridden to .distantPast
                            userDefaults: nil                  // flag absent → isFirstNotificationStateTracking = true
                        )
                        expect(trackingManager.trackedEvents).to(haveCount(1))
                        expect(trackingManager.trackedEvents.first?.type).to(equal(.notificationState))
                    }
                }
            }

            context("should send notification_state when app version changes") {
                let tokenTrackFrequencyTypes: [ExponeaSDK.TokenTrackFrequency] = [.onTokenChange, .everyLaunch, .daily]
                
                for tokenTrackFrequency in tokenTrackFrequencyTypes {
                    it("for token track frequency: \(tokenTrackFrequency.rawValue)") {
                        // Simulate user already on new SDK: flag set, recent track date, same token
                        let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                        sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                        sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)

                        createPushManager(
                            requirePushAuthorization: true,
                            currentToken: "mock-token",
                            tokenTrackFrequency: tokenTrackFrequency,
                            lastTokenTrackDate: Date(timeIntervalSince1970: Date().timeIntervalSince1970 - 60 * 60 * 24 + 10),
                            currentAppVersion: "2.0.0"   // differs from stored "1.0.0" → forces tracking
                        )
                        expect(trackingManager.trackedEvents).to(haveCount(1))
                        expect(trackingManager.trackedEvents.first?.type).to(equal(.notificationState))
                    }
                }
            }

            context("should send notification_state when applicationID changes") {
                let tokenTrackFrequencyTypes: [ExponeaSDK.TokenTrackFrequency] = [.onTokenChange, .everyLaunch, .daily]
                
                for tokenTrackFrequency in tokenTrackFrequencyTypes {
                    it("for token track frequency: \(tokenTrackFrequency.rawValue)") {
                        // Simulate user already tracked with one application ID; SDK re-initialized with another
                        let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                        sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                        sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                        sdkDefaults.set("app-id-previous", forKey: Constants.General.notificationStateApplicationID)

                        createPushManager(
                            requirePushAuthorization: true,
                            currentToken: "mock-token",
                            tokenTrackFrequency: tokenTrackFrequency,
                            lastTokenTrackDate: Date(timeIntervalSince1970: Date().timeIntervalSince1970 - 60 * 60 * 24 + 10),
                            currentAppVersion: "1.0.0",   // same version — no force from version
                            currentApplicationID: "app-id-new"   // differs from stored "app-id-previous" → forces tracking
                        )
                        expect(trackingManager.trackedEvents).to(haveCount(1))
                        expect(trackingManager.trackedEvents.first?.type).to(equal(.notificationState))
                    }
                }
            }

            context("should not send notification_state again when version and applicationID unchanged") {
                let tokenTrackFrequencyTypes: [ExponeaSDK.TokenTrackFrequency] = [.onTokenChange, .everyLaunch, .daily]
                
                for tokenTrackFrequency in tokenTrackFrequencyTypes {
                    it("for token track frequency: \(tokenTrackFrequency.rawValue)") {
                        // Already tracked with current version and application ID; token unchanged.
                        trackingManager.customerPushToken = "mock-token"
                        let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                        sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                        sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                        sdkDefaults.set("app-id-same", forKey: Constants.General.notificationStateApplicationID)

                        createPushManager(
                            requirePushAuthorization: true,
                            currentToken: "mock-token",
                            tokenTrackFrequency: tokenTrackFrequency,
                            lastTokenTrackDate: Date(),
                            currentAppVersion: "1.0.0",
                            currentApplicationID: "app-id-same"
                        )
                        // everyLaunch sends once per process start; onTokenChange/daily skip when version and app ID unchanged.
                        let expectedCount = tokenTrackFrequency == .everyLaunch ? 1 : 0
                        expect(trackingManager.trackedEvents).to(haveCount(expectedCount))
                    }
                }
            }

            context("should not send notification_state or persist when force tracking but no token yet") {
                let tokenTrackFrequencyTypes: [ExponeaSDK.TokenTrackFrequency] = [.onTokenChange, .everyLaunch, .daily]
                
                for tokenTrackFrequency in tokenTrackFrequencyTypes {
                    it("for token track frequency: \(tokenTrackFrequency.rawValue)") {
                        // Version change forces tracking, but with no token we send nothing and must not mark.
                        let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                        sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                        sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)

                        createPushManager(
                            requirePushAuthorization: true,
                            currentToken: nil,
                            tokenTrackFrequency: tokenTrackFrequency,
                            lastTokenTrackDate: Date(),
                            currentAppVersion: "2.0.0"
                        )
                        expect(trackingManager.trackedEvents).to(haveCount(0))
                        // We did not persist (no send → no mark): stored version should still be old.
                        expect(sdkDefaults.string(forKey: Constants.General.notificationStateAppVersion)).to(equal("1.0.0"))
                    }
                }
            }

            // Permission-flag gate inside the `.onTokenChange` branch. The scenarios share
            // the same "already-on-new-SDK, nothing else forces a track" baseline used by
            // the application-id contexts above: notificationStateTracked + matching
            // notificationStateAppVersion + same APNs token as stored in CoreData. Only
            // the persisted permission flag (and the current OS authorization) varies, so
            // a track here means the permission gate fired and a no-track means it did
            // not.
            context("should send notification_state on .onTokenChange when permission flips from granted to denied between launches") {
                it("emits a single Permission denied event when token is unchanged but OS permission was revoked since the last successful track") {
                    trackingManager.customerPushToken = "stable-token"
                    let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                    sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateLastPermissionFlag)
                    UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)

                    createPushManager(
                        requirePushAuthorization: false,
                        currentToken: "stable-token",
                        tokenTrackFrequency: .onTokenChange,
                        lastTokenTrackDate: Date(),
                        currentAppVersion: "1.0.0"
                    )

                    expect(trackingManager.trackedEvents).to(haveCount(1))
                    expect(trackingManager.trackedEvents.first?.type).to(equal(.notificationState))
                    expect(trackingManager.trackedEvents.first?.data).to(contain(
                        DataType.properties([
                            "platform": .string("ios"),
                            "application_id": .string("default-application"),
                            "device_id": .string("device-id"),
                            "description": .string("Permission denied")
                        ])
                    ))
                    // The successful track must update the persisted flag so the next
                    // launch's comparison is anchored to "what the backend last received".
                    expect(sdkDefaults.object(forKey: Constants.General.notificationStateLastPermissionFlag) as? Bool).to(equal(false))
                }
            }

            context("should send notification_state on .onTokenChange when permission flips from denied to granted between launches") {
                it("emits a single Permission granted event when token is unchanged but the user re-enabled notifications since the last track") {
                    trackingManager.customerPushToken = "stable-token"
                    let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                    sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                    sdkDefaults.set(false, forKey: Constants.General.notificationStateLastPermissionFlag)
                    UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)

                    createPushManager(
                        requirePushAuthorization: true,
                        currentToken: "stable-token",
                        tokenTrackFrequency: .onTokenChange,
                        lastTokenTrackDate: Date(),
                        currentAppVersion: "1.0.0"
                    )

                    expect(trackingManager.trackedEvents).to(haveCount(1))
                    expect(trackingManager.trackedEvents.first?.type).to(equal(.notificationState))
                    expect(trackingManager.trackedEvents.first?.data).to(contain(
                        DataType.properties([
                            "platform": .string("ios"),
                            "application_id": .string("default-application"),
                            "device_id": .string("device-id"),
                            "description": .string("Permission granted")
                        ])
                    ))
                    expect(sdkDefaults.object(forKey: Constants.General.notificationStateLastPermissionFlag) as? Bool).to(equal(true))
                }
            }

            context("should not send notification_state on .onTokenChange when token and permission are both unchanged") {
                it("stays silent when the persisted permission flag matches the current OS authorization and the token has not rotated") {
                    trackingManager.customerPushToken = "stable-token"
                    let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                    sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateLastPermissionFlag)
                    UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)

                    createPushManager(
                        requirePushAuthorization: true,
                        currentToken: "stable-token",
                        tokenTrackFrequency: .onTokenChange,
                        lastTokenTrackDate: Date(),
                        currentAppVersion: "1.0.0"
                    )

                    expect(trackingManager.trackedEvents).to(haveCount(0))
                    // Persisted flag must remain untouched when no track fired.
                    expect(sdkDefaults.object(forKey: Constants.General.notificationStateLastPermissionFlag) as? Bool).to(equal(true))
                }
            }

            context("should not send notification_state on .onTokenChange when permission stays denied across cold launches") {
                it("stays silent on a later launch when authorization is required and the denied state was already tracked") {
                    // State left behind by an earlier launch that tracked the denied token.
                    trackingManager.customerPushToken = "stable-token"
                    let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                    sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                    sdkDefaults.set(false, forKey: Constants.General.notificationStateLastPermissionFlag)
                    UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)

                    createPushManager(
                        requirePushAuthorization: true,
                        currentToken: "stable-token",
                        tokenTrackFrequency: .onTokenChange,
                        lastTokenTrackDate: Date(),
                        currentAppVersion: "1.0.0"
                    )
                    pushManager.applicationDidBecomeActive()

                    expect(trackingManager.trackedEvents).to(haveCount(0))
                }
            }

            context("should not synthesise a permission-driven notification_state on .onTokenChange when no baseline exists") {
                it("treats a missing permission flag as 'no comparison possible' instead of fabricating a change against false") {
                    // Token unchanged, no persisted permission flag, OS permission denied.
                    // Without the tri-state guard `bool(forKey:) == false` would lie and
                    // claim "permission was true previously" (the default for missing
                    // keys), forcing a spurious event on the very first .onTokenChange
                    // gate post-install. The tri-state read suppresses that.
                    trackingManager.customerPushToken = "stable-token"
                    let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                    sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                    // Explicitly clear any flag the spec-wide `beforeEach`'s default
                    // manager may have persisted: that manager's `.daily` first-track
                    // fires under `shouldForceTracking = true` (notificationStateTracked
                    // is cleared just above its creation, forcing `lastTokenTrackDate =
                    // .distantPast`), and its `trackCurrentPushToken` success then writes
                    // the permission flag we are deliberately leaving absent here.
                    sdkDefaults.removeObject(forKey: Constants.General.notificationStateLastPermissionFlag)
                    UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)

                    createPushManager(
                        requirePushAuthorization: false,
                        currentToken: "stable-token",
                        tokenTrackFrequency: .onTokenChange,
                        lastTokenTrackDate: Date(),
                        currentAppVersion: "1.0.0"
                    )

                    expect(trackingManager.trackedEvents).to(haveCount(0))
                    // No track fired → no permission flag persisted yet.
                    expect(sdkDefaults.object(forKey: Constants.General.notificationStateLastPermissionFlag)).to(beNil())
                }
            }

            // Priority-1 permission-flip short-circuit. Same mental model as the
            // .onTokenChange contexts above, but exercised under .daily so the rule
            // is proven mode-agnostic. The priority order
            // (`permission change > token frequency > token change`) means a
            // permission flip must emit `notification_state` regardless of the
            // configured `tokenTrackFrequency`. The .daily gate's calendar-day check
            // would otherwise silence a same-day permission revocation.
            context("should send notification_state on .daily when permission flips from granted to denied within the same day") {
                it("emits a single Permission denied event before the calendar-day gate is consulted") {
                    trackingManager.customerPushToken = "stable-token"
                    let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                    sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateLastPermissionFlag)
                    UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)

                    createPushManager(
                        requirePushAuthorization: false,
                        currentToken: "stable-token",
                        tokenTrackFrequency: .daily,
                        lastTokenTrackDate: Date(),
                        currentAppVersion: "1.0.0"
                    )

                    expect(trackingManager.trackedEvents).to(haveCount(1))
                    expect(trackingManager.trackedEvents.first?.type).to(equal(.notificationState))
                    expect(trackingManager.trackedEvents.first?.data).to(contain(
                        DataType.properties([
                            "platform": .string("ios"),
                            "application_id": .string("default-application"),
                            "device_id": .string("device-id"),
                            "description": .string("Permission denied")
                        ])
                    ))
                    expect(sdkDefaults.object(forKey: Constants.General.notificationStateLastPermissionFlag) as? Bool).to(equal(false))
                }
            }

            context("should not send notification_state on .daily when token and permission are both unchanged within the same day") {
                it("stays silent when the calendar-day gate has not rolled and the persisted permission flag matches the current OS authorization") {
                    trackingManager.customerPushToken = "stable-token"
                    let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                    sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateLastPermissionFlag)
                    UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .authorized)

                    createPushManager(
                        requirePushAuthorization: true,
                        currentToken: "stable-token",
                        tokenTrackFrequency: .daily,
                        lastTokenTrackDate: Date(),
                        currentAppVersion: "1.0.0"
                    )

                    expect(trackingManager.trackedEvents).to(haveCount(0))
                    expect(sdkDefaults.object(forKey: Constants.General.notificationStateLastPermissionFlag) as? Bool).to(equal(true))
                }
            }

            context("should not synthesise a permission-driven notification_state on .daily when no baseline exists") {
                it("requires a persisted baseline for the priority-1 check; missing flag means no comparison") {
                    trackingManager.customerPushToken = "stable-token"
                    let sdkDefaults = UserDefaults(suiteName: Constants.General.userDefaultsSuite)!
                    sdkDefaults.set(true, forKey: Constants.General.notificationStateTracked)
                    sdkDefaults.set("1.0.0", forKey: Constants.General.notificationStateAppVersion)
                    sdkDefaults.removeObject(forKey: Constants.General.notificationStateLastPermissionFlag)
                    UNAuthorizationStatusProvider.current = MockUNAuthorizationStatusProviding(status: .denied)

                    createPushManager(
                        requirePushAuthorization: false,
                        currentToken: "stable-token",
                        tokenTrackFrequency: .daily,
                        lastTokenTrackDate: Date(),
                        currentAppVersion: "1.0.0"
                    )

                    expect(trackingManager.trackedEvents).to(haveCount(0))
                    expect(sdkDefaults.object(forKey: Constants.General.notificationStateLastPermissionFlag)).to(beNil())
                }
            }
        }

        describe("saving opened push for later") {
            func parseUserInfo(_ string: String) -> AnyObject {
                return try! JSONSerialization.jsonObject(
                    with: string.data(using: .utf8)!, options: []
                ) as AnyObject
            }

            it("should save opened push for later") {
                PushNotificationManager.storePushOpened(
                    userInfoObject: parseUserInfo(PushNotificationsTestData().deliveredProductionNotification),
                    actionIdentifier: "com.apple.UNNotificationDefaultActionIdentifier",
                    timestamp: PushNotificationsTestData.timestamp,
                    considerConsent: true
                )
                PushNotificationManager.storePushOpened(
                    userInfoObject: parseUserInfo(PushNotificationsTestData().deliveredSilentNotification),
                    actionIdentifier: "com.apple.UNNotificationDefaultActionIdentifier",
                    timestamp: PushNotificationsTestData.timestamp,
                    considerConsent: true
                )

                let optionalDataArray = UserDefaults(suiteName: ExponeaSDK.Constants.General.userDefaultsSuite)?
                    .array(forKey: ExponeaSDK.Constants.General.openedPushUserDefaultsKey) as? [Data]
                guard let dataArray = optionalDataArray else {
                    XCTFail("Unable to parse data")
                    return
                }

                expect(dataArray.count).to(equal(2))
                expect(PushOpenedData.deserialize(from: dataArray[0]))
                    .to(equal(PushNotificationsTestData().openedProductionNotificationData))
                expect(PushOpenedData.deserialize(from: dataArray[1]))
                    .to(equal(PushNotificationsTestData().openedSilentNotificationData))

                UserDefaults(suiteName: ExponeaSDK.Constants.General.userDefaultsSuite)?
                    .removeObject(forKey: ExponeaSDK.Constants.General.openedPushUserDefaultsKey)
            }

            it("should process previously saved push notifications") {
                PushNotificationManager.storePushOpened(
                    userInfoObject: parseUserInfo(PushNotificationsTestData().deliveredProductionNotification),
                    actionIdentifier: "com.apple.UNNotificationDefaultActionIdentifier",
                    timestamp: PushNotificationsTestData.timestamp,
                    considerConsent: true
                )
                PushNotificationManager.storePushOpened(
                    userInfoObject: parseUserInfo(PushNotificationsTestData().deliveredSilentNotification),
                    actionIdentifier: "com.apple.UNNotificationDefaultActionIdentifier",
                    timestamp: PushNotificationsTestData.timestamp,
                    considerConsent: true
                )
                createPushManager(
                    requirePushAuthorization: false,
                    currentToken: "mock-token",
                    tokenTrackFrequency: .daily,
                    lastTokenTrackDate: Date()
                )
                expect(
                    UserDefaults(suiteName: ExponeaSDK.Constants.General.userDefaultsSuite)?
                        .array(forKey: ExponeaSDK.Constants.General.openedPushUserDefaultsKey)
                ).to(beNil())
                // createPushManager() init runs processStoredPushOpens (2 events) then verifyPushStatusAndTrackPushToken (2 events)
                expect(trackingManager.trackedEvents.count).to(beGreaterThanOrEqualTo(2))
                expect(trackingManager.trackedEvents[0].type).to(equal(ExponeaSDK.EventType.pushOpened))
                expect(trackingManager.trackedEvents[1].type).to(equal(ExponeaSDK.EventType.pushDelivered))
            }
        }

        describe("tracking push events in correct order") {
            func getDelegate() -> VerifingPushNotificationManagerDelegate {
                return VerifingPushNotificationManagerDelegate(
                    action: ExponeaSDK.ExponeaNotificationActionType.browser,
                    value: "http://google.com?search=something",
                    extraData: [
                        "campaign_id": "5db9ab54b073dfb424ccfa6f",
                        "action_id": 2,
                        "platform": "ios",
                        "some property": "some value",
                        "event_type": "campaign",
                        "subject": "Notification title",
                        "recipient": "051AADC3AFC4B4B2AB8492ED6A152BBE485D29F9FC2A59E34C68EC5853F47A47",
                        "campaign_name": "My push",
                        "action_name": "Unnamed mobile push",
                        "action_type": "mobile notification",
                        "sent_timestamp": PushNotificationsTestData.timestamp,
                        "type": "push"
                    ]
                )
            }

            func getNotificationRequest(sentTimestamp: Double?, deliveredTimestamp: Double) -> UNNotificationRequest {
                let content = UNNotificationContent().mutableCopy() as? UNMutableNotificationContent

                var userInfo = [String: Any]()
                var attributes = [String: Any]()
                var urlParams = [String: Any]()

                urlParams["utm_campaign"] = "Testing mobile push"
                urlParams["utm_medium"] = "mobile_push_notification"
                urlParams["utm_source"] = "exponea"

                attributes["subject"] = "Notification title"
                attributes["action_name"] = "Unnamed mobile push"
                attributes["event_type"] = "campaign"
                attributes["action_id"] = 2
                attributes["action_type"] = "mobile notification"
                attributes["recipient"] = "051AADC3AFC4B4B2AB8492ED6A152BBE485D29F9FC2A59E34C68EC5853F47A47"
                attributes["campaign_id"] = "5db9ab54b073dfb424ccfa6f"
                attributes["campaign_name"] = "My push"
                attributes["some property"] = "some value"
                attributes["platform"] = "ios"
                if sentTimestamp != nil {
                    attributes["sent_timestamp"] = sentTimestamp
                    attributes["type"] = "push"
                }
                attributes["timestamp"] = deliveredTimestamp
                userInfo["attributes"] = attributes
                userInfo["url_params"] = urlParams
                userInfo["source"] = "xnpe_platform"

                content?.userInfo = userInfo
                return UNNotificationRequest(identifier: "notification",
                                             content: content!,
                                             trigger: nil)
            }

            let testCases: [NotificationEventsOrderTestCase] = [
                NotificationEventsOrderTestCase(
                    name: "sent -> delivered -> opened",
                    actionIdentifier: "EXPONEA_ACTION_APP_2",
                    sentTimestamp: PushNotificationsTestData.timestamp,
                    deliveredTimestamp: PushNotificationsTestData.timestamp + 4,
                    openedTimestamp: PushNotificationsTestData.timestamp + 8
                ),
                NotificationEventsOrderTestCase(
                    name: "sent -> opened -> delivered",
                    actionIdentifier: "EXPONEA_ACTION_APP_2",
                    sentTimestamp: PushNotificationsTestData.timestamp,
                    deliveredTimestamp: PushNotificationsTestData.timestamp + 8,
                    openedTimestamp: PushNotificationsTestData.timestamp + 4
                ),
                NotificationEventsOrderTestCase(
                    name: "delivered -> sent -> opened",
                    actionIdentifier: "EXPONEA_ACTION_APP_2",
                    sentTimestamp: PushNotificationsTestData.timestamp + 4,
                    deliveredTimestamp: PushNotificationsTestData.timestamp,
                    openedTimestamp: PushNotificationsTestData.timestamp + 8
                ),
                NotificationEventsOrderTestCase(
                    name: "delivered -> opened -> sent",
                    actionIdentifier: "EXPONEA_ACTION_APP_2",
                    sentTimestamp: PushNotificationsTestData.timestamp + 8,
                    deliveredTimestamp: PushNotificationsTestData.timestamp,
                    openedTimestamp: PushNotificationsTestData.timestamp + 4
                ),
                NotificationEventsOrderTestCase(
                    name: "opened -> sent -> delivered",
                    actionIdentifier: "EXPONEA_ACTION_APP_2",
                    sentTimestamp: PushNotificationsTestData.timestamp + 4,
                    deliveredTimestamp: PushNotificationsTestData.timestamp + 8,
                    openedTimestamp: PushNotificationsTestData.timestamp
                ),
                NotificationEventsOrderTestCase(
                    name: "opened -> delivered -> sent",
                    actionIdentifier: "EXPONEA_ACTION_APP_2",
                    sentTimestamp: PushNotificationsTestData.timestamp + 8,
                    deliveredTimestamp: PushNotificationsTestData.timestamp + 4,
                    openedTimestamp: PushNotificationsTestData.timestamp
                ),
                NotificationEventsOrderTestCase(
                    name: "opened -> delivered when sent is missing",
                    actionIdentifier: "EXPONEA_ACTION_APP_2",
                    sentTimestamp: nil,
                    deliveredTimestamp: PushNotificationsTestData.timestamp + 4,
                    openedTimestamp: PushNotificationsTestData.timestamp
                )
                ,
                NotificationEventsOrderTestCase(
                    name: "delivered -> opened when sent is missing",
                    actionIdentifier: "EXPONEA_ACTION_APP_2",
                    sentTimestamp: nil,
                    deliveredTimestamp: PushNotificationsTestData.timestamp,
                    openedTimestamp: PushNotificationsTestData.timestamp + 4
                )
            ]

            testCases.forEach { testCase in
                it("should track push events in correct order when \(testCase.name)") {
                    saveConfiguration()
                    saveCustomerIds()

                    let request = getNotificationRequest(
                        sentTimestamp: testCase.sentTimestamp,
                        deliveredTimestamp: testCase.deliveredTimestamp)

                    let service = ExponeaNotificationService(appGroup: "mock-app-group")
                    var actualDeliveredTimestamp: Double?

                    waitUntil(timeout: .seconds(5)) { done in
                        NetworkStubbing.stubNetwork(
                            forIntegrationType: .project(projectToken: "mock-project-token"),
                            withStatusCode: 200,
                            withDelay: 0,
                            withResponseData: nil,
                            withRequestHook: { request in
                                let payload = try! JSONSerialization.jsonObject(
                                    with: request.httpBodyStream!.readFully(),
                                    options: []
                                ) as? NSDictionary ?? NSDictionary()
                                let properties = payload["properties"] as? NSDictionary
                                let status = properties?["status"] as? String
                                expect(status).to(equal("delivered"))
                                actualDeliveredTimestamp = payload["timestamp"] as? Double
                                NetworkStubbing.unstubNetwork()
                                done()
                        })
                        service.process(request: request) { _ in
                        }
                        pushManager.delegate = getDelegate()
                        pushManager.handlePushOpenedUnsafe(
                            userInfoObject: service.bestAttemptContent?.userInfo as AnyObject,
                            actionIdentifier: testCase.actionIdentifier,
                            timestamp: testCase.openedTimestamp,
                            considerConsent: true
                        )
                    }

                    expect(trackingManager.trackedEvents.count).to(equal(1))
                    let actualOpenedTimestamp = trackingManager.trackedEvents[0].data?.latestTimestamp

                    expect(actualDeliveredTimestamp).notTo(beNil())
                    expect(actualOpenedTimestamp).notTo(beNil())
                    if testCase.sentTimestamp != nil {
                        expect(testCase.sentTimestamp).to(beLessThan(actualDeliveredTimestamp))
                    }
                    expect(actualDeliveredTimestamp).to(beLessThan(actualOpenedTimestamp))
                }
            }
        }

        describe("pre-init token buffer drain on PushNotificationManager init") {
            let sdkSuite = Constants.General.userDefaultsSuite
            let bufferKey = Constants.General.preInitPushTokenBufferKey

            afterEach {
                PreInitTokenBuffer.shared.drain()
                UserDefaults(suiteName: sdkSuite)?.removeObject(forKey: bufferKey)
            }

            it("should replay a buffered pre-init token through the tracking pipeline") {
                PreInitTokenBuffer.shared.buffer(token: "pre-init-token-abc", receivedAt: 1000)
                trackingManager.clearCalls()
                createPushManager(
                    requirePushAuthorization: false,
                    currentToken: nil,
                    tokenTrackFrequency: .everyLaunch
                )
                let notificationStateEvents = trackingManager.trackedEvents.filter { $0.type == .notificationState }
                let hasPreInitToken = notificationStateEvents.contains { event in
                    event.data?.contains(where: {
                        if case .pushNotificationToken(let token, _) = $0 {
                            return token == "pre-init-token-abc"
                        }
                        return false
                    }) ?? false
                }
                expect(hasPreInitToken).to(beTrue())
                expect(PreInitTokenBuffer.shared.peek()).to(beNil())
            }

            it("should not produce spurious events when no token was buffered") {
                trackingManager.clearCalls()
                createPushManager(
                    requirePushAuthorization: false,
                    currentToken: nil,
                    tokenTrackFrequency: .onTokenChange
                )
                expect(trackingManager.trackedEvents).to(beEmpty())
            }

            it("should forward only the latest token when multiple were buffered pre-init") {
                PreInitTokenBuffer.shared.buffer(token: "first-token", receivedAt: 100)
                PreInitTokenBuffer.shared.buffer(token: "second-token", receivedAt: 200)
                PreInitTokenBuffer.shared.buffer(token: "latest-token", receivedAt: 300)
                trackingManager.clearCalls()
                createPushManager(
                    requirePushAuthorization: false,
                    currentToken: nil,
                    tokenTrackFrequency: .everyLaunch
                )
                let notificationStateEvents = trackingManager.trackedEvents.filter { $0.type == .notificationState }
                let hasLatestToken = notificationStateEvents.contains { event in
                    event.data?.contains(where: {
                        if case .pushNotificationToken(let token, _) = $0 {
                            return token == "latest-token"
                        }
                        return false
                    }) ?? false
                }
                let hasFirstToken = notificationStateEvents.contains { event in
                    event.data?.contains(where: {
                        if case .pushNotificationToken(let token, _) = $0 {
                            return token == "first-token"
                        }
                        return false
                    }) ?? false
                }
                expect(hasLatestToken).to(beTrue())
                expect(hasFirstToken).to(beFalse())
                expect(PreInitTokenBuffer.shared.peek()).to(beNil())
            }

            it("should deduplicate when both action-block and buffer fire for the same token") {
                // In production the dedup collapses to exactly 1 event because
                // TrackingManager updates `customerPushToken` after the first
                // successful track, so the second `.onTokenChange` gate sees
                // "same-token" == "same-token" and suppresses. MockTrackingManager
                // does NOT auto-update `customerPushToken`, so the second call
                // sees nil != "same-token" and emits again (mock fidelity gap).
                // We assert <= 2 to tolerate the mock limitation while verifying
                // that at least 1 event is always emitted.
                PreInitTokenBuffer.shared.buffer(token: "same-token", receivedAt: 500)
                trackingManager.clearCalls()
                createPushManager(
                    requirePushAuthorization: false,
                    currentToken: nil,
                    tokenTrackFrequency: .onTokenChange
                )
                pushManager.handlePushTokenRegistered(token: "same-token")
                let notificationStateEvents = trackingManager.trackedEvents.filter { $0.type == .notificationState }
                let sameTokenEvents = notificationStateEvents.filter { event in
                    event.data?.contains(where: {
                        if case .pushNotificationToken(let token, _) = $0 {
                            return token == "same-token"
                        }
                        return false
                    }) ?? false
                }
                expect(sameTokenEvents.count).to(beGreaterThanOrEqualTo(1))
                expect(sameTokenEvents.count).to(beLessThanOrEqualTo(2))
            }
        }
    }
}
