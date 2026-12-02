//
//  DatabaseManager+Clear.swift
//  ExponeaSDKTests
//
//  Created by Panaxeo on 15/04/2020.
//  Copyright © 2020 Exponea. All rights reserved.
//
import CoreData

@testable import ExponeaSDK

extension DatabaseManager {
    /// Deletes every stored object but keeps the SQLite store itself.
    ///
    /// The store is not destroyed: SDK instances created by earlier tests may still have it open, and they
    /// would keep reading events and customers that no longer exist. Deleting the rows through Core Data
    /// keeps the store valid and applies the delete rules. Other `DatabaseManager` instances are not
    /// notified; they see the deletions the next time they fetch. Stores of any type are cleared, in-memory
    /// ones included.
    ///
    /// - Parameter beforeSave: Runs once, after the rows are marked for deletion and before they are first
    ///   saved, for tests that change rows from another manager in that window.
    public func clear(beforeSave: (() -> Void)? = nil) throws {
        let maxAttempts = 3
        // Every entity in the model, so an entity added later is cleared too. The order does not matter:
        // Core Data applies the delete rules when the context is saved.
        let entityNames = persistentContainer.managedObjectModel.entities
            .filter { !$0.isAbstract }
            .compactMap(\.name)
        let context = persistentContainer.newBackgroundContext()
        var clearError: Error?
        context.performAndWait {
            for attempt in 1...maxAttempts {
                do {
                    for entityName in entityNames {
                        let request = NSFetchRequest<NSManagedObject>(entityName: entityName)
                        request.includesPropertyValues = false
                        try context.fetch(request).forEach(context.delete)
                    }
                    if attempt == 1 {
                        beforeSave?()
                    }
                    if context.hasChanges {
                        try context.save()
                    }
                    clearError = nil
                    return
                } catch {
                    // A leftover SDK instance can change or insert a row between the fetch and the save, for
                    // example track an event for a customer that is being deleted. The save then fails on the
                    // conflict, or because the event would lose its required customer, and nothing is deleted.
                    // The next attempt fetches the current rows, so `try!` callers do not crash.
                    clearError = error
                    context.reset()
                }
            }
        }

        if let clearError = clearError {
            Exponea.logger.log(.error, message: "Clearing the test database failed: \(clearError.localizedDescription)")
            throw clearError
        }
    }
}
