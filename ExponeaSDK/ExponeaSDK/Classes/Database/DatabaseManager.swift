//
//  DatabaseManager.swift
//  ExponeaSDK
//
//  Created by Ricardo Tokashiki on 03/04/2018.
//  Copyright © 2018 Exponea. All rights reserved.
//

import Foundation
import CoreData

#if canImport(ExponeaSDKShared)
import ExponeaSDKShared
#endif

/// The Database Manager class is responsible for persist the data using CoreData Framework.
/// Persisted data will be used to interact with the Exponea API.
class DatabaseManager {
    internal let persistentContainer: NSPersistentContainer
    private static let databaseName = "DatabaseModel"

    private lazy var context: NSManagedObjectContext = {
        let backgroundContext = persistentContainer.newBackgroundContext()
        backgroundContext.automaticallyMergesChangesFromParent = true
        backgroundContext.mergePolicy = NSMergeByPropertyStoreTrumpMergePolicy
        return backgroundContext
    }()

    internal init(persistentStoreDescriptions: [NSPersistentStoreDescription]? = nil) throws {
        guard !IntegrationManager.shared.isStopped else {
            Exponea.logger.log(.error, message: "Init database, SDK is stopped")
            throw DatabaseManagerError.unableToCreatePersistentContainer
        }
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle(for: DatabaseManager.self)
        #endif

        guard let container = NSPersistentContainer(name: Self.databaseName, bundle: bundle) else {
            throw DatabaseManagerError.unableToCreatePersistentContainer
        }
        var loadError: Error?

        // Set descriptions if needed
        if let descriptions = persistentStoreDescriptions {
            container.persistentStoreDescriptions = descriptions
        }

        container.loadPersistentStores(completionHandler: { loadError = $1 })

        // Throw an error if we failed at loading a persistent store
        if let error = loadError {
            Exponea.logger.log(.error, message: "Unresolved error \(error.localizedDescription).")
            throw DatabaseManagerError.unableToLoadPeristentStore(error.localizedDescription)
        }

        // Set the container
        persistentContainer = container

        // Initialise customer
        _ = currentCustomer
        Exponea.logger.log(.verbose, message: "Database initialised with customer:\n\(currentCustomer)")
    }
}

extension DatabaseManager {
    /**
     We'll wrap context saving to catch common errors and handle them in one place.
     In case of a full disk, there is nothing we can do, so just log error.
     */
    private func saveContext(_ context: NSManagedObjectContext) throws {
        guard context.hasChanges else { return }
        do {
            try context.save()
        } catch let diskError as NSError // SQLITE code 13 means full disk http://www.sqlite.org/c3ref/c_abort.html
                where diskError.domain == NSSQLiteErrorDomain && diskError.code == 13 {
            let error = DatabaseManagerError.notEnoughDiskSpace(diskError.localizedDescription)
            Exponea.logger.log(.error, message: error.localizedDescription)
        }
    }

    public var currentCustomer: CustomerThreadSafe {
        return context.performAndWaitSafely {
            return CustomerThreadSafe(currentCustomerManagedObject)
        }
    }

    private var currentCustomerManagedObject: Customer {
        return context.performAndWaitSafely {
            do {
                let customers: [Customer] = try context.fetch(Customer.fetchRequest())
                // If we have customer return it, otherwise create a new one
                if let currentCustomer = customers.first {
                    // if older customers don't have any events assigned to them, delete them
                    for (index, customer) in customers.enumerated() {
                        if index == 0 { continue }
                        if customer.trackCustomer?.count == 0 && customer.trackEvent?.count == 0 {
                            try? delete(customer.objectID)
                        }
                    }
                    return currentCustomer
                }
            } catch {
                Exponea.logger.log(.warning, message: "No customer found saved in database, will create. \(error)")
            }
            return makeNewCustomerInternal()
        }
    }

    private func makeNewCustomerInternal() -> Customer {
        return context.performAndWaitSafely {
            let customer = Customer(uuid: UUID(), context: context)
            context.insert(customer)

            do {
                try saveContext(context)
                Exponea.logger.log(.verbose, message: "New customer created with UUID: \(customer.uuid)")
            } catch let saveError as NSError {
                let error = DatabaseManagerError.saveCustomerFailed(saveError.localizedDescription)
                Exponea.logger.log(.error, message: error.localizedDescription)
            } catch {
                Exponea.logger.log(.error, message: error.localizedDescription)
            }

            return customer
        }
    }

    func makeNewCustomer() {
        _ = makeNewCustomerInternal()
    }

    /// Just list all customers in db. Mainly for debugging and testing
    var customers: [CustomerThreadSafe] {
        return context.performAndWaitSafely {
            do {
                let customers: [Customer] = try context.fetch(Customer.fetchRequest())
                return customers.map { CustomerThreadSafe($0) }
            } catch {
                Exponea.logger.log(.warning, message: "Error while fetching all customers. \(error)")
                return []
            }
        }
    }

    private func fetchCurrentCustomerAndUpdate(with ids: [String: String]) -> Customer {
        return context.performAndWaitSafely {
            let customer = self.currentCustomerManagedObject

            // Add the ids to the customer entity
            for id in ids {
                // Check if we have existing
                if let item = customer.customIds?.first(where: { (existing) -> Bool in
                    guard let existing = existing as? KeyValueItem else { return false }
                    return existing.key == id.key
                }) as? KeyValueItem {
                    // Update value, since it has changed
                    item.value = NSString(string: id.value)
                    Exponea.logger.log(.verbose, message: """
                        Updating value of existing customerId (\(id.key)) with value: \(id.value).
                        """)
                } else {
                    // Create item and insert it
                    let item = KeyValueItem(context: context)
                    item.key = id.key
                    item.value = NSString(string: id.value)
                    context.insert(item)
                    customer.addToCustomIds(item)

                    Exponea.logger.log(.verbose, message: """
                        Creating new customerId (\(id.key)) with value: \(id.value).
                        """)
                }
            }

            do {
                // We don't know if anything changed
                if context.hasChanges {
                    try saveContext(context)
                }
            } catch {
                let error = DatabaseManagerError.saveCustomerFailed(error.localizedDescription)
                Exponea.logger.log(.error, message: error.localizedDescription)
            }

            return customer
        }
    }

    private func fetchCurrentCustomerAndUpdate(pushToken: String?) -> Customer {
        return context.performAndWaitSafely {
            let customer = self.currentCustomerManagedObject

            // Update push token and last token track date
            customer.pushToken = pushToken
            customer.lastTokenTrackDate = .init()

            do {
                // We don't know if anything changed
                if context.hasChanges {
                    try saveContext(context)
                }
            } catch {
                let error = DatabaseManagerError.saveCustomerFailed(error.localizedDescription)
                Exponea.logger.log(.error, message: error.localizedDescription)
            }

            return customer
        }
    }
}

extension DatabaseManager: DatabaseManagerType {
    func removeAllEvents() {
        if Exponea.isBeingTested {
            context.performAndWait { [weak self] in
                guard let self else { return }
                let trackEvents: [TrackEvent] = try! context.fetch(TrackEvent.fetchRequest())
                trackEvents.forEach { event in
                    self.context.delete(event)
                }
                try? self.context.save()
            }
        } else {
            context.performAndWait { [weak self] in
                guard let self else { return }
                do {
                    let events: [TrackEvent] = try context.fetch(TrackEvent.fetchRequest())
                    try events.forEach { item in
                        try self.delete(item.objectID)
                    }
                    let trackCustomers: [TrackCustomer] = try context.fetch(TrackCustomer.fetchRequest())
                    try trackCustomers.forEach { item in
                        try self.delete(item.objectID)
                    }
                    let customers: [Customer] = try context.fetch(Customer.fetchRequest())
                    try customers.forEach { item in
                        try self.delete(item.objectID)
                    }
                    let keyValueItems: [KeyValueItem] = try context.fetch(KeyValueItem.fetchRequest())
                    try keyValueItems.forEach { item in
                        try self.delete(item.objectID)
                    }
                    let fetchRequest: NSFetchRequest<NSFetchRequestResult> = NSFetchRequest(entityName: "Customer")
                    let deleteRequest = NSBatchDeleteRequest(fetchRequest: fetchRequest)
                    try self.context.execute(deleteRequest)
                    try self.context.save()
                } catch let error as NSError {
                    Exponea.logger.log(.error, message: "removeAllEvents failed: \(error)")
                    // Persist any deletions we did complete so the store is not left with stale event data (e.g. old device_id).
                    if context.hasChanges {
                        try? self.context.save()
                    }
                }
            }
        }
    }

    private func removeCustomer() {
        context.performAndWait { [weak self] in
            guard let self else { return }
            let currentCustomer = self.currentCustomerManagedObject
            self.context.delete(currentCustomer)
            try? self.context.save()
        }
    }

    func updateEvent(withId id: NSManagedObjectID, withData data: DataType) throws {
        guard !IntegrationManager.shared.isStopped else {
            Exponea.logger.log(.error, message: "Event \(data) has not been tracked, SDK is stopping")
            return
        }
        try context.performAndWaitSafely {
            guard let object = try? context.existingObject(with: id) else {
                throw DatabaseManagerError.objectDoesNotExist
            }
            guard let event = object as? TrackEvent else {
                throw DatabaseManagerError.wrongObjectType
            }
            switch data {
            case .eventType(let eventType):
                event.eventType = eventType
            case .timestamp(let time):
                event.timestamp = time ?? event.timestamp
            case .properties(let properties):
                processProperties(properties, into: event)
            default:
                return
            }
            Exponea.logger.log(.verbose, message: "going to modify event with id \(event.objectID)")
            try saveContext(context)
        }
    }

    /// Add any type of event into coredata.
    ///
    /// - Parameter data: See `DataType` for more information. Types specified below are required at minimum.
    ///     - `customerId`
    ///     - `properties`
    ///     - `timestamp`
    ///     - `eventType`
    func trackEvent(with data: [DataType], into project: any ExponeaIntegrationType) throws {
        guard !IntegrationManager.shared.isStopped else {
            data.forEach { type in
                Exponea.logger.log(.error, message: "Event \(data) has not been tracked, SDK is stopping")
            }
            return
        }
        try context.performAndWaitSafely {
            let trackEvent = TrackEvent(context: context)
            if data.customerIds.isEmpty {
                Exponea.logger.log(.error, message: "Event track with no customer IDs occured, fallback to current")
            }
            if let customerId = data.customerIds["cookie"],
               let customerUuid = UUID(uuidString: customerId),
               let customer = try context.fetch(Customer.fetchRequest(uuid: customerUuid)).first {
                trackEvent.customer = customer
            } else {
                trackEvent.customer = currentCustomerManagedObject
            }
            // Always specify a timestamp
            if trackEvent.eventType == Constants.EventTypes.pushOpen
                || trackEvent.eventType == Constants.EventTypes.pushDelivered {
                trackEvent.timestamp = data.latestTimestamp ?? Date().timeIntervalSince1970
            } else {
                trackEvent.timestamp = Date().timeIntervalSince1970
            }
            
            trackEvent.baseUrl = project.baseUrl
            trackEvent.integrationType = project.type.rawValue
            trackEvent.authorizationString = persistedAuthorization(for: project)
            trackEvent.integrationId = project.integrationId
            
            for type in data {
                switch type {
                case .eventType(let event):
                    trackEvent.eventType = event

                case .timestamp(let time):
                    trackEvent.timestamp = time ?? trackEvent.timestamp

                case .properties(let properties):
                    // Add the event properties to the events entity
                    processProperties(properties, into: trackEvent)
                case .pushNotificationToken(token: let token, authorized: let authorized):
                    processProperties(
                        [
                            "push_notification_token": .string(token ?? ""),
                            "valid": .bool(authorized)
                        ],
                        into: trackEvent)
                default:
                    break
                }
            }

            Exponea.logger.log(
                .verbose,
                message: "Adding track event \(trackEvent.eventType ?? "nil") to database: \(trackEvent.objectID)"
            )

            // Save the customer properties into CoreData
            try saveContext(context)
        }
    }

    /// Authorization to store with a queued row, so the flush uses the target project's authorization
    /// instead of the current main project's, which may differ after anonymize or for mapped projects.
    /// Projects store an empty string for `.none`, which keeps the flush from substituting another
    /// project's authorization. Streams store nil, as their auth is resolved when the request is built.
    private func persistedAuthorization(for project: any ExponeaIntegrationType) -> String? {
        guard let exponeaProject = project as? ExponeaProject else { return nil }
        return exponeaProject.authorization.encode() ?? ""
    }

    /// Add customer properties into the database.
    ///
    /// - Parameter data: See `DataType` for more information. Types specified below are required at minimum.
    ///     - `customerId`
    ///     - `properties`
    ///     - `timestamp`
    /// - Throws: <#throws value description#>
    func identifyCustomer(with data: [DataType], into project: any ExponeaIntegrationType) throws {
        try context.performAndWaitSafely {
            loadTrackingCustomer(context: context, with: data, into: project)
            // Save the customer properties into CoreData
            try saveContext(context)
        }
    }

    /// To be called from a bg thread, otherwise the thread will be blocked
    /// - Parameter context: a background context
    private func loadTrackingCustomer(context: NSManagedObjectContext, with data: [DataType], into project: any ExponeaIntegrationType) {
        let trackCustomer = TrackCustomer(context: context)
        trackCustomer.customer = currentCustomerManagedObject

        // Always specify a timestamp
        trackCustomer.timestamp = Date().timeIntervalSince1970
        trackCustomer.baseUrl = project.baseUrl
        trackCustomer.integrationId = project.integrationId
        trackCustomer.integrationType = project.type.rawValue
        trackCustomer.authorizationString = persistedAuthorization(for: project)

        if data.customerIds.isEmpty {
            Exponea.logger.log(.error, message: "IdentifyCustomer event with no customer IDs occured, fallback to current")
        }

        for type in data {
            switch type {
            case .customerIds(let ids):
                trackCustomer.customer = fetchCurrentCustomerAndUpdate(with: ids)

            case .timestamp(let time):
                trackCustomer.timestamp = time ?? trackCustomer.timestamp

            case .properties(let properties):
                // Add the customer properties to the customer entity
                processProperties(properties, into: trackCustomer)

            case .pushNotificationToken(let token, let authorized):
                let tokenItem = KeyValueItem(context: context)
                tokenItem.key = "push_notification_token"
                tokenItem.value = (token ?? "") as NSString
                trackCustomer.addToProperties(tokenItem)

                let authorizatedItem = KeyValueItem(context: context)
                authorizatedItem.key = "valid"
                authorizatedItem.value = authorized as NSObject
                trackCustomer.addToProperties(authorizatedItem)

                // Update push token on customer
                trackCustomer.customer = fetchCurrentCustomerAndUpdate(pushToken: token)

            default:
                break
            }
        }
    }

    /// <#Description#>
    ///
    /// - Parameters:
    ///   - properties: <#properties description#>
    ///   - object: <#object description#>
    func processProperties(
        _ properties: [String: JSONValue],
        into object: HasKeyValueProperties
    ) {
        for property in properties {
            let existingProperties = object.properties as? Set<KeyValueItem>
            if let existingProperty: KeyValueItem = existingProperties?.first(where: { $0.key == property.key }) {
                existingProperty.value = property.value.objectValue
            } else {
                let item = KeyValueItem(context: context)
                item.key = property.key
                item.value = property.value.objectValue
                object.addToProperties(item)
            }
        }
    }

    /// Fetch all Tracking Customers from CoreData
    ///
    /// - Returns: An array of tracking customer updates, if any are stored in the database.
    func fetchTrackCustomer() throws -> [TrackCustomerProxy] {
        return try context.performAndWaitSafely {
            let trackCustomerEvents: [TrackCustomer] = try context.fetch(TrackCustomer.fetchRequest())
            return trackCustomerEvents.map { TrackCustomerProxy($0) }
        }
    }
    
    func fetchCustomer(_ uuid: UUID) throws -> Customer? {
        return try context.performAndWaitSafely {
            return try context.fetch(Customer.fetchRequest(uuid: uuid)).first
        }
    }

    func countTrackCustomer() throws -> Int {
        return try context.performAndWaitSafely {
            try context.count(for: TrackCustomer.fetchRequest())
        }
    }

    /// Fetch all Tracking Events from CoreData
    ///
    /// - Returns: An array of tracking events, if any are stored in the database.
    func fetchTrackEvent() throws -> [TrackEventProxy] {
        return try context.performAndWaitSafely {
            let trackEvents: [TrackEvent] = try context.fetch(TrackEvent.fetchRequest())
            return trackEvents.map { TrackEventProxy($0) }
        }
    }

    func countTrackEvent() throws -> Int {
        return try context.performAndWaitSafely {
            try context.count(for: TrackEvent.fetchRequest())
        }
    }

    func addRetry(_ databaseObjectProxy: DatabaseObjectProxy) throws {
        try context.performAndWaitSafely {
            guard let object = try? context.existingObject(with: databaseObjectProxy.objectID) else {
                throw DatabaseManagerError.objectDoesNotExist
            }
            guard var databaseObject: DatabaseObject = object as? DatabaseObject else {
                throw DatabaseManagerError.objectDoesNotExist
            }
            databaseObject.retries = NSNumber(value: databaseObjectProxy.retries + 1)
            try saveContext(context)
        }
    }

    func delete(_ databaseObjectProxy: DatabaseObjectProxy) throws {
        try delete(databaseObjectProxy.objectID)
    }

    private func delete(_ objectID: NSManagedObjectID) throws {
        try context.performAndWaitSafely {
            guard let object = try? context.existingObject(with: objectID) else {
                return
            }
            context.delete(object)
            try saveContext(context)
        }
    }
}
