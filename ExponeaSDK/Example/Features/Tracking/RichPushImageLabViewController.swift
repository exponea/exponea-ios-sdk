//
//  RichPushImageLabViewController.swift
//  Example
//
//  Copyright © 2026 Exponea. All rights reserved.
//

import ExponeaSDK
import UIKit
import UserNotifications

/// Schedules local notifications that the notification content extension renders,
/// so rich push image layout can be checked without a backend or APNs.
/// Long-press the delivered notification, or pull its banner down, to see the expanded view.
final class RichPushImageLabViewController: UIViewController {

    private struct Shape {
        let title: String
        let pixelSize: CGSize
    }

    private let shapes: [Shape] = [
        Shape(title: "Portrait 2:3", pixelSize: CGSize(width: 1000, height: 1500)),
        Shape(title: "Portrait 4:5", pixelSize: CGSize(width: 1080, height: 1350)),
        Shape(title: "Square 1:1", pixelSize: CGSize(width: 1038, height: 1038)),
        Shape(title: "Landscape 2:1", pixelSize: CGSize(width: 2000, height: 1000)),
        Shape(title: "Tall 1:3", pixelSize: CGSize(width: 600, height: 1800))
    ]

    private let stack = UIStackView()
    private let urlField = UITextField()
    private let delayControl = UISegmentedControl(items: ["Now", "5 s"])
    private let statusLabel = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Rich Push Images"
        view.backgroundColor = .systemBackground
        configureLayout()
    }

    // MARK: - Layout

    private func configureLayout() {
        let scrollView = UIScrollView()
        scrollView.keyboardDismissMode = .interactive
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -16)
        ])

        let info = UILabel()
        info.numberOfLines = 0
        info.font = .preferredFont(forTextStyle: .footnote)
        info.textColor = .secondaryLabel
        info.text = "Each image has a coloured bar on every edge: red top, blue bottom, green left, orange right. "
            + "In the expanded notification, all four bars must be visible (nothing cropped) "
            + "and the image must touch both side edges (no empty bands). "
            + "Only images taller than 60% of the screen are scaled down, with empty space at the sides. "
            + "Taps on these notifications are not tracked. "
            + "Choose \"5 s\" to lock the device or leave the app before delivery."
        stack.addArrangedSubview(info)

        delayControl.selectedSegmentIndex = 0
        stack.addArrangedSubview(delayControl)

        stack.addArrangedSubview(makeButton(title: "Request notification permission", action: #selector(requestPermission)))

        for (index, shape) in shapes.enumerated() {
            let button = makeButton(
                title: "\(shape.title) (\(Int(shape.pixelSize.width))x\(Int(shape.pixelSize.height)))",
                action: #selector(sendShape(_:))
            )
            button.tag = index
            stack.addArrangedSubview(button)
        }

        urlField.placeholder = "https://... (image URL)"
        urlField.borderStyle = .roundedRect
        urlField.keyboardType = .URL
        urlField.autocapitalizationType = .none
        urlField.autocorrectionType = .no
        stack.addArrangedSubview(urlField)
        stack.addArrangedSubview(makeButton(title: "Send image from URL", action: #selector(sendFromUrl)))

        statusLabel.numberOfLines = 0
        statusLabel.font = .preferredFont(forTextStyle: .footnote)
        stack.addArrangedSubview(statusLabel)
    }

    private func makeButton(title: String, action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.contentHorizontalAlignment = .leading
        button.addTarget(self, action: action, for: .touchUpInside)
        return button
    }

    // MARK: - Actions

    @objc private func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            DispatchQueue.main.async {
                self.setStatus(granted ? "Permission granted" : "Permission denied \(error?.localizedDescription ?? "")")
            }
        }
    }

    @objc private func sendShape(_ sender: UIButton) {
        let shape = shapes[sender.tag]
        guard let data = Self.makeTestImage(pixelSize: shape.pixelSize).pngData() else {
            setStatus("Unable to render test image")
            return
        }
        schedule(title: shape.title, imageData: data, fileExtension: "png")
    }

    @objc private func sendFromUrl() {
        guard let text = urlField.text?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: text) else {
            setStatus("Invalid URL")
            return
        }
        setStatus("Downloading...")
        URLSession.shared.dataTask(with: url) { data, _, error in
            DispatchQueue.main.async {
                guard let data = data, UIImage(data: data) != nil else {
                    self.setStatus("Download failed \(error?.localizedDescription ?? "")")
                    return
                }
                // Matches the service extension: GIF and animated WebP are saved with the .gif extension.
                let isAnimated = data.isGif || data.isExtendedWebP
                self.schedule(title: url.lastPathComponent, imageData: data, fileExtension: isAnimated ? "gif" : "png")
            }
        }.resume()
    }

    // MARK: - Notification

    private func schedule(title: String, imageData: Data, fileExtension: String) {
        let fileUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(fileExtension)
        do {
            try imageData.write(to: fileUrl)
            // The system moves the file into its own store when the attachment is created.
            let attachment = try UNNotificationAttachment(identifier: "image", url: fileUrl, options: nil)
            let content = UNMutableNotificationContent()
            content.title = "Rich push image: \(title)"
            content.body = "Long-press or pull down to expand, then check the edge bars and side edges."
            content.categoryIdentifier = "EXPONEA_ACTIONABLE"
            // Marks the notification as Exponea's so the content extension renders it;
            // no tracking consent so tapping it does not track a push click to the project.
            content.userInfo = ["source": "xnpe_platform", "has_tracking_consent": false]
            content.attachments = [attachment]

            let delay: TimeInterval = delayControl.selectedSegmentIndex == 0 ? 1 : 5
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)
            UNUserNotificationCenter.current().add(request) { error in
                DispatchQueue.main.async {
                    self.setStatus(error.map { "Scheduling failed \($0.localizedDescription)" }
                        ?? "Scheduled \(title) in \(Int(delay)) s")
                }
            }
        } catch {
            setStatus("Attachment failed \(error.localizedDescription)")
        }
    }

    private func setStatus(_ text: String) {
        statusLabel.text = text
    }

    // MARK: - Test image

    static func makeTestImage(pixelSize: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: pixelSize, format: format).image { context in
            let width = pixelSize.width
            let height = pixelSize.height
            let bar = max(20, min(width, height) * 0.06)
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: pixelSize))
            UIColor.systemRed.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: bar))
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: height - bar, width: width, height: bar))
            UIColor.systemGreen.setFill()
            context.fill(CGRect(x: 0, y: 0, width: bar, height: height))
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: width - bar, y: 0, width: bar, height: height))

            let label = "\(Int(width))x\(Int(height))" as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: min(width, height) * 0.1),
                .foregroundColor: UIColor.white
            ]
            let labelSize = label.size(withAttributes: attributes)
            label.draw(
                at: CGPoint(x: (width - labelSize.width) / 2, y: (height - labelSize.height) / 2),
                withAttributes: attributes
            )
        }
    }
}
