//
//  TrackEventSpec.swift
//  ExponeaSDKTests
//
//  Created by Panaxeo on 13/04/2018.
//  Copyright © 2018 Exponea. All rights reserved.
//

import Foundation
import Nimble
import Mockingjay
import Quick

@testable import ExponeaSDK
@testable import ExponeaSDKShared

class TrackingManagerSpec: QuickSpec {
    override func spec() {
        describe("TrackingManager") {
            var trackingManager: TrackingManager!
            var repository: RepositoryType!
            var database: DatabaseManagerType!
            var userDefaults: UserDefaults!
            var configuration: ExponeaSDK.Configuration!

            beforeEach {
                Exponea.shared = ExponeaInternal()
                IntegrationManager.shared.isStopped = false
                configuration = try! Configuration(
                    projectToken: UUID().uuidString,
                    authorization: .token("mock-token"),
                    baseUrl: "https://google.com", // has to be real url because of reachability
                    defaultProperties: ["default_prop": "default_value"],
                    allowDefaultCustomerProperties: true
                )
                configuration.automaticSessionTracking = false
                configuration.flushEventMaxRetries = 5
                repository = ServerRepository(configuration: configuration)
                database = try! MockDatabaseManager()
                userDefaults = MockUserDefaults()

                // Mark install event as already tracked
                // - otherwise it's automatically tracked with immediate flushing, which makes testing difficult
                let key = Constants.Keys.installTracked + database.currentCustomer.uuid.uuidString
                userDefaults.set(true, forKey: key)

                trackingManager = try! TrackingManager(
                    repository: repository,
                    database: database,
                    flushingManager: MockFlushingManager(),
                    inAppMessageManager: nil,
                    trackManagerInitializator: { _ in },
                    userDefaults: userDefaults,
                    campaignRepository: CampaignRepository(userDefaults: userDefaults),
                    requirePushAuthorization: repository.configuration.requirePushAuthorization,
                    onEventCallback: { type, event in
                        
                    }
                )
            }

            afterEach {
                NetworkStubbing.unstubNetwork()
            }

            it("should track event into database") {
                let data: [DataType] = [.properties(MockData().properties)]
                expect { try trackingManager.track(EventType.customEvent, with: data) }.notTo(raiseException())
                expect { try database.fetchTrackEvent().count }.to(equal(1))
                Exponea.shared.stopIntegration()
                expect { try trackingManager.track(EventType.customEvent, with: data) }.notTo(raiseException())
                expect { try database.fetchTrackEvent().count }.to(equal(0))
                IntegrationManager.shared.isStopped = false
            }

            it("should add default properties to event with properties") {
                let data: [DataType] = [
                    .properties(["prop": .string("value")]),
                    .timestamp(123456)
                ]
                expect { try trackingManager.track(EventType.customEvent, with: data) }.notTo(raiseException())
                expect { try database.fetchTrackEvent()[0].dataTypes }.to(equal([
                    .properties([
                        "prop": .string("value"),
                        "default_prop": .string("default_value"),
                        "application_id": .string("default-application"),
                        "device_id": .string(TelemetryUtility.getInstallId(userDefaults: userDefaults))
                    ]),
                    .timestamp(123456)
                ]))
            }

            it("should add default properties to event without properties") {
                let data: [DataType] = [.timestamp(123456)]
                expect { try trackingManager.track(EventType.customEvent, with: data) }.notTo(raiseException())
                expect { try database.fetchTrackEvent()[0].dataTypes }.to(equal([
                    .properties([
                        "default_prop": .string("default_value"),
                        "application_id": .string("default-application"),
                        "device_id": .string(TelemetryUtility.getInstallId(userDefaults: userDefaults))
                    ]),
                    .timestamp(123456)
                ]))
            }

            // Regression guard: device-property snapshot must be attached to notification_state
            // events. The wire payload should carry sdk_version / os_version / app_version / etc.
            // so backend & analytics can correlate token reachability issues with the originating
            // device. The check uses key-by-key assertions (not full equality) so the test stays
            // resilient to future SDK / OS version bumps.
            it("should attach device properties to notification_state events") {
                expect {
                    try trackingManager.trackNotificationState(
                        pushToken: "device-token",
                        isValid: true,
                        description: "Permission granted"
                    )
                }.notTo(raiseException())
                let stored = try! database.fetchTrackEvent()
                expect(stored).notTo(beEmpty())
                let properties = stored[0].dataTypes.properties
                expect(properties["sdk_version"] as? String).to(equal(Exponea.version))
                expect(properties["os_name"] as? String).to(equal(Constants.DeviceInfo.osName))
                expect((properties["os_version"] as? String) ?? "").notTo(beEmpty())
                expect((properties["app_version"] as? String) ?? "").notTo(beEmpty())
                expect((properties["device_model"] as? String) ?? "").notTo(beEmpty())
                expect((properties["device_type"] as? String) ?? "").notTo(beEmpty())
                expect(properties["platform"] as? String).to(equal("ios"))
                expect(properties["description"] as? String).to(equal("Permission granted"))
                expect(properties["application_id"] as? String).to(equal("default-application"))
            }

            it("should attach only the allow-listed device properties to notification_state events") {
                trackingManager.device.properties["custom_device_key"] = .string("custom-value")
                expect {
                    try trackingManager.trackNotificationState(
                        pushToken: "device-token",
                        isValid: true,
                        description: "Permission granted"
                    )
                }.notTo(raiseException())
                let stored = try! database.fetchTrackEvent()
                    .filter { $0.eventType == Constants.EventTypes.notificationState }
                expect(stored.count).to(equal(1))
                let properties = stored.first?.dataTypes.properties ?? [:]
                expect(Set(properties.keys)).to(equal([
                    "os_name", "os_version", "sdk", "sdk_version", "device_model", "device_type", "app_version",
                    "application_id", "device_id", "platform", "push_notification_token", "valid", "description"
                ]))
                expect(properties["platform"] as? String).to(equal("ios"))
            }

            context("updateLastEvent") {
                it("should do nothing without events") {
                    let updateData = DataType.properties(["testkey": .string("testvalue")])
                    expect {
                        try trackingManager.updateLastPendingEvent(ofType: Constants.EventTypes.sessionStart,
                                                            with: updateData)
                    }.notTo(raiseException())
                }

                it("should update event") {
                    let updateData = DataType.properties(["testkey": .string("testvalue")])
                    expect {
                        try trackingManager.track(EventType.sessionEnd, with: [])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.updateLastPendingEvent(ofType: Constants.EventTypes.sessionEnd,
                                                            with: updateData)
                    }.notTo(raiseException())
                    let trackEvent = try! trackingManager.database.fetchTrackEvent().first!
                    expect { trackEvent.dataTypes.properties["testkey"] as? String }.to(equal("testvalue"))
                }

                it("should only update last event") {
                    let updateData = DataType.properties(["testkey": .string("testvalue")])
                    expect {
                        try trackingManager.track(EventType.sessionEnd,
                                                  with: [DataType.properties(["order": .string("1")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.track(EventType.sessionEnd,
                                                  with: [DataType.properties(["order": .string("2")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.track(EventType.sessionEnd,
                                                  with: [DataType.properties(["order": .string("3")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.updateLastPendingEvent(ofType: Constants.EventTypes.sessionEnd,
                                                            with: updateData)
                    }.notTo(raiseException())
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    trackEvents.forEach { trackEvent in
                        if trackEvent.eventType == Constants.EventTypes.sessionEnd {
                            let order = trackEvent.dataTypes.properties["order"] as? String
                            let insertedData = trackEvent.dataTypes.properties["testkey"] as? String
                            if order == "3" {
                                expect { insertedData }.to(equal("testvalue"))
                            } else {
                                expect { insertedData }.to(beNil())
                            }
                        }
                    }
                    Exponea.shared.stopIntegration()
                    expect {
                        try trackingManager.track(EventType.sessionEnd,
                                                  with: [DataType.properties(["order": .string("1")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.track(EventType.sessionEnd,
                                                  with: [DataType.properties(["order": .string("2")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.track(EventType.sessionEnd,
                                                  with: [DataType.properties(["order": .string("3")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.updateLastPendingEvent(ofType: Constants.EventTypes.sessionEnd,
                                                            with: updateData)
                    }.notTo(raiseException())
                    let trackEventsAfter = try! trackingManager.database.fetchTrackEvent()
                    expect { trackEventsAfter.count }.to(equal(0))
                    IntegrationManager.shared.isStopped = false
                }

                it("should update multiple events if there are multiple project tokens") {
                    let updateData = DataType.properties(["testkey": .string("testvalue")])
                    expect {
                        try trackingManager.track(EventType.sessionStart,
                                                  with: [DataType.properties(["order": .string("1")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.track(EventType.sessionStart,
                                                  with: [DataType.properties(["order": .string("2")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.track(EventType.sessionStart,
                                                  with: [DataType.properties(["order": .string("3")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.updateLastPendingEvent(ofType: Constants.EventTypes.sessionStart,
                                                            with: updateData)
                    }.notTo(raiseException())
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    trackEvents.forEach { trackEvent in
                        if trackEvent.eventType == Constants.EventTypes.sessionStart {
                            if trackEvent.eventType == Constants.EventTypes.sessionEnd {
                                let order = trackEvent.dataTypes.properties["order"] as? String
                                let insertedData = trackEvent.dataTypes.properties["testkey"] as? String
                                if order == "3" {
                                    expect { insertedData }.to(equal("testvalue"))
                                } else {
                                    expect { insertedData }.to(beNil())
                                }
                            }
                        }
                    }
                    Exponea.shared.stopIntegration()
                    expect {
                        try trackingManager.track(EventType.sessionStart,
                                                  with: [DataType.properties(["order": .string("1")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.track(EventType.sessionStart,
                                                  with: [DataType.properties(["order": .string("2")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.track(EventType.sessionStart,
                                                  with: [DataType.properties(["order": .string("3")])])
                    }.notTo(raiseException())
                    expect {
                        try trackingManager.updateLastPendingEvent(ofType: Constants.EventTypes.sessionStart,
                                                            with: updateData)
                    }.notTo(raiseException())
                    let trackEventsAfter = try! trackingManager.database.fetchTrackEvent()
                    expect { trackEventsAfter.count }.to(equal(0))
                    IntegrationManager.shared.isStopped = false
                }
            }
            context("InAppMessageTrackingDelegate") {
                it("should track click in-app message event") {
                    trackingManager.track(
                        .click(buttonLabel: "mock-text", url: "mock-url"),
                        for: SampleInAppMessage.getSampleInAppMessage(),
                        trackingAllowed: true,
                        isUserInteraction: true
                    )
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEvents.count).to(equal(1))
                    let event = trackEvents[0]
                    expect(event.eventType).to(equal(Constants.EventTypes.banner))
                    expect(event.dataTypes.properties["banner_id"] as? String).to(equal("5dd86f44511946ea55132f29"))
                    expect(event.dataTypes.properties["banner_name"] as? String)
                        .to(equal("Test serving in-app message"))
                    expect(event.dataTypes.properties["banner_type"] as? String).to(equal("modal"))
                    expect(event.dataTypes.properties["action"] as? String).to(equal("click"))
                    expect(event.dataTypes.properties["text"] as? String).to(equal("mock-text"))
                    expect(event.dataTypes.properties["interaction"] as? Bool).to(equal(true))
                    expect(event.dataTypes.properties["variant_id"] as? Int).to(equal(0))
                    expect(event.dataTypes.properties["variant_name"] as? String).to(equal("Variant A"))
                    Exponea.shared.stopIntegration()
                    trackingManager.track(
                        .click(buttonLabel: "mock-text", url: "mock-url"),
                        for: SampleInAppMessage.getSampleInAppMessage(),
                        trackingAllowed: true,
                        isUserInteraction: true
                    )
                    let trackEventsAfter = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEventsAfter.count).to(equal(0))
                    IntegrationManager.shared.isStopped = false
                }
                
                it("should track in-app message type as modal") {
                    trackingManager.track(
                        .click(buttonLabel: "mock-text", url: "mock-url"),
                        for: SampleInAppMessage.getSampleInAppMessage(messageType: "modal"),
                        trackingAllowed: true,
                        isUserInteraction: true
                    )
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEvents.count).to(equal(1))
                    let event = trackEvents[0]
                    expect(event.eventType).to(equal(Constants.EventTypes.banner))
                    expect(event.dataTypes.properties["banner_type"] as? String).to(equal("modal"))
                    Exponea.shared.stopIntegration()
                    trackingManager.track(
                        .click(buttonLabel: "mock-text", url: "mock-url"),
                        for: SampleInAppMessage.getSampleInAppMessage(messageType: "modal"),
                        trackingAllowed: true,
                        isUserInteraction: true
                    )
                    let trackEvents2 = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEvents2.count).to(equal(0))
                    IntegrationManager.shared.isStopped = false
                }
                
                it("should track in-app message type as alert") {
                    trackingManager.track(
                        .click(buttonLabel: "mock-text", url: "mock-url"),
                        for: SampleInAppMessage.getSampleInAppMessage(messageType: "alert"),
                        trackingAllowed: true,
                        isUserInteraction: true
                    )
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEvents.count).to(equal(1))
                    let event = trackEvents[0]
                    expect(event.eventType).to(equal(Constants.EventTypes.banner))
                    expect(event.dataTypes.properties["banner_type"] as? String).to(equal("alert"))
                }
                
                it("should track in-app message type as fullscreen") {
                    trackingManager.track(
                        .click(buttonLabel: "mock-text", url: "mock-url"),
                        for: SampleInAppMessage.getSampleInAppMessage(messageType: "fullscreen"),
                        trackingAllowed: true,
                        isUserInteraction: true
                    )
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEvents.count).to(equal(1))
                    let event = trackEvents[0]
                    expect(event.eventType).to(equal(Constants.EventTypes.banner))
                    expect(event.dataTypes.properties["banner_type"] as? String).to(equal("fullscreen"))
                }
                
                it("should track in-app message type as slide_in") {
                    trackingManager.track(
                        .click(buttonLabel: "mock-text", url: "mock-url"),
                        for: SampleInAppMessage.getSampleInAppMessage(messageType: "slide_in"),
                        trackingAllowed: true,
                        isUserInteraction: true
                    )
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEvents.count).to(equal(1))
                    let event = trackEvents[0]
                    expect(event.eventType).to(equal(Constants.EventTypes.banner))
                    expect(event.dataTypes.properties["banner_type"] as? String).to(equal("slide_in"))
                }
                
                it("should track in-app message type as freeform") {
                    trackingManager.track(
                        .click(buttonLabel: "mock-text", url: "mock-url"),
                        for: SampleInAppMessage.getSampleInAppMessage(messageType: nil, isHtml: true),
                        trackingAllowed: true,
                        isUserInteraction: true
                    )
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEvents.count).to(equal(1))
                    let event = trackEvents[0]
                    expect(event.eventType).to(equal(Constants.EventTypes.banner))
                    expect(event.dataTypes.properties["banner_type"] as? String).to(equal("freeform"))
                }
                
                it("should track in-app message type as alert for unknown type") {
                    trackingManager.track(
                        .click(buttonLabel: "mock-text", url: "mock-url"),
                        for: SampleInAppMessage.getSampleInAppMessage(messageType: "non-existing_type", isHtml: false),
                        trackingAllowed: true,
                        isUserInteraction: true
                    )
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEvents.count).to(equal(1))
                    let event = trackEvents[0]
                    expect(event.eventType).to(equal(Constants.EventTypes.banner))
                    expect(event.dataTypes.properties["banner_type"] as? String).to(equal("alert"))
                }

                it("should track close in-app message event") {
                    trackingManager.track(
                        .close(buttonLabel: nil),
                        for: SampleInAppMessage.getSampleInAppMessage(),
                        trackingAllowed: true
                    )
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEvents.count).to(equal(1))
                    let event = trackEvents[0]
                    expect(event.eventType).to(equal(Constants.EventTypes.banner))
                    expect(event.dataTypes.properties["banner_id"] as? String).to(equal("5dd86f44511946ea55132f29"))
                    expect(event.dataTypes.properties["banner_name"] as? String)
                        .to(equal("Test serving in-app message"))
                    expect(event.dataTypes.properties["banner_type"] as? String).to(equal("modal"))
                    expect(event.dataTypes.properties["action"] as? String).to(equal("close"))
                    expect(event.dataTypes.properties["text"] as? String).to(beNil())
                    expect(event.dataTypes.properties["interaction"] as? Bool).to(equal(false))
                    expect(event.dataTypes.properties["variant_id"] as? Int).to(equal(0))
                    expect(event.dataTypes.properties["variant_name"] as? String).to(equal("Variant A"))
                }
            }
            context("SessionTracking") {
                it("should track manual session start event") {
                    trackingManager.manualSessionStart()
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEvents.count).to(equal(1))
                    let event = trackEvents[0]
                    if trackEvents.count == 1 {
                        expect(event.eventType).to(equal(Constants.EventTypes.sessionStart))
                    }
                }

                it("should track manual session end event") {
                    trackingManager.manualSessionStart()
                    trackingManager.manualSessionEnd()
                    let trackEvents = try! trackingManager.database.fetchTrackEvent()
                    expect(trackEvents.count).to(equal(2))
                    if trackEvents.count == 2 {
                        expect(trackEvents[0].eventType).to(equal(Constants.EventTypes.sessionStart))
                        expect(trackEvents[1].eventType).to(equal(Constants.EventTypes.sessionEnd))
                    }
                }
            }
        }
    }
}
