---
title: Notification extensions for iOS SDK
slug: ios-sdk-notification-extensions
category:
  uri: /branches/2/categories/guides/Developers
parent:
  uri: ios-sdk-push-notifications
content:
  excerpt: >-
    Configure application extensions required for certain push notification
    features in the iOS SDK.
---

To enable certain notification features supported by the iOS SDK, you must add either one or both of the following extensions to your application:

- A [notification service extension](https://developer.apple.com/documentation/usernotifications/unnotificationserviceextension) — this type of extension lets you customize the content of a push notification before it's displayed to the user.
- A [notification content extension](https://developer.apple.com/documentation/usernotificationsui/unnotificationcontentextension) - this type of extension lets you customize the way a push notification is presented to the user.

Both extension types require the Exponea Notification Service included in the SDK.

This page describes the steps to create an extension of either type. Make sure to follow the steps for each extension.

## Step 1: Create the extension

Navigate to **File** > **New** > **Target** in Xcode and select the extension type (**Notification Service Extension** or **Notification Content Extension**).

![Create new notification extension in Xcode](https://raw.githubusercontent.com/exponea/exponea-ios-sdk/main/Documentation/images/extension1.png)

> ❗️
>
>  Ensure the **iOS Deployment Target** of your extension matches your main app (minimum **iOS 15.0**).


## Step 2: Configure dependencies

Both extension types require a dependency on `ExponeaSDK-Notifications` so they can import `ExponeaNotificationService`, plus Apple's own notification frameworks.

Use the same dependency manager for the extensions as for your main app. Swift Package Manager is the recommended method. After adding the dependency, complete the [Apple notification frameworks](#apple-notification-frameworks) section.

> 🚧 5.1.0 is the last SDK version on CocoaPods
>
> CocoaPods trunk became read-only on December 2, 2026, so 5.1.0 is the last SDK version available on CocoaPods. Later versions, including bug fixes and security fixes, are available only through Swift Package Manager.
>
> To move your app and its extensions, follow [Migrate from CocoaPods to Swift Package Manager](https://documentation.bloomreach.com/engagement/docs/ios-sdk-setup#migrate-from-cocoapods-to-swift-package-manager).

### Swift Package Manager

`ExponeaSDK-Notifications` is a product of the same package as `ExponeaSDK`. If you haven't added the package to your project yet, follow [Install with Swift Package Manager](https://documentation.bloomreach.com/engagement/docs/ios-sdk-setup#install-with-swift-package-manager) first.

1. In your Xcode project, navigate to your app extension target's settings.
2. On the **General** tab, in the **Frameworks, Libraries, and Embedded Content** section, click on **+** and add `ExponeaSDK-Notifications`.

### CocoaPods (last version: 5.1.0)

1. Add the following to the `Podfile` in the root folder of your Xcode project:
   ```
   target 'YourAppExtensionTarget' do
     pod 'ExponeaSDK-Notifications', '5.1.0'
   end
   ```
   (Replace `YourAppExtensionTarget` with your app extension target's name)
2. In a terminal window, navigate to your Xcode project folder and run the following command:
   ```
   pod install
   ```
3. Reopen the file `HelloWorld.xcworkspace`, located in your project folder, in Xcode.

Use the same version of `ExponeaSDK-Notifications` as `ExponeaSDK` in your main app.

### Apple notification frameworks

Both extension types use Apple's notification frameworks, but they aren't linked the same way:

| Framework | Used by | Linked automatically? |
| --- | --- | --- |
| `UserNotifications.framework` | Both extension types | Yes. Both extensions use its types concretely, so the compiler links it for you. |
| `UserNotificationsUI.framework` | Content extension only | **No.** Add it explicitly. |

If you created the target with Xcode's **File** > **New** > **Target** template, Xcode already added both frameworks, so you can skip this section. To verify, open the extension target's **Build Phases > Link Binary With Libraries**.

If you created the content extension target any other way, add `UserNotificationsUI.framework` yourself. Examples include project generators such as XcodeGen or Tuist, and editing the project file by hand.

> ❗️
>
> A content extension uses `UserNotificationsUI` only by conforming to the `UNNotificationContentExtension` protocol. That conformance isn't enough for the linker to include the framework, even though the source file imports it. The build still succeeds, so nothing warns you.
>
> To check a built extension:
> ```bash
> otool -L "path/to/YourContentExtension.appex/YourContentExtension" | grep UserNotificationsUI
> ```
> If that prints nothing, the framework isn't linked. The SDK's [ExampleNotificationContent](https://github.com/exponea/exponea-ios-sdk/tree/main/ExponeaSDK/ExampleNotificationContent) target links it, so compare your target with it if you're unsure.
>
> Without this framework, an expanded notification has an empty content area, no image, and no action buttons. These symptoms look identical to a payload or category problem, so link the framework before you investigate those.

## Step 3: Implement the extension

#### Notification service extension

This type of extension lets you customize the content of a push notification before it's displayed to the user.

Navigate to the extension's target, and on the **Signing & Capabilities** tab, add the **App Groups** capability, selecting the same group you used for your main app.

Open `NotificationService.swift` and replace its contents with the code below to call the `ExponeaNotificationService`'s methods for processing notifications and handling timeouts.

``` swift
import UserNotifications
import ExponeaSDKNotifications

class NotificationService: UNNotificationServiceExtension {
    let exponeaService = ExponeaNotificationService(
        appGroup: "YOUR_APP_GROUP"
    )

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        exponeaService.process(request: request, contentHandler: contentHandler)
    }

    override func serviceExtensionTimeWillExpire() {
        exponeaService.serviceExtensionTimeWillExpire()
    }
}
```

> ❗️
>
> If you manage dependencies with CocoaPods or Swift Package Manager, you must use `import ExponeaSDK_Notifications` instead of `import ExponeaSDKNotifications` in the code above.

> 📘
>
> Refer to [ExampleNotificationService](https://github.com/exponea/exponea-ios-sdk/tree/main/ExponeaSDK/ExampleNotificationService) in the [Example app for iOS SDK](https://documentation.bloomreach.com/engagement/docs/ios-sdk-example-app) for a reference implementation.

#### Notification content extension

This type of extension lets you customize the way a push notification is presented to the user.

A default storyboard file, `MainInterface.storyboard`, will be created. Delete it, you won't need it.

You'll now modify the default view controller implementation.

The service extension you created in the previous step will change the notification `categoryIdentifier` to `EXPONEA_ACTIONABLE`. You must configure the content extension to display push notifications with that category.

Open `Info.plist` in the content extension group.

- Under `NSExtension` > `NSExtensionAttributes`:
  - Set `UNNotificationExtensionCategory` to `EXPONEA_ACTIONABLE`.
- Under `NSExtension`:
  - Remove `NSExtensionMainStoryboard`.
  - Add `NSExtensionPrincipalClass` and set its value to your view controller class, for example, `TestingPushContentExtension.NotificationViewController`.

![Configure notification content extension in Xcode](https://raw.githubusercontent.com/exponea/exponea-ios-sdk/main/Documentation/images/extension3.png)

Notice the parameter `UNNotificationExtensionInitialContentSizeRatio` (with the default value 1). It specifies the ratio between the width and height of the content in the push notification. By default, the content is as high as it is wide. This setting is not part of the SDK but can cause unwanted blank space when no image is present. Change this value to 0 if you want the height to be dynamic (it will scale to the correct height if an image is present, but there will be no blank space if there is not).

Open `NotificationViewController.swift` and replace its contents with the code below so it forwards the notification to `ExponeaNotificationContentService`, which will render the rich notification.

```swift
import UIKit
import UserNotifications
import UserNotificationsUI
import ExponeaSDKNotifications

class NotificationViewController: UIViewController, UNNotificationContentExtension {
    let exponeaService = ExponeaNotificationContentService()

    func didReceive(_ notification: UNNotification) {
        exponeaService.didReceive(notification, context: extensionContext, viewController: self)
    }
}
```

> ❗️
>
> If you manage dependencies with CocoaPods or Swift Package Manager, you must use `import ExponeaSDK_Notifications` instead of ``import ExponeaSDKNotifications`` in the code above.

> 📘
>
> For a reference implementation, see [ExampleNotificationContent](https://github.com/exponea/exponea-ios-sdk/tree/main/ExponeaSDK/ExampleNotificationContent) in the [Example app for iOS SDK](https://documentation.bloomreach.com/engagement/docs/ios-sdk-example-app).

## Step 4: Verify the extensions are embedded in your app

An extension runs only if it's bundled inside the host app. Xcode embeds it when you add the target through its template. Confirm that it's embedded, especially if the project file is generated or was edited manually.

In Xcode, select your **app** target, open **Build Phases**, and check that **Embed Foundation Extensions** (**Embed App Extensions** in older Xcode versions) lists both `.appex` bundles.

To confirm against the installed build, run the app on a simulator, then run:

```bash
APP=$(xcrun simctl get_app_container booted YOUR.APP.BUNDLE.ID app) \
  && ls "$APP/PlugIns"
```

Keep the `&&`. Without it, a wrong bundle ID or an app that isn't installed leaves the path empty, and the command becomes `ls /PlugIns`. The resulting `No such file or directory` error then looks like the extensions are missing, when the lookup failed.

Both extensions should be listed, for example:

```
YourAppNotificationContentExtension.appex
YourAppNotificationServiceExtension.appex
```

> ❗️
>
> If the content extension is missing from `PlugIns`, iOS has nothing to launch. Action buttons don't appear, and Xcode never logs or stops at breakpoints inside `NotificationViewController`. To check, run the app, long-press a notification, then select **Debug > Attach to Process** in Xcode. If the list shows the service extension but not the content extension, the content extension isn't installed.

## Projects generated by XcodeGen, Tuist, or similar tools

If your Xcode project is generated from a manifest instead of maintained by hand, Xcode discards **changes made in its UI the next time you regenerate the project**. Declare every setting below in the manifest.

For each extension target, declare:

- The `ExponeaSDK-Notifications` dependency
- `UserNotificationsUI.framework` for the content extension
- The `Info.plist` keys from Step 3, including `UNNotificationExtensionCategory` and `NSExtensionPrincipalClass`

`UserNotifications.framework` links itself, so you don't need to declare it (see Step 2).

On each **app** target, also declare both extension targets as dependencies, so they're embedded.

An XcodeGen example:

```yaml
targets:
  YourAppNotificationServiceExtension:
    type: app-extension
    platform: iOS
    sources: Extensions/NotificationServiceExtension
    dependencies:
      - package: ExponeaSDK
        product: ExponeaSDK-Notifications

  YourAppNotificationContentExtension:
    type: app-extension
    platform: iOS
    sources:
      - path: Extensions/NotificationContentExtension
        excludes:
          - MainInterface.storyboard
    dependencies:
      - package: ExponeaSDK
        product: ExponeaSDK-Notifications
      - sdk: UserNotificationsUI.framework

  YourApp:
    type: application
    platform: iOS
    dependencies:
      - target: YourAppNotificationServiceExtension
      - target: YourAppNotificationContentExtension
```

XcodeGen automatically embeds an `app-extension` dependency of an `application` target, so you don't need an `embed` flag. After changing the manifest:

1. Regenerate the project.
2. Clean the build folder.
3. Delete the app from the device or simulator.
4. Reinstall the app.

> ❗️
>
> If several app targets share one content extension source folder, keep `NSExtensionPrincipalClass` as `$(PRODUCT_MODULE_NAME).NotificationViewController`. Don't hardcode a specific module name, because it breaks every target whose module name differs.

## Troubleshooting: action buttons don't appear

Work through these checks in order. Each of these issues prevents the buttons from rendering on its own.

1. **Is the content extension installed?** Check `PlugIns` as described in Step 4. This is the most common cause in generated projects.
2. **Is `UserNotificationsUI.framework` linked?** Run the `otool -L` check from Step 2 against the built `.appex`. The framework isn't linked automatically, and a content extension without it displays an empty content area.
3. **Did you delete `MainInterface.storyboard`?** Delete the file and remove `NSExtensionMainStoryboard` from `Info.plist`. If the key remains, iOS loads the storyboard and ignores `NSExtensionPrincipalClass`.
4. **Does `UNNotificationExtensionCategory` read exactly `EXPONEA_ACTIONABLE`?** Check the built `Info.plist` as well as the **Info** tab in Xcode:
   ```bash
   plutil -p "path/to/YourExtension.appex/Info.plist"
   ```
5. **Does `NSExtensionPrincipalClass` resolve?** It must be `<module name>.NotificationViewController`, where the module name matches the `Product Module Name` of the extension target.
6. **Does the service extension set the category?** Log `content.categoryIdentifier` in your content handler. The logged value should be `EXPONEA_ACTIONABLE`.

If the log line never prints, the content handler isn't being called. First, check that the push payload contains `"mutable-content": 1` inside `aps`. Without it, iOS doesn't run the service extension at all. It's easy to miss in a hand-written payload sent with `xcrun simctl push`.

Then, check that `ExponeaNotificationService` is initialized with a valid App Group and that the value resolves at runtime. Inside an extension, `Bundle.main` reads the extension's own `Info.plist`, not the app's, so the key must be present there.

> 📘
>
> Extensions run in their own processes, so their `os_log` output doesn't appear in the Xcode console when the debugger is attached to the app. To see it, open Console.app, select the device, and enable **Action > Include Info Messages**. On a simulator, run:
> ```bash
> xcrun simctl spawn booted log stream --level debug --predicate 'subsystem == "your.subsystem"'
> ```
