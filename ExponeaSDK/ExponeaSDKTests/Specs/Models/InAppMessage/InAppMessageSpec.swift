//
//  InAppMessageSpec.swift
//  ExponeaSDKTests
//
//  Created by Panaxeo on 28/11/2019.
//  Copyright © 2019 Exponea. All rights reserved.
//
import Foundation
import Quick
import Nimble

@testable import ExponeaSDK

class InAppMessageSpec: QuickSpec {
    override func spec() {
        it("should deserialize from JSON") {
            let jsonDecoder = JSONDecoder()
            jsonDecoder.dateDecodingStrategy = .secondsSince1970
            var msg: InAppMessage?
            do {
                msg = try jsonDecoder.decode(InAppMessage.self, from: SampleInAppMessage.samplePayload.data(using: .utf8)!)
            } catch {
                let error = error
                print("======== \(error)")
            }
            expect(
                msg
            ).to(equal(SampleInAppMessage.getSampleInAppMessage(delayMS: 1000, timeoutMS: 2000)))
        }

        it("should deserialize from JSON rich") {
            let jsonDecoder = JSONDecoder()
            jsonDecoder.dateDecodingStrategy = .secondsSince1970
            var msg: InAppMessage?
            do {
                msg = try jsonDecoder.decode(InAppMessage.self, from: SampleInAppMessage.samplePayloadRich.data(using: .utf8)!)
            } catch {
                let error = error
                print("======== \(error)")
            }
            expect(
                msg?.payload
            ).toNot(beNil())
        }

        it("should deserialize from JSON rich - with NIL image URL") {
            let jsonDecoder = JSONDecoder()
            jsonDecoder.dateDecodingStrategy = .secondsSince1970
            var msg: InAppMessage?
            do {
                msg = try jsonDecoder.decode(
                    InAppMessage.self,
                    from: SampleInAppMessage.samplePayloadRich
                        .replacingOccurrences(of: "https://asset-templates.exponea.dev/misc/media/canyon/canyon.jpg", with: "")
                        .data(using: .utf8)!
                )
            } catch {
                let error = error
                print("======== \(error)")
            }
            expect(
                msg?.payload
            ).toNot(beNil())
        }

        it("should deserialize a catalog entry without variant and content fields") {
            let catalogEntry: [String: Any] = [
                "id": "m1",
                "name": "Catalog",
                "frequency": "always",
                "date_filter": ["enabled": false],
                "trigger": ["event_type": "session_start", "filter": [Any]()],
                "load_priority": 1,
                "load_delay": 100
            ]
            let jsonDecoder = JSONDecoder()
            jsonDecoder.dateDecodingStrategy = .secondsSince1970
            var msg: InAppMessage?
            var decodingError: Error?
            do {
                msg = try jsonDecoder.decode(
                    InAppMessage.self,
                    from: JSONSerialization.data(withJSONObject: catalogEntry)
                )
            } catch {
                decodingError = error
            }
            expect(decodingError).to(beNil())
            expect(msg?.variantId).to(equal(0))
            expect(msg?.variantName).to(equal(""))
            expect(msg?.isHtml).to(beFalse())
            expect(msg?.isRichText).to(beFalse())
            expect(msg?.rawMessageType).to(beNil())
            expect(msg?.hasPayload()).to(beFalse())
            expect(msg?.priority).to(equal(1))
            expect(msg?.delayMS).to(equal(100))
        }

        describe("catalog entry") {
            let catalogDateFilter = DateFilter(
                enabled: true,
                startDate: Date(timeIntervalSince1970: 1_700_000_000),
                endDate: Date(timeIntervalSince1970: 1_900_000_000)
            )
            let catalogEntry = InAppMessage(
                id: "m1",
                name: "Catalog",
                rawMessageType: nil,
                rawFrequency: "only_once",
                variantId: 0,
                variantName: "",
                trigger: EventFilter(eventType: "purchase", filter: []),
                dateFilter: catalogDateFilter,
                priority: 7,
                delayMS: 100,
                timeoutMS: 5000,
                payloadHtml: nil,
                isHtml: nil,
                hasTrackingConsent: nil,
                consentCategoryTracking: nil,
                isRichText: false
            )
            let contentPayload = SampleInAppMessage.getSampleInAppMessage().oldPayload
            let content = InAppMessage(
                id: "m1",
                name: "Content name",
                rawMessageType: "modal",
                rawFrequency: "always",
                oldPayload: contentPayload,
                variantId: 3,
                variantName: "Variant B",
                trigger: EventFilter(eventType: "session_start", filter: []),
                dateFilter: DateFilter(enabled: false, startDate: nil, endDate: nil),
                priority: 1,
                delayMS: 0,
                timeoutMS: nil,
                payloadHtml: "<html></html>",
                isHtml: false,
                hasTrackingConsent: true,
                consentCategoryTracking: "marketing",
                isRichText: false
            )

            it("should not be a catalog entry only because it has no payload") {
                expect(catalogEntry.hasPayload()).to(beFalse())
                expect(catalogEntry.isCatalogEntry).to(beFalse())
            }

            it("should keep the catalog marker out of the encoded message") {
                var marked = catalogEntry
                marked.isCatalogEntry = true
                let decoded = try JSONDecoder().decode(InAppMessage.self, from: JSONEncoder().encode(marked))
                expect(decoded.isCatalogEntry).to(beFalse())
            }

            it("should not treat a control group message as a catalog entry") {
                let controlGroup = SampleInAppMessage.getSampleInAppMessage(
                    payload: nil,
                    variantName: "Control group",
                    variantId: -1
                )
                expect(controlGroup.isCatalogEntry).to(beFalse())
            }

            it("should not treat a message with content as a catalog entry") {
                expect(SampleInAppMessage.getSampleInAppMessage().isCatalogEntry).to(beFalse())
                expect(content.isCatalogEntry).to(beFalse())
            }

            it("should keep selection fields from the catalog and take render fields from the content") {
                var marked = catalogEntry
                marked.isCatalogEntry = true
                let merged = marked.merged(withContent: content)
                // selection data from the catalog entry
                expect(merged.id).to(equal("m1"))
                expect(merged.name).to(equal("Catalog"))
                expect(merged.rawFrequency).to(equal("only_once"))
                expect(merged.trigger).to(equal(EventFilter(eventType: "purchase", filter: [])))
                expect(merged.dateFilter).to(equal(catalogDateFilter))
                expect(merged.priority).to(equal(7))
                expect(merged.delayMS).to(equal(100))
                expect(merged.timeoutMS).to(equal(5000))
                // render, variant and consent data from the content
                expect(merged.rawMessageType).to(equal("modal"))
                expect(merged.oldPayload).to(equal(contentPayload))
                expect(merged.payload).to(beNil())
                expect(merged.payloadHtml).to(equal("<html></html>"))
                expect(merged.isHtml).to(beFalse())
                expect(merged.isRichText).to(beFalse())
                expect(merged.variantId).to(equal(3))
                expect(merged.variantName).to(equal("Variant B"))
                expect(merged.rawHasTrackingConsent).to(equal(true))
                expect(merged.consentCategoryTracking).to(equal("marketing"))
                expect(merged.hasPayload()).to(beTrue())
                expect(merged.isCatalogEntry).to(beFalse())
            }
        }
    }
}
