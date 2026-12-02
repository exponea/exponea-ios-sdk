//
//  ExponeaNotificationContentService.swift
//  ExponeaSDK
//
//  Created by Dominik Hadl on 06/12/2018.
//  Copyright © 2018 Exponea. All rights reserved.
//

import Foundation
import UserNotifications
import UserNotificationsUI
#if canImport(ExponeaSDKShared)
import ExponeaSDKShared
#endif

public class ExponeaNotificationContentService {

    private let decoder: JSONDecoder = JSONDecoder.snakeCase

    private var attachmentUrl: URL?
    private(set) var imageView: UIImageView?
    weak private var context: NSExtensionContext?

    public init() { }

    deinit {
        attachmentUrl?.stopAccessingSecurityScopedResource()
    }

    public func didReceive(_ notification: UNNotification,
                           context: NSExtensionContext?,
                           viewController: UIViewController) {
        guard Exponea.isExponeaNotification(userInfo: notification.request.content.userInfo) else {
            Exponea.logger.log(.verbose, message: "Skipping non-Exponea notification")
            return
        }
        createActions(notification: notification, context: context)
        let hadImage = imageView != nil
        removeImage()
        if let first = notification.request.content.attachments.first,
           first.url.startAccessingSecurityScopedResource() {
            attachmentUrl = first.url
            self.context = context
            // Height 0 when the image fails to load, instead of the blank area of the initial content size ratio.
            let imageHeight = createImageView(on: viewController.view, with: first.url.path) ?? 0
            viewController.preferredContentSize = CGSize(width: 0, height: imageHeight)
        } else if hadImage {
            viewController.preferredContentSize = CGSize(width: 0, height: 0)
        }
    }

    /// iOS calls `didReceive` again for each new notification in the same thread while the extension is visible,
    /// so the previous image is removed before the new one is added.
    func removeImage() {
        imageView?.removeFromSuperview()
        imageView = nil
        attachmentUrl?.stopAccessingSecurityScopedResource()
        attachmentUrl = nil
    }

    private func createActions(notification: UNNotification, context: NSExtensionContext?) {
        guard let context = context,
              let actionsObject = notification.request.content.userInfo["actions"],
              let data = try? JSONSerialization.data(withJSONObject: actionsObject, options: []),
              let actions = try? decoder.decode([ExponeaNotificationAction].self, from: data) else {
            return
        }
        context.notificationActions = []
        for (index, action) in actions.enumerated() {
            context.notificationActions.append(
                ExponeaNotificationAction.createNotificationAction(
                    type: action.action,
                    title: action.title,
                    index: index
                )
            )
        }
    }

    /// Returns the rendered image height, or nil when no image view was added.
    func createImageView(on view: UIView, with imagePath: String) -> CGFloat? {
        let url = URL(fileURLWithPath: imagePath)
        guard let data = try? Data(contentsOf: url) else {
            Exponea.logger.log(.warning, message: "Unable to load image contents \(imagePath)")
            return nil
        }
        let isAnimated = data.isGif || data.isExtendedWebP
        let screen = view.window?.screen ?? UIScreen.main
        let maxPixelSize = Int(screen.bounds.width * screen.scale)
        guard let image = (isAnimated ? UIImage.gif(data: data, maxPixelSize: maxPixelSize) : nil)
                ?? UIImage(data: data) else {
            Exponea.logger.log(.warning, message: "Unable to load image contents \(imagePath)")
            return nil
        }
        let imageView = UIImageView(image: image)
        // Aspect fit so tall images are letterboxed when capped instead of cropped.
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.translatesAutoresizingMaskIntoConstraints = false
        imageView.addGestureRecognizer(UITapGestureRecognizer(
            target: self,
            action: #selector(self.imageTapped(gesture:))
        ))
        imageView.isUserInteractionEnabled = true
        view.addSubview(imageView)
        self.imageView = imageView

        let containerWidth = view.bounds.width > 0 ? view.bounds.width : screen.bounds.width
        let maxHeight = screen.bounds.height * Self.maxImageHeightScreenRatio
        let displayHeight = Self.imageDisplayHeight(
            imageSize: image.size,
            containerWidth: containerWidth,
            maxHeight: maxHeight
        )

        // Aspect below required so the cap wins; the height follows the laid-out width, including rotation.
        let preferredHeight = image.size.width > 0 && image.size.height > 0
            ? imageView.heightAnchor.constraint(
                equalTo: imageView.widthAnchor,
                multiplier: image.size.height / image.size.width
            )
            : imageView.heightAnchor.constraint(equalToConstant: displayHeight)
        preferredHeight.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            imageView.topAnchor.constraint(equalTo: view.topAnchor),
            imageView.heightAnchor.constraint(lessThanOrEqualToConstant: maxHeight),
            // preferredContentSize uses the width at didReceive; never grow past it, aspect fit shrinks instead.
            imageView.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor),
            preferredHeight
        ])

        return displayHeight
    }

    /// Lets square and 4:5 images render at full width on Face ID iPhones.
    static let maxImageHeightScreenRatio: CGFloat = 0.6

    /// Height that shows the whole image at full container width, capped at `maxHeight`.
    static func imageDisplayHeight(imageSize: CGSize, containerWidth: CGFloat, maxHeight: CGFloat) -> CGFloat {
        guard imageSize.width > 0, imageSize.height > 0, containerWidth > 0 else {
            return max(0, min(containerWidth, maxHeight))
        }
        let naturalHeight = containerWidth * imageSize.height / imageSize.width
        return min(naturalHeight, maxHeight)
    }

    @objc
    public func imageTapped(gesture: UITapGestureRecognizer) {
        context?.performNotificationDefaultAction()
    }
}
