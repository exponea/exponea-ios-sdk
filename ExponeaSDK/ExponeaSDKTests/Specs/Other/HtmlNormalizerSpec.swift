//
//  UIColor+FromHexStringSpec.swift
//  ExponeaSDKTests
//
//  Created by Panaxeo on 05/12/2019.
//  Copyright © 2019 Exponea. All rights reserved.
//

import Nimble
import Quick
import Mockingjay
import SwiftSoup
import WebKit

@testable import ExponeaSDKShared
@testable import ExponeaSDK

final class HtmlNormalizerSpec: QuickSpec {
    override func spec() {

        it("should find data link type - deeplink") {
            let rawHtml = "<html><body>" +
                    "<div data-actiontype=\"deep-link\" data-link='https://example.com/1'>Action 1</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.contains(where: { $0.actionType == .deeplink })).to(beTrue())
        }

        it("should find data link type - browser") {
            let rawHtml = "<html><body>" +
                    "<div data-actiontype=\"browser\" data-link='https://example.com/1'>Action 1</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.contains(where: { $0.actionType == .browser })).to(beTrue())
        }

        it("escapes malicious data-link values when wrapping action buttons in anchor tags") {
            let maliciousLink = "https://evil.com' onclick='alert(1)"
            let rawHtml = "<html><body>" +
                "<div data-actiontype=\"browser\" data-link=\"\(maliciousLink)\">Action</div>" +
                "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: false,
                ensureCloseButton: false
            ))
            expect(result.valid).to(beTrue())
            guard let normalizedHtml = result.html else {
                fail("Expected normalized HTML")
                return
            }
            do {
                let document = try SwiftSoup.parse(normalizedHtml)
                expect(try document.select("a[onclick]").isEmpty()).to(beTrue())
                expect(try document.select("[onclick]").isEmpty()).to(beTrue())
                expect(try document.select("a[href]").attr("href")).to(equal(maliciousLink))
            } catch {
                fail("Failed to parse normalized HTML: \(error)")
            }
        }

        it("should find data link type - unknown") {
            let rawHtml = "<html><body>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.contains(where: { $0.actionType == .browser })).to(beTrue())
        }

        it("should find data link type - unknown") {
            let rawHtml = "<html><body>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<a data-actiontype=\"deep-link\" data-link='https://example.com/2'>Action 1</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.contains(where: { $0.actionType == .deeplink })).to(beTrue())
        }

        it("should find data link type - browser and deep-link") {
            let rawHtml = "<html><body>" +
                    "<div data-actiontype=\"browser\" data-link=\"https://example.com/1\">Action 1</div>" +
                    "<a data-actiontype=\"deep-link\" data-link=\"https://example.com/2\">Action 1</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.filter({ $0.actionType == .deeplink || $0.actionType == .browser }).count).to(equal(2))
        }

        it("should find Close and Action url") {
            let rawHtml = "<html><body>" +
                    "<div data-actiontype='close'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.count).to(equal(2))
            expect(result.isActionUrl("https://example.com/1".cleanedURL())).to(beTrue())
            expect(result.actions.contains { $0.actionType == .close }).to(beTrue())
        }

        it("should find Action url by datalink and ahref for same action") {
            let rawHtml = "<html><body>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<a href='https://example.com/1'>Action 1</a>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: false, ensureCloseButton: false)
            )
            expect(result.actions.count).to(equal(1))
            expect(result.isActionUrl("https://example.com/1".cleanedURL())).to(beTrue())
            expect(result.actions.contains { $0.actionType == .close }).to(beFalse())
        }

        it("should find Action url by datalink and ahref for multiple actions") {
            let rawHtml = "<html><body>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<a href='https://example.com/2'>Action 2</a>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: false, ensureCloseButton: false)
            )
            expect(result.actions.count).to(equal(2))
            expect(result.isActionUrl("https://example.com/1".cleanedURL())).to(beTrue())
            expect(result.isActionUrl("https://example.com/2".cleanedURL())).to(beTrue())
            expect(result.actions.contains { $0.actionType == .close }).to(beFalse())
        }

        it("should remove target from ahref even if ahref accepted") {
            let rawHtml = "<html><body>" +
                    "<a href='https://example.com/1' target='_self'>Action 1</a>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: false, ensureCloseButton: false)
            )
            expect(result.actions.count).to(equal(1))
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("target")).to(beFalse())
            expect(result.actions.contains { $0.actionType == .close }).to(beFalse())
        }

        it("should find Close and multiple Action url") {
            let rawHtml = "<html><body>" +
                    "<div data-actiontype='close'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.count).to(equal(3))
            expect(result.actions.contains { $0.actionType == .close }).to(beTrue())
        }

        it("should find browser action") {
            let rawHtml = "<html><body>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.count).to(equal(2))
            expect(result.actions.first { $0.actionType == .browser }?.actionUrl).to(equal("https://example.com/1"))
        }

        it("should find deeplink action") {
            let rawHtml = "<html><body>" +
                    "<div data-link='message:%3C3358921718340173851@unknownmsgid%3E'>Action 1</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.count).to(equal(2))
            expect(result.actions.first { $0.actionType == .deeplink }?.actionUrl).to(equal("message:%3C3358921718340173851@unknownmsgid%3E"))
        }

        it("should find Close and no Action url") {
            let rawHtml = "<html><body>" +
                    "<div data-actiontype='close'>Close</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.first { $0.actionType == .close }).toNot(beNil())
            expect(result.actions.count).to(equal(1))
        }

        it("should find default Close and Action url") {
            let rawHtml = "<html><body>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.first { $0.actionType == .close }).toNot(beNil())    // default close
            expect(result.actions.count).to(equal(2))
        }

        it("should find default Close and multiple Action url") {
            let rawHtml = "<html><body>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.first { $0.actionType == .close }).toNot(beNil())    // default close
            expect(result.actions.count).to(equal(3))
        }

        it("should find default Close and no Action url") {
            let rawHtml = "<html><body>" +
                    "<div>Hello world</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.actions.first { $0.actionType == .close }).toNot(beNil())    // default close
            expect(result.actions.count).to(equal(1))
        }

        it("should remove Javascript") {
            let rawHtml = "<html><body>" +
                    "<div data-actiontype='close'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "<script>alert('hello')</script>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("script")).to(equal(false))
        }

        it("should remove Link") {
            let rawHtml = "<html>" +
                    "<head>" +
                    "<link rel='stylesheet' href='styles.css'>" +
                    "</head>" +
                    "<body>" +
                    "<div data-actiontype='close' onclick='alert('hello')'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("<link")).to(equal(false))
            expect(normalizedHtml.contains("styles.css")).to(equal(false))
        }

        /**
         Represents test, that any of HTML JS events are remove
         https://www.w3schools.com/tags/ref_eventattributes.asp
         */
        it("should remove InAppContentBlocks Javascript") {
            let rawHtml = "<html><body>" +
                    "<div data-actiontype='close' onclick='alert('hello')'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("onclick")).to(equal(false))
            expect(result.actions.first { $0.actionType == .close }).toNot(beNil())
        }

        it("should remove Title") {
            let rawHtml = "<html>" +
                    "<head><title>Should be removed</title></head>" +
                    "<body>" +
                    "<div data-actiontype='close' onclick='alert('hello')'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("title")).to(equal(false))
            expect(normalizedHtml.contains("Should be removed")).to(equal(false))
        }

        it("should remove Meta") {
            let rawHtml = "<html>" +
                    "<head>" +
                    "<meta name='keywords' content='HTML, CSS, JavaScript'>" +
                    "<meta name='author' content='John Doe'>" +
                    "</head>" +
                    "<body>" +
                    "<div data-actiontype='close' onclick='alert('hello')'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("meta")).to(equal(false))
            expect(normalizedHtml.contains("HTML, CSS, JavaScript")).to(equal(false))
            expect(normalizedHtml.contains("John Doe")).to(equal(false))
        }

        it("should remove Meta except viewport") {
            let rawHtml = "<html>" +
                    "<head>" +
                    "<meta name='keywords' content='HTML, CSS, JavaScript'>" +
                    "<meta name='author' content='John Doe'>" +
                    "<meta name='viewport' content='width=device-width, initial-scale=1' />" +
                    "</head>" +
                    "<body>" +
                    "<div data-actiontype='close' onclick='alert('hello')'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("meta")).to(equal(true))
            expect(normalizedHtml.contains("viewport")).to(equal(true))
            expect(normalizedHtml.contains("keywords")).to(equal(false))
            expect(normalizedHtml.contains("author")).to(equal(false))
            expect(normalizedHtml.contains("HTML, CSS, JavaScript")).to(equal(false))
            expect(normalizedHtml.contains("John Doe")).to(equal(false))
        }

        it("should remove any Href attribute but keep anchor") {
            let rawHtml = "<html>" +
                    "<head>" +
                    "<base href=\"https://example/hreftoremove\" target=\"_blank\">" +
                    "<meta name='keywords' content='HTML, CSS, JavaScript'>" +
                    "<meta name='author' content='John Doe'>" +
                    "<link rel='stylesheet' href='https://example/hreftoremove'>" +
                    "</head>" +
                    "<body>" +
                    "<div href='https://example/hreftoremove'>Unexpected href location</div>" +
                    "<map name=\"workmap\">\n" +
                    "  <area shape=\"rect\" coords=\"34,44,270,350\" alt=\"Computer\" href=\"https://example/hreftoremove\">\n" +
                    "</map>" +
                    "<a href='https://example.com/anchor'>Valid anchor link</a>" +
                    "<div data-actiontype='close' onclick='alert('hello')'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("https://example/hreftoremove")).to(equal(false))
            expect(result.actions.first { $0.actionType == .close }).toNot(beNil())
            expect(result.actions.count).to(equal(4))
        }

        it("should remove any Href attribute but keep anchor with data-link") {
            let rawHtml = "<html>" +
                    "<head>" +
                    "<base href=\"https://example/hreftoremove\" target=\"_blank\">" +
                    "<meta name='keywords' content='HTML, CSS, JavaScript'>" +
                    "<meta name='author' content='John Doe'>" +
                    "<link rel='stylesheet' href='https://example/hreftoremove'>" +
                    "</head>" +
                    "<body>" +
                    "<div href='https://example/hreftoremove'>Unexpected href location</div>" +
                    "<map name=\"workmap\">\n" +
                    "  <area shape=\"rect\" coords=\"34,44,270,350\" alt=\"Computer\" href=\"https://example/hreftoremove\">\n" +
                    "</map>" +
                    "<a href='https://example.com/anchor' data-link='https://example.com/anchor'>Valid anchor link</a>" +
                    "<div data-actiontype='close' onclick='alert('hello')'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("https://example/hreftoremove")).to(equal(false))
            expect(result.actions.first { $0.actionType == .close }).toNot(beNil())
            expect(result.actions.count).to(equal(4))
        }

        it("should remove any Href attribute but keep anchor with data-link as prior") {
            let rawHtml = "<html>" +
                    "<head>" +
                    "<base href=\"https://example/hreftoremove\" target=\"_blank\">" +
                    "<meta name='keywords' content='HTML, CSS, JavaScript'>" +
                    "<meta name='author' content='John Doe'>" +
                    "<link rel='stylesheet' href='https://example/hreftoremove'>" +
                    "</head>" +
                    "<body>" +
                    "<div href='https://example/hreftoremove'>Unexpected href location</div>" +
                    "<map name=\"workmap\">\n" +
                    "  <area shape=\"rect\" coords=\"34,44,270,350\" alt=\"Computer\" href=\"https://example/hreftoremove\">\n" +
                    "</map>" +
                    "<a href='https://example.com/anchor' data-link='https://example.com/anchor2'>Valid anchor link</a>" +
                    "<div data-actiontype='close' onclick='alert('hello')'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("https://example/hreftoremove")).to(equal(false))
            expect(result.actions.first { $0.actionType == .close }).toNot(beNil())
            expect(result.actions.count).to(equal(4))
            expect(result.actions.contains { $0.actionUrl == "https://example.com/anchor2" }).to(beTrue())
            expect(result.actions.contains { $0.actionUrl == "https://example.com/anchor" }).to(beFalse())
        }

        it("should transform Image URL into offline resource URL") {
            let cache = InAppMessagesCache()
            cache.saveImageData(
                at: "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg",
                data: "data".data(using: .utf8) ?? Data()
            )
            let rawHtml = "<html>" +
                    "<body>" +
                    "<img src='https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg'>" +
                    "<div data-actiontype='close' onclick='alert('hello')'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("upload.wikimedia.org")).to(equal(false))
            expect(normalizedHtml.contains("\(HtmlNormalizer.offlineResourceScheme)://image/")).to(equal(true))
        }

        it("should transform invalid Image URL into offline resource URL") {
            let rawHtml = "<html>" +
                    "<body>" +
                    "<img src='https://nonexisting.sk/image_that_not_exists.jpg'>" +
                    "<div data-actiontype='close' onclick='alert('hello')'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            expect(result.html?.contains("\(HtmlNormalizer.offlineResourceScheme)://image/")).to(equal(true))
            expect(result.valid).to(beTrue())
        }

        it("should parse multiple css rules") {
            let fontImportUrl = "https://fonts.googleapis.com/css2?family=Roboto:wght@100&display=swap"
            let fontSourceUrl = "https://fonts.googleapis.com/css3?family=Roboto:wght@100"
            let imageBgImgUrl = "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg"
            let imageBgUrl = "https://upload.wikimedia.org/invalid/Gull_portrait_ca_usa.jpg"
            let fakeData = "data".data(using: .utf8) ?? Data()
            let fontCache = FileCache()
            fontCache.saveFileData(at: fontImportUrl, data: fakeData)
            fontCache.saveFileData(at: fontSourceUrl, data: fakeData)
            let imageCache = InAppMessagesCache()
            imageCache.saveImageData(at: imageBgImgUrl, data: fakeData)
            imageCache.saveImageData(at: imageBgUrl, data: fakeData)
            let cssStyleString =
                """
                @import url('\(fontImportUrl)');
                @font-face {
                    font-family: 'Open Sans';
                    src: url('\(fontSourceUrl)') format('woff');
                    font-weight: 700;
                    font-style: normal;
                }
                .img-style {
                    background-image: url('\(imageBgImgUrl)')
                }
                .img-style-short {
                    background: url('\(imageBgUrl)') bottom right repeat-x blue;
                }
                """
            let htmlString =
            """
            <html><head><style>\(cssStyleString)</style></head><body></body></html>
            """
            let result = HtmlNormalizer(htmlString).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: true,
                ensureCloseButton: false)
            )
            expect(result.valid).to(beTrue())
            guard let htmlOutput = result.html else {
                fail("HTML has not been parsed")
                return
            }
            expect(htmlOutput.contains(fontImportUrl)).to(beFalse())
            expect(htmlOutput.contains(fontSourceUrl)).to(beFalse())
            expect(htmlOutput.contains(imageBgImgUrl)).to(beFalse())
            expect(htmlOutput.contains(imageBgUrl)).to(beFalse())
        }

        it("should transform Image URL from CSS into offline resource URL") {
            let cache = InAppMessagesCache()
            cache.saveImageData(
                at: "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg",
                data: "data".data(using: .utf8) ?? Data()
            )
            let rawHtml = "<html>" +
                    "<head>" +
                    "<style>" +
                    ".img-style { background-image: url('https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg') }"
                    "</style>" +
                    "</head>" +
                    "<body>" +
                    "<div data-actiontype='close' onclick='alert('hello')'>Close</div>" +
                    "<div data-link='https://example.com/1'>Action 1</div>" +
                    "<div data-link='https://example.com/2'>Action 2</div>" +
                    "</body></html>"
            let result = HtmlNormalizer(rawHtml).normalize()
            guard let normalizedHtml = result.html else {
                fail("Normalized HTML missing")
                return
            }
            expect(normalizedHtml.contains("upload.wikimedia.org")).to(equal(false))
            expect(normalizedHtml.contains("\(HtmlNormalizer.offlineResourceScheme)://image/")).to(equal(true))
        }

        it("should parse single lined css rules") {
            let fontImportUrl = "https://fonts.googleapis.com/css2?family=Roboto:wght@100&display=swap"
            let fontSourceUrl = "https://fonts.googleapis.com/css3?family=Roboto:wght@100"
            let imageBgImgUrl = "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg"
            let imageBgUrl = "https://upload.wikimedia.org/invalid/Gull_portrait_ca_usa.jpg"
            let fakeData = "data".data(using: .utf8) ?? Data()
            let fontCache = FileCache()
            fontCache.saveFileData(at: fontImportUrl, data: fakeData)
            fontCache.saveFileData(at: fontSourceUrl, data: fakeData)
            let imageCache = InAppMessagesCache()
            imageCache.saveImageData(at: imageBgImgUrl, data: fakeData)
            imageCache.saveImageData(at: imageBgUrl, data: fakeData)
            let cssStyleString =
                """
                @font-face { font-family: 'Open Sans'; src: url('\(fontSourceUrl)') format('woff'); font-weight: 700; font-style: normal; }
                .img-style { background-image: url('\(imageBgImgUrl)') }
                .img-style-short { background: url('\(imageBgUrl)') bottom right repeat-x blue; }
                """
            let htmlString =
            """
            <html><head><style>\(cssStyleString)</style></head><body></body></html>
            """
            let result = HtmlNormalizer(htmlString).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: true,
                ensureCloseButton: false)
            )
            expect(result.valid).to(beTrue())
            guard let htmlOutput = result.html else {
                fail("HTML has not been parsed")
                return
            }
            expect(htmlOutput.contains(fontImportUrl)).to(beFalse())
            expect(htmlOutput.contains(fontSourceUrl)).to(beFalse())
            expect(htmlOutput.contains(imageBgImgUrl)).to(beFalse())
            expect(htmlOutput.contains(imageBgUrl)).to(beFalse())
        }

        it("should parse single lined css") {
            let fontImportUrl = "https://fonts.googleapis.com/css2?family=Roboto:wght@100&display=swap"
            let fontSourceUrl = "https://fonts.googleapis.com/css3?family=Roboto:wght@100"
            let imageBgImgUrl = "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg"
            let imageBgUrl = "https://upload.wikimedia.org/invalid/Gull_portrait_ca_usa.jpg"
            let fakeData = "data".data(using: .utf8) ?? Data()
            let fontCache = FileCache()
            fontCache.saveFileData(at: fontImportUrl, data: fakeData)
            fontCache.saveFileData(at: fontSourceUrl, data: fakeData)
            let imageCache = InAppMessagesCache()
            imageCache.saveImageData(at: imageBgImgUrl, data: fakeData)
            imageCache.saveImageData(at: imageBgUrl, data: fakeData)
            let cssStyleString =
                """
                @font-face { font-family: 'Open Sans'; src: url('\(fontSourceUrl)') format('woff'); font-weight: 700; font-style: normal; } .img-style { background-image: url('\(imageBgImgUrl)') } .img-style-short { background: url('\(imageBgUrl)') bottom right repeat-x blue; }
                """
            let htmlString =
            """
            <html><head><style>\(cssStyleString)</style></head><body></body></html>
            """
            let result = HtmlNormalizer(htmlString).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: true,
                ensureCloseButton: false)
            )
            expect(result.valid).to(beTrue())
            guard let htmlOutput = result.html else {
                fail("HTML has not been parsed")
                return
            }
            expect(htmlOutput.contains(fontImportUrl)).to(beFalse())
            expect(htmlOutput.contains(fontSourceUrl)).to(beFalse())
            expect(htmlOutput.contains(imageBgImgUrl)).to(beFalse())
            expect(htmlOutput.contains(imageBgUrl)).to(beFalse())
        }

        it("should parse single css style attribute") {
            let imageBgImgUrl = "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg"
            let fakeData = "data".data(using: .utf8) ?? Data()
            let fontCache = FileCache()
            let imageCache = InAppMessagesCache()
            imageCache.saveImageData(at: imageBgImgUrl, data: fakeData)
            let cssAttrStyleString = "background-image: url('\(imageBgImgUrl)')"
            let htmlString =
            """
            <html><body style="\(cssAttrStyleString)"></body></html>
            """
            let result = HtmlNormalizer(htmlString).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: true,
                ensureCloseButton: false)
            )
            expect(result.valid).to(beTrue())
            guard let htmlOutput = result.html else {
                fail("HTML has not been parsed")
                return
            }
            expect(htmlOutput.contains(imageBgImgUrl)).to(beFalse())
        }

        it("should parse multiple css style attribute") {
            let imageBgImgUrl = "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg"
            let imageBgUrl = "https://upload.wikimedia.org/invalid/Gull_portrait_ca_usa.jpg"
            let fakeData = "data".data(using: .utf8) ?? Data()
            let fontCache = FileCache()
            let imageCache = InAppMessagesCache()
            imageCache.saveImageData(at: imageBgImgUrl, data: fakeData)
            imageCache.saveImageData(at: imageBgUrl, data: fakeData)
            let cssAttrStyleString =
            """
            background-image: url('\(imageBgImgUrl)'); background: url('\(imageBgUrl)') bottom right repeat-x blue
            """
            let htmlString =
            """
            <html><body style="\(cssAttrStyleString)"></body></html>
            """
            let result = HtmlNormalizer(htmlString).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: true,
                ensureCloseButton: false)
            )
            expect(result.valid).to(beTrue())
            guard let htmlOutput = result.html else {
                fail("HTML has not been parsed")
                return
            }
            expect(htmlOutput.contains(imageBgImgUrl)).to(beFalse())
            expect(htmlOutput.contains(imageBgUrl)).to(beFalse())
        }

        it("should parse single css style attribute with apostrophes") {
            let imageBgImgUrl = "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg"
            let fakeData = "data".data(using: .utf8) ?? Data()
            let fontCache = FileCache()
            let imageCache = InAppMessagesCache()
            imageCache.saveImageData(at: imageBgImgUrl, data: fakeData)
            let cssAttrStyleString = "background-image: url('\(imageBgImgUrl)')"
            let htmlString =
            """
            <html><body style="\(cssAttrStyleString)"></body></html>
            """
            let result = HtmlNormalizer(htmlString).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: true,
                ensureCloseButton: false)
            )
            expect(result.valid).to(beTrue())
            guard let htmlOutput = result.html else {
                fail("HTML has not been parsed")
                return
            }
            expect(htmlOutput.contains(imageBgImgUrl)).to(beFalse())
        }

        it("should parse single css style attribute with quotes") {
            let imageBgImgUrl = "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg"
            let fakeData = "data".data(using: .utf8) ?? Data()
            let imageCache = InAppMessagesCache()
            imageCache.saveImageData(at: imageBgImgUrl, data: fakeData)
            let cssAttrStyleString = "background-image: url(\"\(imageBgImgUrl)\")"
            let htmlString =
            """
            <html><body style="\(cssAttrStyleString)"></body></html>
            """
            let result = HtmlNormalizer(htmlString).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: true,
                ensureCloseButton: false)
            )
            expect(result.valid).to(beTrue())
            guard let htmlOutput = result.html else {
                fail("HTML has not been parsed")
                return
            }
            expect(htmlOutput.contains(imageBgImgUrl)).to(beFalse())
        }

        it("should parse single css style attribute without punctuation") {
            let imageBgImgUrl = "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg"
            let fakeData = "data".data(using: .utf8) ?? Data()
            let imageCache = InAppMessagesCache()
            imageCache.saveImageData(at: imageBgImgUrl, data: fakeData)
            let cssAttrStyleString = "background-image: url(\(imageBgImgUrl))"
            let htmlString =
            """
            <html><body style="\(cssAttrStyleString)"></body></html>
            """
            let result = HtmlNormalizer(htmlString).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: true,
                ensureCloseButton: false)
            )
            expect(result.valid).to(beTrue())
            guard let htmlOutput = result.html else {
                fail("HTML has not been parsed")
                return
            }
            expect(htmlOutput.contains(imageBgImgUrl)).to(beFalse())
        }

        it("should parse multiple css rule without punctuation") {
            let fontImportUrl = "https://fonts.googleapis.com/css2?family=Roboto:wght@100&display=swap"
            let fontSourceUrl = "https://fonts.googleapis.com/css3?family=Roboto:wght@100"
            let imageBgImgUrl = "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg"
            let imageBgUrl = "https://upload.wikimedia.org/invalid/Gull_portrait_ca_usa.jpg"
            let fakeData = "data".data(using: .utf8) ?? Data()
            let fontCache = FileCache()
            fontCache.saveFileData(at: fontImportUrl, data: fakeData)
            fontCache.saveFileData(at: fontSourceUrl, data: fakeData)
            let imageCache = InAppMessagesCache()
            imageCache.saveImageData(at: imageBgImgUrl, data: fakeData)
            imageCache.saveImageData(at: imageBgUrl, data: fakeData)
            let cssStyleString =
                """
                @import url(\(fontImportUrl));
                @font-face {
                    font-family: 'Open Sans';
                    src: url(\(fontSourceUrl)) format('woff');
                    font-weight: 700;
                    font-style: normal;
                }
                .img-style {
                    background-image: url(\(imageBgImgUrl))
                }
                .img-style-short {
                    background: url(\(imageBgUrl)) bottom right repeat-x blue;
                }
                """
            let htmlString =
            """
            <html><head><style>\(cssStyleString)</style></head><body></body></html>
            """
            let result = HtmlNormalizer(htmlString).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: true,
                ensureCloseButton: false)
            )
            expect(result.valid).to(beTrue())
            guard let htmlOutput = result.html else {
                fail("HTML has not been parsed")
                return
            }
            expect(htmlOutput.contains(fontImportUrl)).to(beFalse())
            expect(htmlOutput.contains(fontSourceUrl)).to(beFalse())
            expect(htmlOutput.contains(imageBgImgUrl)).to(beFalse())
            expect(htmlOutput.contains(imageBgUrl)).to(beFalse())
        }

        it("should parse multiple css rule with quotes") {
            let fontImportUrl = "https://fonts.googleapis.com/css2?family=Roboto:wght@100&display=swap"
            let fontSourceUrl = "https://fonts.googleapis.com/css3?family=Roboto:wght@100"
            let imageBgImgUrl = "https://upload.wikimedia.org/wikipedia/commons/9/9a/Gull_portrait_ca_usa.jpg"
            let imageBgUrl = "https://upload.wikimedia.org/invalid/Gull_portrait_ca_usa.jpg"
            let fakeData = "data".data(using: .utf8) ?? Data()
            let fontCache = FileCache()
            fontCache.saveFileData(at: fontImportUrl, data: fakeData)
            fontCache.saveFileData(at: fontSourceUrl, data: fakeData)
            let imageCache = InAppMessagesCache()
            imageCache.saveImageData(at: imageBgImgUrl, data: fakeData)
            imageCache.saveImageData(at: imageBgUrl, data: fakeData)
            let cssStyleString =
                """
                @import url(\"\(fontImportUrl)\");
                @font-face {
                    font-family: 'Open Sans';
                    src: url(\"\(fontSourceUrl)\") format('woff');
                    font-weight: 700;
                    font-style: normal;
                }
                .img-style {
                    background-image: url(\"\(imageBgImgUrl)\")
                }
                .img-style-short {
                    background: url(\"\(imageBgUrl)\") bottom right repeat-x blue;
                }
                """
            let htmlString =
            """
            <html><head><style>\(cssStyleString)</style></head><body></body></html>
            """
            let result = HtmlNormalizer(htmlString).normalize(HtmlNormalizerConfig(
                makeResourcesOffline: true,
                ensureCloseButton: false)
            )
            expect(result.valid).to(beTrue())
            guard let htmlOutput = result.html else {
                fail("HTML has not been parsed")
                return
            }
            expect(htmlOutput.contains(fontImportUrl)).to(beFalse())
            expect(htmlOutput.contains(fontSourceUrl)).to(beFalse())
            expect(htmlOutput.contains(imageBgImgUrl)).to(beFalse())
            expect(htmlOutput.contains(imageBgUrl)).to(beFalse())
        }

        it("generates cache keys scoped by app id and resource type") {
            let resourceUrl = "https://cdn.example.com/assets/resource"

            expect(FileUtils.getFileName(
                fileUrl: resourceUrl,
                resourceType: "image",
                applicationID: "app-1"
            )).to(equal(FileUtils.getFileName(
                fileUrl: resourceUrl,
                resourceType: "image",
                applicationID: "app-1"
            )))
            expect(FileUtils.getFileName(
                fileUrl: resourceUrl,
                resourceType: "image",
                applicationID: "app-1"
            )).toNot(equal(FileUtils.getFileName(
                fileUrl: resourceUrl,
                resourceType: "image",
                applicationID: "app-2"
            )))
            expect(FileUtils.getFileName(
                fileUrl: resourceUrl,
                resourceType: "image",
                applicationID: "app-1"
            )).toNot(equal(FileUtils.getFileName(
                fileUrl: resourceUrl,
                resourceType: "font",
                applicationID: "app-1"
            )))
        }

        it("collects only render resources that need offline cache entries") {
            let imageUrl = "https://cdn.example.com/image.png"
            let backgroundUrl = "https://cdn.example.com/background.png"
            let inlineBackgroundUrl = "https://cdn.example.com/inline-background.png"
            let fontUrl = "https://cdn.example.com/font.woff2"
            let importUrl = "https://fonts.example.com/css?family=Roboto"
            let rawHtml = """
                <html>
                <head>
                    <style>
                    @import url("\(importUrl)");
                    @font-face { src: url("\(fontUrl)") format("woff2"); }
                    .hero { background-image: url("\(backgroundUrl)"); }
                    .data { background-image: url("data:image/png;base64,aW1hZ2U="); }
                    </style>
                </head>
                <body>
                    <img src="\(imageUrl)">
                    <img src="data:image/png;base64,aW1hZ2U=">
                    <img src="\(HtmlNormalizer.offlineResourceScheme)://image/cached">
                    <div style="background: url('\(inlineBackgroundUrl)') center center no-repeat"></div>
                </body>
                </html>
                """

            let resources = HtmlNormalizer(rawHtml).collectRenderResources()

            expect(resources.imageUrls).to(equal(Set([
                imageUrl,
                backgroundUrl,
                inlineBackgroundUrl
            ])))
            expect(resources.fontUrls).to(equal(Set([
                importUrl,
                fontUrl
            ])))
        }

        it("preloads missing render resources and saves them to cache") {
            let imageUrl = "https://cdn.example.com/preload-image.png"
            let fontUrl = "https://cdn.example.com/preload-font.woff2"
            let imageCache = MockInAppMessagesCache()
            let fontCache = MockFileCache()
            let imageData = Data([1, 2, 3])
            let fontData = Data([4, 5, 6])
            MockingjayProtocol.addStub(
                matcher: { $0.url?.absoluteString == imageUrl },
                builder: { _ in
                    let response = HTTPURLResponse(
                        url: URL(string: imageUrl)!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: nil
                    )!
                    return .success(response, .content(imageData))
                }
            )
            MockingjayProtocol.addStub(
                matcher: { $0.url?.absoluteString == fontUrl },
                builder: { _ in
                    let response = HTTPURLResponse(
                        url: URL(string: fontUrl)!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: nil
                    )!
                    return .success(response, .content(fontData))
                }
            )
            defer { MockingjayProtocol.removeAllStubs() }

            var result: Bool?
            waitUntil(timeout: .seconds(5)) { done in
                DispatchQueue.global(qos: .utility).async {
                    result = HtmlRenderResourcePreloader(
                        imageCache: imageCache,
                        fontCache: fontCache
                    ).preload(resources: RenderResources(
                        imageUrls: [imageUrl],
                        fontUrls: [fontUrl]
                    ))
                    done()
                }
            }

            expect(result).to(beTrue())
            expect(imageCache.getImageData(at: imageUrl)).to(equal(imageData))
            expect(fontCache.getFileData(at: fontUrl)).to(equal(fontData))
        }

        it("does not download resources already present in cache") {
            let imageUrl = "https://cdn.example.com/cached-image.png"
            let fontUrl = "https://cdn.example.com/cached-font.woff2"
            let imageCache = MockInAppMessagesCache()
            let fontCache = MockFileCache()
            imageCache.saveImageData(at: imageUrl, data: Data([1]))
            fontCache.saveFileData(at: fontUrl, data: Data([2]))
            let networkInvocationCount = Atomic(wrappedValue: 0)
            MockingjayProtocol.addStub(
                matcher: { request in
                    request.url?.absoluteString == imageUrl || request.url?.absoluteString == fontUrl
                },
                builder: { request in
                    networkInvocationCount.changeValue { $0 += 1 }
                    let response = HTTPURLResponse(
                        url: request.url!,
                        statusCode: 500,
                        httpVersion: nil,
                        headerFields: nil
                    )!
                    return .success(response, .content(Data()))
                }
            )
            defer { MockingjayProtocol.removeAllStubs() }

            var result: Bool?
            waitUntil(timeout: .seconds(5)) { done in
                DispatchQueue.global(qos: .utility).async {
                    result = HtmlRenderResourcePreloader(
                        imageCache: imageCache,
                        fontCache: fontCache
                    ).preload(resources: RenderResources(
                        imageUrls: [imageUrl],
                        fontUrls: [fontUrl]
                    ))
                    done()
                }
            }

            expect(result).to(beTrue())
            expect(networkInvocationCount.wrappedValue).to(equal(0))
        }

        it("fails preload when any required render resource cannot be loaded") {
            let imageUrl = "https://cdn.example.com/good-image.png"
            let fontUrl = "https://cdn.example.com/missing-font.woff2"
            let imageCache = MockInAppMessagesCache()
            let fontCache = MockFileCache()
            MockingjayProtocol.addStub(
                matcher: { $0.url?.absoluteString == imageUrl },
                builder: { _ in
                    let response = HTTPURLResponse(
                        url: URL(string: imageUrl)!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: nil
                    )!
                    return .success(response, .content(Data([1])))
                }
            )
            MockingjayProtocol.addStub(
                matcher: { $0.url?.absoluteString == fontUrl },
                builder: { _ in
                    let response = HTTPURLResponse(
                        url: URL(string: fontUrl)!,
                        statusCode: 404,
                        httpVersion: nil,
                        headerFields: nil
                    )!
                    return .success(response, .content(Data()))
                }
            )
            defer { MockingjayProtocol.removeAllStubs() }

            var result: Bool?
            waitUntil(timeout: .seconds(5)) { done in
                DispatchQueue.global(qos: .utility).async {
                    result = HtmlRenderResourcePreloader(
                        imageCache: imageCache,
                        fontCache: fontCache
                    ).preload(resources: RenderResources(
                        imageUrls: [imageUrl],
                        fontUrls: [fontUrl]
                    ))
                    done()
                }
            }

            expect(result).to(beFalse())
            expect(imageCache.getImageData(at: imageUrl)).toNot(beNil())
            expect(fontCache.getFileData(at: fontUrl)).to(beNil())
        }

        it("accepts resources whose image was removed from the cache, but not a missing font") {
            let preloader = HtmlRenderResourcePreloader(
                imageCache: MockInAppMessagesCache(),
                fontCache: MockFileCache()
            )
            let imageUrl = "https://cdn.example.com/removed.png"
            expect(preloader.validate(resources: RenderResources(imageUrls: [imageUrl], fontUrls: []))).to(beTrue())
            expect(preloader.validate(resources: RenderResources(
                imageUrls: [imageUrl],
                fontUrls: ["https://cdn.example.com/missing.woff2"]
            ))).to(beFalse())
        }

        it("does not preload render resources from the main thread") {
            let result = HtmlRenderResourcePreloader(
                imageCache: MockInAppMessagesCache(),
                fontCache: MockFileCache()
            ).prepareNormalizedHtml(
                html: "<html><body><img src='https://cdn.example.com/main-thread.png'></body></html>",
                config: HtmlNormalizerConfig(makeResourcesOffline: true, ensureCloseButton: false)
            )

            expect(result).to(beNil())
        }

        it("normalizes on the main thread when all render resources are already cached") {
            let imageUrl = "https://cdn.example.com/main-thread-cached.png"
            let imageCache = MockInAppMessagesCache()
            imageCache.saveImageData(at: imageUrl, data: Data([1, 2, 3]))
            let result = HtmlRenderResourcePreloader(
                imageCache: imageCache,
                fontCache: MockFileCache()
            ).prepareNormalizedHtml(
                html: "<html><body><img src='\(imageUrl)'></body></html>",
                config: HtmlNormalizerConfig(makeResourcesOffline: true, ensureCloseButton: false)
            )

            expect(result?.valid).to(beTrue())
            expect(result?.html).toNot(beNil())
            expect(result?.html?.contains(HtmlNormalizer.offlineResourceScheme)).to(beTrue())
        }

        it("check url") {
            var urls: [String] = [
                "pltapp://category/categories<{defaultcategory2_shopby233}/categories<{defaultcategory2_shopby233_backinstock221}?adjust_tracker=74p1fnr&adjust_campaign=PROMOTIONAL&adjust_adgroup=2023-06-19-ALL-FR&adjust_creative=CATEGORY",
                "pltapp://category/categories<%7Bdefaultcategory2_shopby233%7D/categories<%7Bdefaultcategory2_shopby233_backinstock221%7D?adjust_tracker=74p1fnr&adjust_campaign=PROMOTIONAL&adjust_adgroup=2023-06-19-ALL-FR&adjust_creative=CATEGORY",
                "pltapp://category/categories%3C%7Bdefaultcategory2_shopby233%7D/categories%3C%7Bdefaultcategory2_shopby233_backinstock221%7D?adjust_tracker=74p1fnr&adjust_campaign=PROMOTIONAL&adjust_adgroup=2023-06-19-ALL-FR&adjust_creative=CATEGORY",
            ]
            let cleanedURL = urls.compactMap { $0.cleanedURL() }.count
            expect(cleanedURL).to(equal(3))
            if let firstURL = urls.first?.cleanedURL()?.absoluteString, let lastURL = urls.last {
                expect(firstURL).to(equal(lastURL))
            }
            if let firstURL = urls[2].cleanedURL()?.absoluteString, let lastURL = urls.last {
                expect(firstURL).to(equal(lastURL))
            }
        }

        // MARK: - OfflineResourceSchemeHandler encode/decode roundtrip

        it("offline resource URL encode/decode roundtrip preserves image URL") {
            let sourceUrl = "https://cdn.example.com/images/banner.png"
            guard let encoded = HtmlNormalizer.encodeOfflineResourceUrl(sourceUrl: sourceUrl, type: "image") else {
                fail("Expected encoded URL")
                return
            }
            expect(encoded).to(beginWith("exponea-cache://image/"))

            guard let decoded = HtmlNormalizer.decodeOfflineResourceUrl(encoded) else {
                fail("Expected decoded resource")
                return
            }
            expect(decoded.sourceUrl).to(equal(sourceUrl))
            expect(decoded.type).to(equal("image"))
        }

        it("offline resource URL encode/decode roundtrip preserves font URL") {
            let sourceUrl = "https://fonts.example.com/roboto.woff2"
            guard let encoded = HtmlNormalizer.encodeOfflineResourceUrl(sourceUrl: sourceUrl, type: "font") else {
                fail("Expected encoded URL")
                return
            }
            expect(encoded).to(beginWith("exponea-cache://font/"))

            guard let decoded = HtmlNormalizer.decodeOfflineResourceUrl(encoded) else {
                fail("Expected decoded resource")
                return
            }
            expect(decoded.sourceUrl).to(equal(sourceUrl))
            expect(decoded.type).to(equal("font"))
        }

        it("offline resource URL encode/decode handles URLs with special characters") {
            let sourceUrl = "https://cdn.example.com/path?query=value&foo=bar%20baz"
            guard let encoded = HtmlNormalizer.encodeOfflineResourceUrl(sourceUrl: sourceUrl, type: "image") else {
                fail("Expected encoded URL")
                return
            }

            guard let decoded = HtmlNormalizer.decodeOfflineResourceUrl(encoded) else {
                fail("Expected decoded resource")
                return
            }
            expect(decoded.sourceUrl).to(equal(sourceUrl))
        }

        it("offline resource URL decode rejects invalid scheme") {
            let decoded = HtmlNormalizer.decodeOfflineResourceUrl("https://image/abc")
            expect(decoded).to(beNil())
        }

        it("offline resource URL decode rejects unknown resource type") {
            let encoded = HtmlNormalizer.encodeOfflineResourceUrl(sourceUrl: "https://a.com/x", type: "video")
            expect(encoded).to(beNil())
        }

        // MARK: - OfflineResourceSchemeHandler cache miss

        describe("offline resource scheme handler") {
            let imageUrl = "https://cdn.example.com/images/cache-miss.png"
            let imageData = Data([1, 2, 3])

            func makeTask(sourceUrl: String = imageUrl) -> MockURLSchemeTask {
                let encoded = HtmlNormalizer.encodeOfflineResourceUrl(sourceUrl: sourceUrl, type: "image") ?? ""
                return MockURLSchemeTask(request: URLRequest(url: URL(string: encoded)!))
            }

            func stubImage(statusCode: Int) {
                MockingjayProtocol.addStub(
                    matcher: { $0.url?.absoluteString == imageUrl },
                    builder: { _ in
                        let response = HTTPURLResponse(
                            url: URL(string: imageUrl)!,
                            statusCode: statusCode,
                            httpVersion: nil,
                            headerFields: nil
                        )!
                        return .success(response, .content(imageData))
                    }
                )
            }

            afterEach {
                MockingjayProtocol.removeAllStubs()
            }

            it("serves a cached image without a download") {
                let cache = MockInAppMessagesCache()
                cache.saveImageData(at: imageUrl, data: imageData)
                let task = makeTask()
                OfflineResourceSchemeHandler(imageCache: cache).webView(WKWebView(), start: task)
                expect(task.receivedData).to(equal(imageData))
                expect(task.finished).to(beTrue())
            }

            it("downloads and caches the image when it is missing from the cache") {
                stubImage(statusCode: 200)
                let cache = MockInAppMessagesCache()
                let handler = OfflineResourceSchemeHandler(imageCache: cache)
                let task = makeTask()
                handler.webView(WKWebView(), start: task)
                expect(task.finished).toEventually(beTrue())
                expect(task.receivedData).to(equal(imageData))
                expect(task.error).to(beNil())
                expect(cache.getImageData(at: imageUrl)).to(equal(imageData))
            }

            it("fails the task when the download fails") {
                stubImage(statusCode: 404)
                let cache = MockInAppMessagesCache()
                let handler = OfflineResourceSchemeHandler(imageCache: cache)
                let task = makeTask()
                handler.webView(WKWebView(), start: task)
                expect(task.error).toEventuallyNot(beNil())
                expect(task.finished).to(beFalse())
                expect(cache.hasImageData(at: imageUrl)).to(beFalse())
            }

            it("fails at once for an address that is not http or https") {
                let fileUrl = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("offline-resource.png")
                try? imageData.write(to: fileUrl)
                defer { try? FileManager.default.removeItem(at: fileUrl) }
                let cache = MockInAppMessagesCache()
                let task = makeTask(sourceUrl: fileUrl.absoluteString)
                OfflineResourceSchemeHandler(imageCache: cache).webView(WKWebView(), start: task)
                expect(task.error).toNot(beNil())
                expect(task.receivedData).to(beNil())
                expect(cache.getImageDownloadCount()).to(equal(0))
            }

            it("does not answer a task stopped during the download") {
                stubImage(statusCode: 200)
                let cache = MockInAppMessagesCache()
                let handler = OfflineResourceSchemeHandler(imageCache: cache)
                let task = makeTask()
                let webView = WKWebView()
                handler.webView(webView, start: task)
                handler.webView(webView, stop: task)
                expect(cache.getImageData(at: imageUrl)).toEventually(equal(imageData))
                waitUntil { done in DispatchQueue.main.async { done() } }
                expect(task.callCount).to(equal(0))
            }

            it("shows the image of prepared HTML after the in-app message cleanup emptied the image cache") {
                stubImage(statusCode: 200)
                let cache = MockInAppMessagesCache()
                let preloader = HtmlRenderResourcePreloader(imageCache: cache, fontCache: MockFileCache())
                let config = HtmlNormalizerConfig(makeResourcesOffline: true, ensureCloseButton: false)
                var prepared: NormalizedResult?
                waitUntil(timeout: .seconds(5)) { done in
                    DispatchQueue.global(qos: .utility).async {
                        prepared = preloader.prepareNormalizedHtml(
                            html: "<html><body><img src='\(imageUrl)'></body></html>",
                            config: config
                        )
                        done()
                    }
                }
                let offlineUrl = HtmlNormalizer.encodeOfflineResourceUrl(sourceUrl: imageUrl, type: "image") ?? ""
                expect(prepared?.html).to(contain(offlineUrl))
                expect(cache.hasImageData(at: imageUrl)).to(beTrue())

                cache.deleteImages(except: [])

                let task = makeTask()
                let handler = OfflineResourceSchemeHandler(imageCache: cache)
                handler.webView(WKWebView(), start: task)
                expect(task.finished).toEventually(beTrue())
                expect(task.receivedData).to(equal(imageData))
                expect(task.error).to(beNil())
                // A cleanup between the preload and this check must not drop the block.
                cache.deleteImages(except: [])
                expect(preloader.validate(resources: RenderResources(imageUrls: [imageUrl], fontUrls: []))).to(beTrue())
            }
        }

        it("offline resource encode/decode roundtrip via normalize produces valid cache URLs") {
            let imageUrl = "https://cdn.example.com/roundtrip-test-\(UUID().uuidString).png"
            let html = "<html><body><img src='\(imageUrl)'></body></html>"
            let normalizer = HtmlNormalizer(html)
            let resources = normalizer.collectRenderResources()

            expect(resources.imageUrls).to(contain(imageUrl))

            let result = normalizer.normalize(HtmlNormalizerConfig(
                makeResourcesOffline: true, ensureCloseButton: false
            ))
            guard let normalizedHtml = result.html else {
                fail("Expected normalized HTML")
                return
            }
            expect(normalizedHtml).to(contain("exponea-cache://image/"))
            expect(normalizedHtml).toNot(contain(imageUrl))
        }

        describe("resource collection skips elements that normalization removes") {
            let image = "https://cdn.example.com/removed.png"
            let font = "https://cdn.example.com/removed.woff"
            let styledMarkup = "<img src='\(image)'>" +
                "<div style=\"background-image: url('\(image)')\"></div>" +
                "<style>@font-face { font-family: f; src: url('\(font)'); } " +
                ".a { background-image: url('\(image)'); }</style>"

            func collected(_ html: String) -> [String] {
                let normalizer = HtmlNormalizer(html)
                return normalizer.collectImages() + normalizer.collectFonts()
            }

            it("collects from kept elements") {
                let urls = collected("<html><head></head><body>\(styledMarkup)</body></html>")
                expect(urls).to(contain(image, font))
            }

            it("collects nothing from inside script") {
                let html = "<html><head><script>document.write(\"\(styledMarkup)\")</script></head><body></body></html>"
                expect(collected(html)).to(beEmpty())
            }

            it("collects nothing from inside title") {
                let html = "<html><head><title>\(styledMarkup)</title></head><body></body></html>"
                expect(collected(html)).to(beEmpty())
            }

            it("collects nothing from inside iframe") {
                let html = "<html><head></head><body><iframe>\(styledMarkup)</iframe></body></html>"
                expect(collected(html)).to(beEmpty())
            }

            it("collects nothing from link") {
                let html = "<html><head><link rel='stylesheet' href='\(image)'></head><body></body></html>"
                expect(collected(html)).to(beEmpty())
            }

            it("collects nothing from non-viewport meta") {
                let html = "<html><head><meta property='og:image' content='\(image)'></head><body></body></html>"
                expect(collected(html)).to(beEmpty())
            }

            it("collects nothing from style attributes of removed elements") {
                let style = "style=\"background-image: url('\(image)'); src: url('\(font)')\""
                let html = "<html><head><title \(style)></title><link rel='icon' \(style)>" +
                    "<meta name='description' \(style)><script \(style)></script></head>" +
                    "<body><iframe \(style)></iframe></body></html>"
                expect(collected(html)).to(beEmpty())
            }
        }
    }
}

private final class MockFileCache: FileCacheType {
    @Atomic private var files: [String: Data] = [:]

    func deleteFiles(except: [String]) {
        _files.changeValue { $0 = $0.filter { except.contains($0.key) } }
    }

    func hasFileData(at fileUrl: String) -> Bool {
        files[fileUrl] != nil
    }

    func saveFileData(at fileUrl: String, data: Data) {
        _files.changeValue { $0[fileUrl] = data }
    }

    func getFileData(at fileUrl: String) -> Data? {
        files[fileUrl]
    }

    func clear() {
        _files.changeValue { $0 = [:] }
    }
}

private final class MockURLSchemeTask: NSObject, WKURLSchemeTask {
    let request: URLRequest
    private(set) var receivedData: Data?
    private(set) var finished = false
    private(set) var error: Error?
    private(set) var callCount = 0

    init(request: URLRequest) {
        self.request = request
    }

    func didReceive(_ response: URLResponse) {
        callCount += 1
    }

    func didReceive(_ data: Data) {
        callCount += 1
        receivedData = data
    }

    func didFinish() {
        callCount += 1
        finished = true
    }

    func didFailWithError(_ error: Error) {
        callCount += 1
        self.error = error
    }
}
