//
//  InAppMessagesCacheSpec.swift
//  ExponeaSDKTests
//
//  Created by Panaxeo on 05/12/2019.
//  Copyright © 2019 Exponea. All rights reserved.
//
import Foundation
import Quick
import Nimble

@testable import ExponeaSDK

class InAppMessagesCacheSpec: QuickSpec {
    override func spec() {
        beforeEach {
            IntegrationManager.shared.isStopped = false
            let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            try? FileManager.default.removeItem(
                at: cachesDir!.appendingPathComponent(InAppMessagesCache.inAppMessagesFolder, isDirectory: true)
            )
        }

        describe("in-app message definition") {
            it("should get empty in-app messages on cold start") {
                expect(InAppMessagesCache().getInAppMessages()).to(beEmpty())
            }

            it("should save empty in-app messages") {
                let cache = InAppMessagesCache()
                cache.saveInAppMessages(inAppMessages: [])
                expect(cache.getInAppMessages()).to(beEmpty())
            }

            it("should save in-app messages") {
                let cache = InAppMessagesCache()
                let messages = [
                    SampleInAppMessage.getSampleInAppMessage(id: "first-mock-id"),
                    SampleInAppMessage.getSampleInAppMessage(id: "second-mock-id"),
                    SampleInAppMessage.getSampleInAppMessage(id: "third-mock-id")
                ]
                cache.saveInAppMessages(inAppMessages: messages)
                expect(cache.getInAppMessages()).to(equal(messages))
            }

            it("should keep in-app messages between instances") {
                InAppMessagesCache().saveInAppMessages(inAppMessages: [SampleInAppMessage.getSampleInAppMessage()])
                expect(InAppMessagesCache().getInAppMessages()).to(equal([SampleInAppMessage.getSampleInAppMessage()]))
            }
        }

        describe("catalog entries") {
            func catalogEntry(id: String) -> InAppMessage {
                var entry = SampleInAppMessage.getSampleInAppMessage(id: id)
                entry.isCatalogEntry = true
                return entry
            }

            func fileExists(_ name: String) -> Bool {
                let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
                let file = caches
                    .appendingPathComponent(InAppMessagesCache.inAppMessagesFolder, isDirectory: true)
                    .appendingPathComponent(name)
                return FileManager.default.fileExists(atPath: file.path)
            }

            it("should keep the catalog out of the file older SDK versions read") {
                let cache = InAppMessagesCache()
                cache.saveInAppMessages(inAppMessages: [SampleInAppMessage.getSampleInAppMessage(id: "full")])
                cache.saveInAppMessages(inAppMessages: [catalogEntry(id: "m1")])

                expect(fileExists(InAppMessagesCache.inAppMessagesCatalogFileName)).to(beTrue())
                expect(fileExists(InAppMessagesCache.inAppMessagesFileName)).to(beFalse())
                let loaded = InAppMessagesCache().getInAppMessages()
                expect(loaded.map(\.id)).to(equal(["m1"]))
                expect(loaded.first?.isCatalogEntry).to(beTrue())
                expect(cache.getInAppMessagesTimestamp()).to(beGreaterThan(0))
            }

            it("should read the full messages an older SDK wrote after the catalog") {
                let cache = InAppMessagesCache()
                cache.saveInAppMessages(inAppMessages: [catalogEntry(id: "m1")])
                let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
                let folder = caches.appendingPathComponent(InAppMessagesCache.inAppMessagesFolder, isDirectory: true)
                let catalogFile = folder.appendingPathComponent(InAppMessagesCache.inAppMessagesCatalogFileName)
                try FileManager.default.setAttributes(
                    [.modificationDate: Date().addingTimeInterval(-60)],
                    ofItemAtPath: catalogFile.path
                )
                // An older SDK writes only the full file.
                let full = try JSONEncoder().encode([SampleInAppMessage.getSampleInAppMessage(id: "full")])
                try full.write(to: folder.appendingPathComponent(InAppMessagesCache.inAppMessagesFileName))

                let loaded = cache.getInAppMessages()
                expect(loaded.map(\.id)).to(equal(["full"]))
                expect(loaded.first?.isCatalogEntry).to(beFalse())
            }

            it("should drop the catalog when full messages are saved") {
                let cache = InAppMessagesCache()
                cache.saveInAppMessages(inAppMessages: [catalogEntry(id: "m1")])
                cache.saveInAppMessages(inAppMessages: [SampleInAppMessage.getSampleInAppMessage(id: "full")])

                expect(fileExists(InAppMessagesCache.inAppMessagesCatalogFileName)).to(beFalse())
                let loaded = cache.getInAppMessages()
                expect(loaded.map(\.id)).to(equal(["full"]))
                expect(loaded.first?.isCatalogEntry).to(beFalse())
            }
        }

        describe("in-app message images") {
            it("should get nil image for non-cached image") {
                let cache = InAppMessagesCache()
                expect(cache.getImageData(at: "http://domain.com/image.jpg")).to(beNil())
                expect(cache.hasImageData(at: "http://domain.com/image.jpg")).to(beFalse())
            }

            it("should save image") {
                let cache = InAppMessagesCache()
                cache.saveImageData(at: "http://domain.com/image.jpg", data: "data".data(using: .utf8)!)
                expect(cache.getImageData(at: "http://domain.com/image.jpg"))
                    .to(equal("data".data(using: .utf8)))
                expect(cache.hasImageData(at: "http://domain.com/image.jpg")).to(beTrue())
            }

            it("should save image with long url") {
                let cache = InAppMessagesCache()
                let imageUrl = "https://d15k2d11r6t6rl.cloudfront.net/public/users/Integrators/ae52a6e2-ca6a-4d8e-8944-532f952aae85/89b9944a-bad2-11ea-b5db-72089e4e0fc1/Cawila%20A-Champs%20Kamgane%202024/nl-teaser-a-champs-kampagne-800x800.jpg"
                cache.saveImageData(at: imageUrl, data: "data".data(using: .utf8)!)
                expect(cache.getImageData(at: imageUrl))
                    .to(equal("data".data(using: .utf8)))
                expect(cache.hasImageData(at: imageUrl)).to(beTrue())
            }

            it("should delete images") {
                let cache = InAppMessagesCache()
                cache.saveImageData(at: "http://domain.com/image1.jpg", data: "data1".data(using: .utf8)!)
                cache.saveImageData(at: "http://domain.com/image2.jpg", data: "data2".data(using: .utf8)!)
                cache.saveImageData(at: "http://domain.com/image3.jpg", data: "data3".data(using: .utf8)!)
                cache.saveImageData(at: "http://domain.com/image4.jpg", data: "data4".data(using: .utf8)!)
                cache.deleteImages(except: ["http://domain.com/image3.jpg"])
                expect(cache.getImageData(at: "http://domain.com/image1.jpg")).to(beNil())
                expect(cache.getImageData(at: "http://domain.com/image2.jpg")).to(beNil())
                expect(cache.getImageData(at: "http://domain.com/image3.jpg"))
                    .to(equal("data3".data(using: .utf8)))
                expect(cache.getImageData(at: "http://domain.com/image4.jpg")).to(beNil())
            }
        }

        it("should clear data") {
            let cache = InAppMessagesCache()
            cache.saveInAppMessages(inAppMessages: [SampleInAppMessage.getSampleInAppMessage()])
            expect(cache.getInAppMessages()).to(equal([SampleInAppMessage.getSampleInAppMessage()]))
            cache.saveImageData(at: "http://domain.com/image1.jpg", data: "data1".data(using: .utf8)!)
            expect(cache.getImageData(at: "http://domain.com/image1.jpg")).notTo(beNil())
            cache.clear()
            expect(cache.getInAppMessages()).to(equal([]))
            expect(cache.getImageData(at: "http://domain.com/image1.jpg")).to(beNil())
        }
    }
}
