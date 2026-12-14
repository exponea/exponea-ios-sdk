//
//  InAppMessagesCache.swift
//  ExponeaSDK
//
//  Created by Panaxeo on 29/11/2019.
//  Copyright © 2019 Exponea. All rights reserved.
//

import UIKit

final class InAppMessagesCache: InAppMessagesCacheType {
    static let inAppMessagesFolder = "exponeasdk_in_app_messages"
    static let inAppMessagesFileName = "in-app-messages.json"
    /// Older SDK versions read only `inAppMessagesFileName` and would treat payload-less catalog entries as control group.
    static let inAppMessagesCatalogFileName = "in-app-messages-catalog.json"
    private static let imageResourceType = "image"
    // we should use our own instance of filemanager, host app can implement delegate on default one
    private let fileManager: FileManager = FileManager()

    private func getCacheDirectoryURL() -> URL? {
        guard let documentsDir = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = documentsDir.appendingPathComponent(InAppMessagesCache.inAppMessagesFolder, isDirectory: true)
        if !fileManager.fileExists(atPath: dir.path) {
            do {
                try fileManager.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
            } catch {
                return nil
            }
        }
        return dir
    }

    func saveInAppMessages(inAppMessages: [InAppMessage]) {
        guard !IntegrationManager.shared.isStopped else {
            Exponea.logger.log(
                .error,
                message: "In-app UI is unavailable, SDK is stopping"
            )
            return
        }
        guard let jsonData = try? JSONEncoder().encode(inAppMessages),
            let jsonString = String(data: jsonData, encoding: .utf8),
            let directory = getCacheDirectoryURL() else {
                Exponea.logger.log(.warning, message: "Unable to serialize in-app messages data.")
                return
        }
        let isCatalog = !inAppMessages.isEmpty && inAppMessages.allSatisfy(\.isCatalogEntry)
        let fileName = isCatalog ? Self.inAppMessagesCatalogFileName : Self.inAppMessagesFileName
        let otherFileName = isCatalog ? Self.inAppMessagesFileName : Self.inAppMessagesCatalogFileName
        do {
            try jsonString.write(
                to: directory.appendingPathComponent(fileName),
                atomically: true,
                encoding: .utf8
            )
            try? fileManager.removeItem(at: directory.appendingPathComponent(otherFileName))
        } catch {
            Exponea.logger.log(.warning, message: "Saving in-app messages to file failed.")
        }
    }

    func deleteAllMessages() {
        guard let directory = getCacheDirectoryURL() else {
                Exponea.logger.log(.warning, message: "Unable to serialize in-app messages data.")
                return
        }
        try? fileManager.removeItem(at: directory.appendingPathComponent(Self.inAppMessagesFileName))
        try? fileManager.removeItem(at: directory.appendingPathComponent(Self.inAppMessagesCatalogFileName))
    }

    /// The file written last. Saving one file removes the other, but an older SDK after a downgrade writes
    /// only the full file and leaves the catalog behind.
    private func messagesFileURL() -> (url: URL, isCatalog: Bool)? {
        guard let directory = getCacheDirectoryURL() else { return nil }
        let catalog = directory.appendingPathComponent(Self.inAppMessagesCatalogFileName)
        let full = directory.appendingPathComponent(Self.inAppMessagesFileName)
        guard let catalogDate = modificationDate(of: catalog) else { return (full, false) }
        if let fullDate = modificationDate(of: full), fullDate > catalogDate {
            return (full, false)
        }
        return (catalog, true)
    }

    private func modificationDate(of url: URL) -> Date? {
        (try? fileManager.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    func getInAppMessages() -> [InAppMessage] {
        guard let file = messagesFileURL(),
              let data = try? Data(contentsOf: file.url),
              var messages = try? JSONDecoder().decode([InAppMessage].self, from: data) else {
            return []
        }
        if file.isCatalog {
            for index in messages.indices {
                messages[index].isCatalogEntry = true
            }
        }
        return messages
    }

    func getInAppMessagesTimestamp() -> TimeInterval {
        guard let file = messagesFileURL(), let date = modificationDate(of: file.url) else {
            return 0
        }
        return date.timeIntervalSince1970
    }

    func deleteImages(except: [String]) {
        let exceptFileNames = except.map {
            FileUtils.getFileName(fileUrl: $0, resourceType: Self.imageResourceType)
        }
        guard let directory = getCacheDirectoryURL() else {
            return
        }
        let fileURLs = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: []
        )
        fileURLs?.forEach { url in
            let fileName = url.lastPathComponent
            if  fileName != InAppMessagesCache.inAppMessagesFileName && !exceptFileNames.contains(fileName) {
                try? fileManager.removeItem(at: url)
            }
        }
    }

    func deleteImage(at imageUrl: String) {
        guard let directory = getCacheDirectoryURL() else {
            return
        }
        try? fileManager.removeItem(
            at: directory.appendingPathComponent(
                FileUtils.getFileName(fileUrl: imageUrl, resourceType: Self.imageResourceType)
            )
        )
    }

    func hasImageData(at imageUrl: String) -> Bool {
        guard let directory = getCacheDirectoryURL() else {
            Exponea.logger.log(.warning, message: "Unable to get in-app message image cache directory")
            return false
        }
        let fileUrl = directory.appendingPathComponent(
            FileUtils.getFileName(fileUrl: imageUrl, resourceType: Self.imageResourceType)
        )
        let exists = fileManager.fileExists(atPath: fileUrl.path)
        if !exists {
            Exponea.logger.log(.verbose, message: "In-app message image \(imageUrl) not found in cache.")
        }
        return exists
    }

    func saveImageData(at imageUrl: String, data: Data) {
        guard let directory = getCacheDirectoryURL() else {
            return
        }
        let fileUrl = directory.appendingPathComponent(
            FileUtils.getFileName(fileUrl: imageUrl, resourceType: Self.imageResourceType)
        )
        do {
            try data.write(to: fileUrl, options: .atomic)
        } catch {
            Exponea.logger.log(.error, message: "In-app message image \(imageUrl) failed to be stored: \(error)")
        }
    }

    func getImageData(at imageUrl: String) -> Data? {
        guard let directory = getCacheDirectoryURL() else {
            return nil
        }
        let fileUrl = directory.appendingPathComponent(
            FileUtils.getFileName(fileUrl: imageUrl, resourceType: Self.imageResourceType)
        )
        return try? Data(contentsOf: fileUrl)
    }

    func clear() {
        deleteImages(except: [])
        deleteAllMessages()
    }
}
