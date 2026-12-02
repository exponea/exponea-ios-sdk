//
//  DatabaseSpec.swift
//  ExponeaSDKTests
//
//  Created by Dominik Hadl on 22/08/2018.
//  Copyright © 2018 Exponea. All rights reserved.
//

import XCTest
import Quick
import Nimble
import CoreData

@testable import ExponeaSDK

private enum TestConfigSource: String {
    case project
    case stream
}
private typealias TestDatabaseManagerInput = (source: TestConfigSource, exponeaIntegrationType: any ExponeaIntegrationType)

class DatabaseManagerSpec: QuickSpec {

    override func spec() {
        let inMemoryDescription = NSPersistentStoreDescription()
        inMemoryDescription.type = NSInMemoryStoreType

        var db: DatabaseManager!

        let inputs: [TestDatabaseManagerInput] = [
            (source: .project, exponeaIntegrationType: ExponeaProject(baseUrl: "http://mock-url.com", projectToken: "mytoken", authorization: Authorization.none)),
            (source: .stream, exponeaIntegrationType: ExponeaIntegration(baseUrl: "http://mock-url.com", streamId: "mytoken"))
        ]

        context("A database manager") {
            for input in inputs {
                context("Type \(input.source.rawValue)") {
                    runAllDatabaseManagerTests(input: input)
                }
            }
        }

        // Specs reset the shared on-disk store with the test helper `clear()` while SDK instances from earlier
        // tests still have it open. Those instances must keep working, and must not read deleted events or
        // customers, because reading a deleted customer traps in `Customer.ids`.
        describe("the test helper clear()") {
            let project = ExponeaProject(
                baseUrl: "http://mock-url.com",
                projectToken: "mytoken",
                authorization: Authorization.none
            )
            var storeDirectory: URL!
            var storeDescription: NSPersistentStoreDescription!
            var leftover: DatabaseManager!
            var cleaner: DatabaseManager!

            // Every manager here opens the same SQLite file, like SDK instances sharing the default store,
            // but the file is private to the test, so SDK instances left by other specs cannot touch it.
            func makeManager() -> DatabaseManager {
                try! DatabaseManager(persistentStoreDescriptions: [storeDescription])
            }

            // Stored rows of every entity in the model, read through a fresh context so nothing is cached.
            func storedRowCounts(in manager: DatabaseManager) -> [String: Int] {
                let context = manager.persistentContainer.newBackgroundContext()
                var counts: [String: Int] = [:]
                context.performAndWait {
                    for entity in manager.persistentContainer.managedObjectModel.entities where !entity.isAbstract {
                        guard let name = entity.name else { continue }
                        counts[name] = try! context.count(for: NSFetchRequest<NSManagedObject>(entityName: name))
                    }
                }
                return counts
            }

            func trackEventWithProperties(_ manager: DatabaseManager, type: String) {
                try! manager.trackEvent(
                    with: [.eventType(type), .properties(["key": .string("value")])],
                    into: project
                )
            }

            beforeEach {
                IntegrationManager.shared.isStopped = false
                storeDirectory = FileManager.default.temporaryDirectory
                    .appendingPathComponent("DatabaseManagerSpec-\(UUID().uuidString)", isDirectory: true)
                try! FileManager.default.createDirectory(at: storeDirectory, withIntermediateDirectories: true)
                storeDescription = NSPersistentStoreDescription(
                    url: storeDirectory.appendingPathComponent("DatabaseModel.sqlite")
                )
                cleaner = makeManager()
                leftover = makeManager()
            }

            afterEach {
                leftover = nil
                cleaner = nil
                try? FileManager.default.removeItem(at: storeDirectory)
            }

            it("empties the store") {
                trackEventWithProperties(leftover, type: "before_clear")
                try! leftover.identifyCustomer(
                    with: [.customerIds(["registered": "test@example.com"]), .properties(["key": .string("value")])],
                    into: project
                )
                let before = storedRowCounts(in: cleaner)
                // Every entity in the model has rows, so the check below covers all of them.
                expect(before.filter { $0.value == 0 }).to(
                    beEmpty(),
                    description: "Create rows for every entity in the model so clear() is checked against all of them"
                )

                try! cleaner.clear()

                expect(storedRowCounts(in: cleaner).filter { $0.value > 0 }).to(beEmpty())
            }

            it("wins over a change another manager saves during clear()") {
                trackEventWithProperties(leftover, type: "changed_during_clear")
                let event = try! leftover.fetchTrackEvent().first!

                // The leftover updates the event after clear() marked it for deletion and before it saves.
                expect {
                    try cleaner.clear(beforeSave: { try! leftover.addRetry(event.databaseObjectProxy) })
                }.toNot(throwError())

                expect(storedRowCounts(in: cleaner).filter { $0.value > 0 }).to(beEmpty())
            }

            it("deletes a row another manager inserts during clear()") {
                trackEventWithProperties(leftover, type: "before_clear")

                // The leftover tracks an event for the customer that clear() already marked for deletion.
                expect {
                    try cleaner.clear(beforeSave: { trackEventWithProperties(leftover, type: "inserted_during_clear") })
                }.toNot(throwError())

                expect(storedRowCounts(in: cleaner).filter { $0.value > 0 }).to(beEmpty())
            }

            it("keeps another open DatabaseManager working") {
                try! leftover.trackEvent(with: [.eventType("before_clear")], into: project)
                try! cleaner.clear()

                // The next test's SDK starts on the cleared store and tracks for its own new customer.
                let next = makeManager()
                try! next.trackEvent(with: [.eventType("after_clear")], into: project)
                let nextCookie = next.currentCustomer.uuid.uuidString

                // The leftover reads that event, which resolves its customer through its own stale context.
                let events = try! leftover.fetchTrackEvent()
                expect(events.map(\.eventType)).to(equal(["after_clear"]))
                expect(events.first?.customerIds["cookie"]).to(equal(nextCookie))

                // The leftover can still track, and both events are readable.
                try! leftover.trackEvent(with: [.eventType("from_leftover")], into: project)
                expect(try! next.fetchTrackEvent().count).to(equal(2))
            }
        }

        context("Authorization persistence") {
            let oldProject = ExponeaProject(
                baseUrl: "http://old-url.com",
                projectToken: "old-project",
                authorization: .token("old-auth")
            )
            let newMainProject = ExponeaProject(
                baseUrl: "http://new-url.com",
                projectToken: "new-project",
                authorization: .token("new-auth")
            )
            let stream = ExponeaIntegration(baseUrl: "http://stream-url.com", streamId: "stream-id")
            let eventData: [DataType] = [
                .properties(["customprop": .string("customval")]),
                .eventType("myevent")
            ]
            let customerData: [DataType] = [
                .customerIds(["registered": "myemail"]),
                .properties(["customprop": .string("customval")])
            ]

            beforeEach {
                IntegrationManager.shared.isStopped = false
                db = try! DatabaseManager(persistentStoreDescriptions: [inMemoryDescription])
            }

            func resolvedAuthorization(_ object: FlushableObject) -> Authorization? {
                let trackingObject = object.getTrackingObject(
                    defaultBaseUrl: newMainProject.baseUrl,
                    defaultIntegrationId: newMainProject.projectToken,
                    defaultAuthorization: newMainProject.authorization
                )
                return (trackingObject.exponeaProject as? ExponeaProject)?.authorization
            }

            it("should persist project authorization on tracked event") {
                expect { try db.trackEvent(with: eventData, into: oldProject) }.toNot(raiseException())
                let objects = (try? db.fetchTrackEvent()) ?? []
                expect(objects.count).to(equal(1))
                expect(objects.first?.authorization).to(equal(.token("old-auth")))
            }

            it("should persist project authorization on customer update") {
                expect { try db.identifyCustomer(with: customerData, into: oldProject) }.toNot(raiseException())
                let objects = (try? db.fetchTrackCustomer()) ?? []
                expect(objects.count).to(equal(1))
                expect(objects.first?.authorization).to(equal(.token("old-auth")))
            }

            it("should keep each mapped project's authorization") {
                let mappedProject = ExponeaProject(
                    baseUrl: "http://mapped-url.com",
                    projectToken: "mapped-project",
                    authorization: .token("mapped-auth")
                )
                expect { try db.trackEvent(with: eventData, into: oldProject) }.toNot(raiseException())
                expect { try db.trackEvent(with: eventData, into: mappedProject) }.toNot(raiseException())
                let objects = (try? db.fetchTrackEvent()) ?? []
                let authByProject = Dictionary(
                    uniqueKeysWithValues: objects.compactMap { object in
                        object.integrationId.map { ($0, object.authorization) }
                    }
                )
                expect(authByProject["old-project"]).to(equal(.token("old-auth")))
                expect(authByProject["mapped-project"]).to(equal(.token("mapped-auth")))
            }

            it("should not substitute the main project's authorization for a project without authorization") {
                let noAuthProject = ExponeaProject(
                    baseUrl: "http://no-auth-url.com",
                    projectToken: "no-auth-project",
                    authorization: .none
                )
                expect { try db.trackEvent(with: eventData, into: noAuthProject) }.toNot(raiseException())
                expect { try db.identifyCustomer(with: customerData, into: noAuthProject) }.toNot(raiseException())
                guard let event = (try? db.fetchTrackEvent())?.first,
                      let customer = (try? db.fetchTrackCustomer())?.first else {
                    fail("Rows not stored")
                    return
                }
                expect(event.authorization).to(equal(Authorization.none))
                expect(resolvedAuthorization(event)).to(equal(Authorization.none))
                expect(resolvedAuthorization(customer)).to(equal(Authorization.none))
            }

            it("should fall back to the main project's authorization for rows queued by older SDK versions") {
                expect { try db.trackEvent(with: eventData, into: oldProject) }.toNot(raiseException())
                expect { try db.identifyCustomer(with: customerData, into: oldProject) }.toNot(raiseException())
                guard let eventId = (try? db.fetchTrackEvent())?.first?.databaseObjectProxy.objectID,
                      let customerId = (try? db.fetchTrackCustomer())?.first?.databaseObjectProxy.objectID else {
                    fail("Rows not stored")
                    return
                }
                // Older SDK versions stored no authorization on project rows.
                var legacyRows: [FlushableObject] = []
                let context = db.persistentContainer.newBackgroundContext()
                context.performAndWait {
                    guard let event = context.object(with: eventId) as? TrackEvent,
                          let customer = context.object(with: customerId) as? TrackCustomer else { return }
                    event.authorizationString = nil
                    customer.authorizationString = nil
                    legacyRows = [TrackEventProxy(event), TrackCustomerProxy(customer)]
                }
                expect(legacyRows.count).to(equal(2))
                for row in legacyRows {
                    expect(resolvedAuthorization(row)).to(equal(newMainProject.authorization))
                }
            }

            it("should not persist authorization for stream integration") {
                expect { try db.trackEvent(with: eventData, into: stream) }.toNot(raiseException())
                expect { try db.identifyCustomer(with: customerData, into: stream) }.toNot(raiseException())
                expect((try? db.fetchTrackEvent())?.first?.authorization ?? nil).to(beNil())
                expect((try? db.fetchTrackCustomer())?.first?.authorization ?? nil).to(beNil())
            }
        }

        func runAllDatabaseManagerTests(input: TestDatabaseManagerInput) {
            beforeEach {
                IntegrationManager.shared.isStopped = false
                db = try! DatabaseManager(persistentStoreDescriptions: [inMemoryDescription])
            }

            describe("when properly instantiated", {
                let customerData: [DataType] = [
                    .timestamp(100),
                    .customerIds(["registered": "myemail"]),
                    .properties(["customprop": .string("customval")])
                ]

                let eventData: [DataType] = [
                    .timestamp(100),
                    .properties(["customprop": .string("customval")]),
                    .eventType("myevent")
                ]

                describe("customer handling") {
                    it("should create first customer") {
                        expect(db.currentCustomer).toNot(beNil())
                    }
                    it("should create multiple customers") {
                        expect(db.customers.count).to(equal(1))
                        db.makeNewCustomer()
                        expect(db.customers.count).to(equal(2))
                        db.makeNewCustomer()
                        expect(db.customers.count).to(equal(3))
                    }

                    it("should return latest customer as currentCustomer") {
                        let firstUUID = db.currentCustomer.uuid
                        db.makeNewCustomer()
                        let secondUUID = db.currentCustomer.uuid
                        expect(firstUUID).notTo(equal(secondUUID))
                        db.makeNewCustomer()
                        let thirdUUID = db.currentCustomer.uuid
                        expect(firstUUID).notTo(equal(thirdUUID))
                        expect(secondUUID).notTo(equal(thirdUUID))
                    }

                    it("should delete old customers without events") {
                        _ = db.currentCustomer.uuid
                        db.makeNewCustomer()
                        expect(db.customers.count).to(equal(2))
                        // old customer has no events, it is deleted while fetching current customer
                        let secondUUID = db.currentCustomer.uuid
                        expect(db.customers.count).to(equal(1))
                        expect(db.customers[0].uuid).to(equal(secondUUID))
                    }

                    it("should not delete old customers with events assigned") {
                        let firstUUID = db.currentCustomer.uuid
                        
                        switch input.source {
                        case .project:
                            try! db.identifyCustomer(
                                with: [.customerIds(["email": "a@b.com"])],
                                into: ExponeaProject(projectToken: "mock", authorization: Authorization.none)
                            )
                        case .stream:
                            try! db.identifyCustomer(
                                with: [.customerIds(["email": "a@b.com"])],
                                into: ExponeaIntegration(streamId: "mock")
                            )
                        }
                        
                        db.makeNewCustomer()
                        expect(db.customers.count).to(equal(2))
                        let identify = try! db.fetchTrackCustomer()[0]
                        expect(identify.customerIds["cookie"]).to(equal(firstUUID.uuidString))
                        try! db.delete(identify.databaseObjectProxy)
                        _ = db.currentCustomer
                        expect(db.customers.count).to(equal(1))
                    }
                }
                it("should identify, fetch and delete a customer identification", closure: {
                    var objects: [TrackCustomerProxy] = []
                    expect { try db.identifyCustomer(with: customerData, into: input.exponeaIntegrationType) }.toNot(raiseException())
                    expect { objects = try db.fetchTrackCustomer() }.toNot(raiseException())
                    expect(objects.count).to(equal(1))

                    let object = objects[0]
                    expect(db.currentCustomer.ids["registered"]).to(equal("myemail"))
                    expect(object.integrationId).to(equal("mytoken"))
                    let props = object.dataTypes.properties
                    expect(props.count).to(equal(1))

                    expect(props["customprop"] as? String).to(equal("customval"))

                    expect(object.timestamp).to(equal(100))

                    expect { try db.delete(object.databaseObjectProxy) }.toNot(raiseException())
                    expect { objects = try db.fetchTrackCustomer() }.toNot(raiseException())
                    expect(objects).to(beEmpty())
                })

                it("should count customer identifications") {
                    expect(try? db.countTrackCustomer()).to(equal(0))
                    expect { try db.identifyCustomer(with: customerData, into: input.exponeaIntegrationType) }.toNot(raiseException())
                    expect(try? db.countTrackCustomer()).to(equal(1))
                    expect { try db.identifyCustomer(with: customerData, into: input.exponeaIntegrationType) }.toNot(raiseException())
                    expect(try? db.countTrackCustomer()).to(equal(2))
                }

                it("should track, fetch and delete an event", closure: {
                    var objects: [TrackEventProxy] = []
                    expect { try db.trackEvent(with: eventData, into: input.exponeaIntegrationType) }.toNot(raiseException())
                    expect { objects = try db.fetchTrackEvent() }.toNot(raiseException())
                    expect(objects.count).to(equal(1))

                    let object = objects[0]
                    expect(object.integrationId).to(equal("mytoken"))
                    expect(object.dataTypes.properties["customprop"] as? String).to(equal("customval"))
                    expect(object.timestamp).to(equal(100))
                    expect(object.eventType).to(equal("myevent"))

                    expect { try db.delete(object.databaseObjectProxy) }.toNot(raiseException())
                    expect { objects = try db.fetchTrackEvent() }.toNot(raiseException())
                    expect(objects).to(beEmpty())
                })

                it("should track event with complex properties") {
                    let complexData: [DataType] = [.properties([
                        "array": [123, "abc", false].jsonValue,
                        "dictionary": ["int": 123, "string": "abc", "bool": true].jsonValue
                    ])]
                    expect { try db.trackEvent(with: complexData, into: input.exponeaIntegrationType) }.toNot(raiseException())
                    let objects: [TrackEventProxy] = (try? db.fetchTrackEvent()) ?? []
                    let object: TrackEventProxy = objects[0]
                    expect(object.dataTypes.properties["array"]??.jsonValue)
                        .to(equal([123, "abc", false].jsonValue))
                    expect(object.dataTypes.properties["dictionary"]??.jsonValue)
                        .to(equal(["int": 123, "string": "abc", "bool": true].jsonValue))
                }

                it("should count events") {
                    expect(try? db.countTrackEvent()).to(equal(0))
                    expect { try db.trackEvent(with: eventData, into: input.exponeaIntegrationType) }.toNot(raiseException())
                    expect(try? db.countTrackEvent()).to(equal(1))
                    expect { try db.trackEvent(with: eventData, into: input.exponeaIntegrationType) }.toNot(raiseException())
                    expect(try? db.countTrackEvent()).to(equal(2))
                }

                describe("update", {
                    func createSampleEvent() -> TrackEventProxy {
                        var objects: [TrackEventProxy] = []
                        expect { try db.trackEvent(with: eventData, into: input.exponeaIntegrationType) }.toNot(raiseException())
                        expect { objects = try db.fetchTrackEvent() }.toNot(raiseException())
                        expect(objects.count).to(equal(1))

                        return objects[0]
                    }

                    func fetchSampleEvent() -> TrackEventProxy {
                        var objects: [TrackEventProxy] = []
                        expect { objects = try db.fetchTrackEvent() }.toNot(raiseException())
                        expect(objects.count).to(equal(1))
                        return objects[0]
                    }

                    it("should add new property", closure: {
                        let sampleEvent = createSampleEvent()
                        let updateData = DataType.properties(["newcustomprop": .string("newcustomval")])
                        expect {
                            try db.updateEvent(withId: sampleEvent.databaseObjectProxy.objectID, withData: updateData)
                        }.toNot(raiseException())
                        let updatedEvent = fetchSampleEvent()
                        expect { updatedEvent.dataTypes.properties.count }.to(equal(2))
                        expect { updatedEvent.dataTypes.properties["customprop"] as? String }.to(equal("customval"))
                        expect {
                            updatedEvent.dataTypes.properties["newcustomprop"] as? String
                        }.to(equal("newcustomval"))
                    })

                    it("should update existing property", closure: {
                        let sampleEvent = createSampleEvent()
                        let updateData = DataType.properties(["customprop": .string("newcustomval")])
                        expect {
                            try db.updateEvent(withId: sampleEvent.databaseObjectProxy.objectID, withData: updateData)
                        }.toNot(raiseException())
                        let updatedEvent = fetchSampleEvent()
                        expect { updatedEvent.dataTypes.properties.count }.to(equal(1))
                        expect { updatedEvent.dataTypes.properties["customprop"] as? String }.to(equal("newcustomval"))
                    })

                    it("should throw updating an object if it was deleted", closure: {
                        let sampleEvent = createSampleEvent()
                        expect { try db.delete(sampleEvent.databaseObjectProxy) }.toNot(raiseException())
                        let updateData = DataType.properties(["newcustomprop": .string("newcustomval")])
                        expect {
                            try db.updateEvent(withId: sampleEvent.databaseObjectProxy.objectID, withData: updateData)

                        }.to(throwError(DatabaseManagerError.objectDoesNotExist))
                    })

                    it("should throw updating wrong object", closure: {
                        let customer = db.currentCustomer
                        let updateData = DataType.properties(["newcustomprop": .string("newcustomval")])
                        expect { try db.updateEvent(withId: customer.managedObjectID, withData: updateData) }
                            .to(throwError(DatabaseManagerError.wrongObjectType))
                    })
                })
            })

            describe("when accessed from a background thread", {
                let customerData: [DataType] = [
                    .customerIds(["registered": "myemail"]),
                    .properties(["customprop": .string("customval")]),
                    .pushNotificationToken(token: "pushtoken", authorized: true)
                ]

                let eventData: [DataType] = [
                    .properties(["customprop": .string("customval")]),
                    .eventType("myevent"),
                    .pushNotificationToken(token: "tokenthatisgoingtobeignored", authorized: true)
                ]

                // Create on main queue
                db = try! DatabaseManager(persistentStoreDescriptions: [inMemoryDescription])

                it("should fetch customer", closure: {
                    waitUntil(timeout: .seconds(5)) { done in
                        DispatchQueue.global(qos: .background).async {
                            expect(Thread.isMainThread).to(beFalse())
                            expect(db.currentCustomer).toNot(beNil())
                            done()
                        }
                    }
                })

                it("should identify, fetch and delete a track customer event", closure: {
                    var objects: [TrackCustomerProxy] = []
                    var expectedTimestamp: Double = 1

                    waitUntil(timeout: .seconds(3)) { done in
                        DispatchQueue.global(qos: .background).async {
                            expect(Thread.isMainThread).to(beFalse())
                            expectedTimestamp = Date().timeIntervalSince1970
                            expect {
                                try db.identifyCustomer(with: customerData, into: input.exponeaIntegrationType)
                            }.toNot(raiseException())
                            done()
                        }
                    }

                    waitUntil(timeout: .seconds(3)) { done in
                        DispatchQueue.global(qos: .default).async {
                            expect(Thread.isMainThread).to(beFalse())
                            expect { objects = try db.fetchTrackCustomer() }.toNot(raiseException())
                            expect(objects.count).to(equal(1))
                            done()
                        }
                    }

                    let object = objects[0]
                    expect(db.currentCustomer.ids["registered"]).to(equal("myemail"))
                    expect(object.integrationId).to(equal("mytoken"))
                    let props = object.dataTypes.properties
                    expect(props.count).to(equal(1))

                    expect(props["customprop"] as? String).to(equal("customval"))
                    expect(props["push_notification_token"] as? String).to(beNil())

                    expect(object.timestamp).to(beCloseTo(expectedTimestamp, within: 0.5))

                    waitUntil(timeout: .seconds(5)) { done in
                        DispatchQueue.global(qos: .background).async {
                            expect(Thread.isMainThread).to(beFalse())
                            expect { try db.delete(object.databaseObjectProxy) }.toNot(raiseException())
                            done()
                        }
                    }
                    expect { objects = try db.fetchTrackCustomer() }.toNot(raiseException())
                    expect(objects).to(beEmpty())
                })

                it("should track, fetch and delete an event", closure: {
                    var objects: [TrackEventProxy] = []
                    var expectedTimestamp: Double = 1

                    waitUntil(timeout: .seconds(5)) { done in
                        DispatchQueue.global(qos: .background).async {
                            expect(Thread.isMainThread).to(beFalse())
                            expectedTimestamp =  Date().timeIntervalSince1970
                            expect { try db.trackEvent(with: eventData, into: input.exponeaIntegrationType) }.toNot(raiseException())
                            done()
                        }
                    }
                    waitUntil(timeout: .seconds(5)) { done in
                        DispatchQueue.global(qos: .background).async {
                            expect(Thread.isMainThread).to(beFalse())
                            expect { objects = try db.fetchTrackEvent() }.toNot(raiseException())
                            expect(objects.count).to(equal(1))
                            done()
                        }
                    }

                    let object = objects[0]

                    waitUntil(action: { (done) in
                        DispatchQueue.global(qos: .background).async {
                            expect(Thread.isMainThread).to(beFalse())
                            expect(object.integrationId).to(equal("mytoken"))
                            done()
                        }
                    })

                    expect(object.dataTypes.properties["customprop"] as? String).to(equal("customval"))

                    expect(object.eventType).to(equal("myevent"))

                    expect(object.timestamp).to(beCloseTo(expectedTimestamp, within: 1.0))

                    waitUntil(action: { (done) in
                        DispatchQueue.global(qos: .background).async {
                            expect(Thread.isMainThread).to(beFalse())
                            expect { try db.delete(object.databaseObjectProxy) }.toNot(raiseException())
                            done()
                        }
                    })

                    expect { objects = try db.fetchTrackEvent() }.toNot(raiseException())
                    expect(objects).to(beEmpty())
                })
            })

            describe("when stressed", {
                let customerData: [DataType] = [
                    .customerIds(["registered": "myemail"]),
                    .properties(["customprop": .string("customval")])
                ]

                let eventData: [DataType] = [
                    .properties(["customprop": .string("customval")]),
                    .eventType("myevent")
                ]

                it("should not crash when tracking event", closure: {
                    db = try! DatabaseManager(persistentStoreDescriptions: [inMemoryDescription])
                    expect {
                        for _ in 0..<1000 {
                            try db.trackEvent(with: eventData, into: input.exponeaIntegrationType)
                        }
                    }.toNot(raiseException())

                    var objects: [TrackEventProxy] = []
                    expect { objects = try db.fetchTrackEvent() }.toNot(raiseException())
                    expect(objects.count).to(equal(1000))
                })

                it("should not crash when tracking customer", closure: {
                    db = try! DatabaseManager(persistentStoreDescriptions: [inMemoryDescription])
                    expect {
                        for _ in 0..<1000 {
                            try db.identifyCustomer(with: customerData, into: input.exponeaIntegrationType)
                        }
                        }.toNot(raiseException())

                    var objects: [TrackCustomerProxy] = []
                    expect { objects = try db.fetchTrackCustomer() }.toNot(raiseException())
                    expect(objects.count).to(equal(1000))
                })

                it("should not crash when tracking event from multiple threads") {
                    db = try! DatabaseManager(persistentStoreDescriptions: [inMemoryDescription])
                    var objects: [TrackEventProxy] = []

                    waitUntil(timeout: .seconds(15), action: { (allDone) in
                        var doneCount = 0
                        func done() {
                            doneCount += 1
                            if doneCount == 100 {
                                allDone()
                            }
                        }

                        for _ in 0..<100 {
                            DispatchQueue.global(qos: .background).async {
                                expect {
                                    try db.trackEvent(with: eventData, into: input.exponeaIntegrationType)
                                }.toNot(raiseException())
                                done()
                            }
                        }
                    })

                    expect { objects = try db.fetchTrackEvent() }.toNot(raiseException())
                    expect(objects.count).to(equal(100))
                }
            })
        }
    }
}
