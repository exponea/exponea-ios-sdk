//
//  ExponeaNotificationContentServiceSpec.swift
//  ExponeaSDKTests
//
//  Copyright © 2026 Exponea. All rights reserved.
//

import ImageIO
import Quick
import Nimble
import UIKit
import UniformTypeIdentifiers

@testable import ExponeaSDKNotifications

final class ExponeaNotificationContentServiceSpec: QuickSpec {
    override func spec() {
        describe("image display height") {
            let width: CGFloat = 400
            let maxHeight: CGFloat = 450

            it("keeps landscape aspect ratio") {
                let height = ExponeaNotificationContentService.imageDisplayHeight(
                    imageSize: CGSize(width: 2000, height: 1000), containerWidth: width, maxHeight: maxHeight
                )
                expect(height).to(equal(200))
            }

            it("keeps square aspect ratio instead of a landscape frame") {
                let height = ExponeaNotificationContentService.imageDisplayHeight(
                    imageSize: CGSize(width: 1038, height: 1038), containerWidth: width, maxHeight: maxHeight
                )
                expect(height).to(equal(400))
            }

            it("keeps portrait aspect ratio below the cap") {
                let height = ExponeaNotificationContentService.imageDisplayHeight(
                    imageSize: CGSize(width: 1000, height: 1100), containerWidth: width, maxHeight: maxHeight
                )
                expect(height).to(beCloseTo(440, within: 0.001))
            }

            it("caps tall portrait images") {
                let height = ExponeaNotificationContentService.imageDisplayHeight(
                    imageSize: CGSize(width: 1000, height: 1500), containerWidth: width, maxHeight: maxHeight
                )
                expect(height).to(equal(maxHeight))
            }

            it("does not divide by zero for an empty image size") {
                let height = ExponeaNotificationContentService.imageDisplayHeight(
                    imageSize: .zero, containerWidth: width, maxHeight: maxHeight
                )
                expect(height).to(equal(width))
            }
        }

        describe("image view") {
            let maxHeight = UIScreen.main.bounds.height * ExponeaNotificationContentService.maxImageHeightScreenRatio
            var service: ExponeaNotificationContentService!
            var container: UIView!
            var files: [URL] = []

            func writeFile(_ data: Data, fileExtension: String) -> String {
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(fileExtension)
                try? data.write(to: url)
                files.append(url)
                return url.path
            }

            func makeImage(width: CGFloat, height: CGFloat) -> UIImage {
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
                    UIColor.red.setFill()
                    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                }
            }

            func makeGif(width: CGFloat, height: CGFloat) -> Data {
                let data = NSMutableData()
                let destination = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 2, nil)!
                let frame = makeImage(width: width, height: height).cgImage!
                CGImageDestinationAddImage(destination, frame, nil)
                CGImageDestinationAddImage(destination, frame, nil)
                CGImageDestinationFinalize(destination)
                return data as Data
            }

            beforeEach {
                service = ExponeaNotificationContentService()
                container = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 2000))
            }

            afterEach {
                files.forEach { try? FileManager.default.removeItem(at: $0) }
                files = []
            }

            it("caps the height at 60% of the screen height") {
                expect(ExponeaNotificationContentService.maxImageHeightScreenRatio).to(equal(0.6))
            }

            it("shows a landscape PNG at full width with aspect fit") {
                let path = writeFile(makeImage(width: 200, height: 100).pngData()!, fileExtension: "png")
                let height = service.createImageView(on: container, with: path)
                container.layoutIfNeeded()
                expect(height).to(equal(150))
                expect(service.imageView?.contentMode).to(equal(.scaleAspectFit))
                expect(service.imageView?.frame).to(equal(CGRect(x: 0, y: 0, width: 300, height: 150)))
            }

            it("caps a tall PNG so the layout matches the returned height") {
                let path = writeFile(makeImage(width: 100, height: 1000).pngData()!, fileExtension: "png")
                let height = service.createImageView(on: container, with: path)
                container.layoutIfNeeded()
                expect(height).to(beCloseTo(maxHeight, within: 0.001))
                expect(service.imageView?.frame.height).to(beCloseTo(maxHeight, within: 0.5))
                expect(service.imageView?.frame.width).to(equal(300))
            }

            it("follows the laid-out width when it changes") {
                let path = writeFile(makeImage(width: 200, height: 100).pngData()!, fileExtension: "png")
                _ = service.createImageView(on: container, with: path)
                container.frame.size.width = 200
                container.layoutIfNeeded()
                expect(service.imageView?.frame.height).to(equal(100))
            }

            it("never grows taller than its container") {
                let path = writeFile(makeImage(width: 100, height: 100).pngData()!, fileExtension: "png")
                _ = service.createImageView(on: container, with: path)
                container.frame.size.height = 120
                container.layoutIfNeeded()
                expect(service.imageView?.frame).to(equal(CGRect(x: 0, y: 0, width: 300, height: 120)))
            }

            it("shows an animated GIF") {
                let path = writeFile(makeGif(width: 100, height: 100), fileExtension: "gif")
                let height = service.createImageView(on: container, with: path)
                expect(height).to(equal(300))
                expect(service.imageView?.image?.images?.count).to(equal(2))
            }

            it("adds no image view for a broken file") {
                let path = writeFile(Data([0x00, 0x01, 0x02, 0x03]), fileExtension: "png")
                expect(service.createImageView(on: container, with: path)).to(beNil())
                expect(service.imageView).to(beNil())
                expect(container.subviews).to(beEmpty())
            }

            it("removes the previous image view") {
                let path = writeFile(makeImage(width: 200, height: 100).pngData()!, fileExtension: "png")
                _ = service.createImageView(on: container, with: path)
                service.removeImage()
                _ = service.createImageView(on: container, with: path)
                expect(container.subviews.count).to(equal(1))
                expect(service.imageView?.superview).to(be(container))
            }
        }
    }
}
