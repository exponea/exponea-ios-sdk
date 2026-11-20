---
title: Release notes for iOS SDK
slug: ios-sdk-release-notes
category:
  uri: /branches/2/categories/guides/Developers
parent:
  uri: ios-sdk
content:
  excerpt: Exponea iOS SDK release notes
---

> 📘
>
> Refer to the [SDK version update guide for iOS SDK](https://documentation.bloomreach.com/engagement/docs/ios-sdk-version-update) for details on updating to the next major version.

## Release Notes for 5.1.0
#### November 16, 2026
* Added:
  * Adds `Configuration.prewarmInAppContentBlocks` (default `true`) to control whether the SDK prepares in-app content block web views on the main thread before content renders. Consider setting it to `false` if your app shows a placeholder on its first screen or you notice a slower launch on older devices.
  * Adds `StaticInAppContentBlockView.publicHeightUpdate` to observe content block height changes without creating a web view.
  * Makes `AppInboxDetailViewController.messageImage` public, so developers can hide it or replace the message image.

* Changed:
  * Stops in-app content block placeholders from creating a web view until they have content, and limits the startup prewarm to cases where content blocks rendered recently, on first launch, or after a prefetch that finds content.
  * Hides the default App Inbox button when calling `stopIntegration()`, and shows it again on the next `getAppInboxButton()` call after the SDK is initialized again.
  * Replaces the example app with a redesigned SwiftUI app.
  * Makes Swift Package Manager the only recommended way to install the SDK. CocoaPods trunk becomes read-only on December 2, 2026, so the last SDK version released before that date is the last one on CocoaPods. Later versions, including bug fixes and security fixes, are available only through Swift Package Manager.
  * Adds steps to the setup guide for migrating from CocoaPods to Swift Package Manager, including notification extension targets.
  * Updates the CocoaPods steps with the `post_install` block that Xcode 27 needs, and corrects the SwiftSoup version limit to 2.11.3.
  * Documents animated GIF support in rich push notifications, available in SDK 4.3.0 and later. iOS limits notification attachments to 10 MB.

* Fixed:
  * Fixes `getSegments()` never calling its callback when the backend returns an empty response or leaves out the requested category, and fixes customer ID linking failing before a segments fetch.
  * Fixes SDK calls made before `configure()` being lost during the post-init replay, and a crash when a deferred action opened a deep link off the main thread.
  * Fixes push notification delegate callbacks being called off the main thread.
  * Fixes in-app message custom fonts falling back to the system font when the app registers a font with the same PostScript name.
  * Fixes the App Inbox detail image covering the message content, and a memory leak in animated App Inbox images.
  * Fixes the UI freezing while App Inbox loads images, and a race when marking App Inbox messages as read.
  * Fixes `SFSafariViewController` being created and presented off the main thread when the default `onActionClickedSafari` callback runs on a background thread in in-app content blocks and carousels. This can happen when a custom callback forwards to the default behavior after an asynchronous step.
  * Fixes `StaticInAppContentBlockView` rendering 20pt taller than its content (introduced in 4.3.0), ensuring `heightCompletion` reports the accurate content height.

## Release Notes for 5.0.0
#### September 17, 2026
* Added:
  * Adds `Exponea.shared.inAppContentBlocksController` for runtime in-app content block control with `prefetch`, `invalidate` (eager/lazy), and `availability` APIs.
  * Adopts the UIScene lifecycle for universal links with `ExponeaSceneDelegate`, `handleUniversalLink`, and `UrlOpener` scene-delivery fixes.

* Changed:
  * Raises the minimum iOS deployment target to 15.0 for Xcode 27 compatibility.

* Fixed:
  * Fixes stale in-app content block content being served after `invalidatePlaceholders()` when placeholders were originally fetched as part of a larger batch.
  * Fixes `invalidate()` resolving with stale content when a concurrent fetch completed after the invalidation was applied.
  * Fixes in-app messages configured to display on app load being silently skipped when session processing runs before the SDK marks the app as foreground.
  * Fixes incorrect in-app message height when the message image loads after the initial layout.
  * Fixes a crash and non-animating rendering for animated GIF/WebP images in legacy in-app messages.

## Release Notes for 4.3.0
#### August 12, 2026
* Added:
  * Adds conditional revalidation (`ETag`) for in-app content blocks, so unchanged content isn't re-downloaded after the cache expires.
  * Adds `StaticInAppContentBlockView.load()` to refresh a placeholder only when needed, while `reload()` still forces a full refresh.
  * Documents `Exponea.shared.customerCookie` and adds a troubleshooting note for the close button position change in rich-style in-app messages.
* Changed:
  * Moves the rich in-app message close button to a consistent top-right position across all layouts.
  * Defaults the close button background to semi-transparent white instead of fully transparent when no color is set.
  * Falls back to a black system close icon with a 40×40 pt tap target when no custom icon is set.
  * Deprecates `trackPushToken(_ token: String?)` in favor of a new non-optional `trackPushToken(_ token: String)`.
  * Improves how in-app messages and content blocks render HTML and offline images, reducing processing time and memory use.
  * Prevents cache collisions between apps and resource types by including the app ID in cached file names.
  * Smooths out a brief flicker when a content block carousel first loads.
  * Updates product naming in the documentation, and provides clearer troubleshooting examples.
* Fixed:
  * Fixes animated GIFs and WebP images not animating in push notifications.
  * Fixes the `flushData` and `anonymize` completion callbacks not always triggering on the main thread.
  * Fixes a memory leak and a main-thread network call in rich in-app message image loading.
  * Fixes duplicate `notification_state` events when using the `everyLaunch` tracking frequency.
  * Fixes a missed `notification_state` baseline update after the first push token registration, which could cause a duplicate event.
  * Fixes a rare case where an outdated web page load could overwrite the height of a newer one in content blocks.
  * Fixes a main-thread network call used as an App Inbox image fallback.


## Release Notes for 4.2.0
#### June 04, 2026
* Added:
  * Tracks `notification_state` based on notification permission status. The `valid` flag and `description` now reflect the OS-reported authorization status directly, independent of `requirePushAuthorization`.
  * Detects push notification permission state changes (granted ↔ revoked) and emits a fresh `notification_state` event regardless of the configured `tokenTrackFrequency`.
  * Adds `application_id` to the push notification self-check request, enabling correct routing in multi-mobile-app projects.
  * Automatically re-tracks `notification_state` after 30 days to keep customer profiles within the backend validity window.
  * Adds the `regenerateDeviceIdOnAnonymize` configuration flag (opt-in, default `false`). When enabled, `anonymize()` regenerates the local `device_id` so the new customer profile can't be linked to the previous one through the device identifier. The default behavior preserves `device_id` across `anonymize()`, unchanged from 4.1.0.
  * Adds calendar-day semantics for the `.daily` token tracking frequency, so the daily refresh runs once per local calendar day instead of once per rolling 24 hours.
  * Persists the APNs push token across SDK initialization and process crashes through a crash-survivable buffer.
  * Adds a device snapshot (SDK version, OS version, app version, and device model) to `notification_state` events.
  * Adds an `anonymize(exponeaIntegrationType:exponeaProjectMapping:completion:)` overload with a main-thread
  completion callback invoked once the pre-anonymize flush and teardown finish.
* Fixed:
  * Fixes the `notification_state` event not being tracked when push notification permission is re-granted after being revoked within the same SDK lifetime (for example, the user opens Settings, revokes permission, re-grants it, and returns to the app).
  * Fixes a contradictory `notification_state` payload (`valid=true` paired with `Permission denied`) emitted by `anonymize()` and `stopIntegration()` when `requirePushAuthorization` was disabled but the OS denied delivery.


## Release Notes for 4.1.0
#### May 06, 2026
* Added:
  * Adds `onActionClickedSafari` callback to `InAppContentBlockCallbackType` and `DefaultContentBlockCarouselCallback` for opening browser actions in an in-app `SFSafariViewController`.
  * Extends `DefaultContentBlockCarouselCallback` with `onMessagesChanged(count:messages:)` and adds `index`/`count` parameters to `onMessageShown`. The `behaviourCallback` initializer parameter on `CarouselInAppContentBlockView` now passes the custom callback.
  * Adds `skipNativeRendering` flag to `StaticInAppContentBlockView` for hosts that render the HTML payload outside the SDK.
  * Optimizes in-app content block loading with batched personalization requests for static placeholders, in-flight fetch deduplication for carousels, and on-disk image cache reuse during image validation.
  * Replaces the fixed-delay height measurement in `WKWebViewHeightCalculator` with a mutation-observer-driven JavaScript bridge for faster and more responsive carousel and static block height updates.
* Fixed:
  * Fixes memory leaks in `CarouselInAppContentBlockView` caused by strong references in the compositional layout provider, foreground/background notification observers, and cell touch/release callbacks. `release()` now correctly cancels Combine subscriptions.
  * Fixes blank carousel and static content blocks after iOS terminates the `WKWebView` WebContent process while the app is backgrounded, by adding `webViewWebContentProcessDidTerminate` recovery in both the carousel cell and the height calculator.
  * Fixes an infinite carousel reload loop when unrelated placeholders' messages were past their TTL. The expiration check is now scoped to the placeholder being loaded.
  * Fixes carousel cold-paint flicker and scroll-position jump when the eligible message set is unchanged between the initial and full load phases.
  * Fixes race conditions in concurrent carousel loads by introducing per-placeholder validation tokens. Prevents data corruption during personalized message updates by mutating `inAppContentBlockMessages` by id instead of by index.


## Release Notes for 4.0.1
#### April 15, 2026
* Fixed:
  * Fixes CocoaPods compilation error.


## Release Notes for 4.0.0
#### April 14, 2026
* Added:
  * Adds support for {user.dh} event streams integration with optional SDK auth token authorization.
* Fixed:
  * Fixes thread-safety issues in Logger and CrashManager, and adds missing log truncation.


## Release Notes for 3.11.0
#### March 11, 2026
* Fixed:
  * Fixed tracking of notification_state events when appVersion or applicationId changes.
  * Disabled custom event logging for telemetry.


## Release Notes for 3.10.0
#### February 24, 2026
* Added:
  * Updates Example App's and their extensions bundle IDs.
  * Updates Example App to handle App Links with the new domain.
  * Clears device ID when calling stopIntegration() or clearLocalCustomerData().
  * Updates documentation page titles with "iOS SDK" reference for improved searchability and navigation.
* Fixed:
  * Fixes tokenTrackFrequency method invocation.
  * Fixes in-app message dismissal when user taps outside the dialog.


## Release Notes for 3.9.0
#### November 19, 2025
* Added:
  * Documents [major push notification updates](https://documentation.bloomreach.com/engagement/docs/ios-sdk-version-update): notification_state event as a new token tracking method, Application ID configuration, and migration requirements for the Multiple mobile apps feature.
* Fixed:
  * Fixes crash that occurs when in app message has 3 buttons.
  * Fixes incorrect push notification's image aspect ratio.
  * Fixes crash on wrappers when in app message with stop integration action is called.


## Release Notes for 3.8.2
#### October 22, 2025
* Added:
  * Adds device_id parameter to all tracked events.
  * Adds push notification token invalidation during manual token track and new token registration.
* Fixed:
  * Fixes notification_state event tracking not respecting token track frequency setup.
  * Fixes missing application_id in push notification delivered event.
  * Fixes in-app message display when alert is presented.
  * Fixes notification_state event description messages.
* Removed:
  * Removes default properties from notification_state event.
  * Removes push_notification_token, platform, description, device_id and application_id from customer properties.

## Release Notes for 3.8.1
#### October 07, 2025
* Fixed:
  * Fixes GIF image display using CADisplayLink for smoother animation


## Release Notes for 3.8.0
#### October 01, 2025
* Added:
  * Adds Multiple Mobile applications feature


## Release Notes for 3.7.0
#### September 25, 2025
* Added:
  * Updates SwiftSoup library to next major version (from 2.7.6).
  * Replace age with timestamp for tracked {user.mkg} events.
* Fixed:
  * Fixes Xcode 26 build issues related to 'performAndWait' method.


## Release Notes for 3.6.0
#### July 31, 2025
* Added:
  * Sentry integration for telemetry (replacing AppCenter)
  * SwiftSoup library updated to version 2.7.6
* Removed:
  * Carthage package manager distribution
  * AppCenter telemetry integration
* Fixed:
  * Removes Infinity double and float values from event payload before flush, as they aren't supported in JSON
  * Updates validation steps of PushSelfCheck to support SwiftUI app delegate


## Release Notes for 3.5.2
#### June 16, 2025
* Fixed:
  * Event Storage Optimization: Event updates are now stored to the local database only when the context changes, improving performance.
  * Flush Execution Check: Fixed an issue to ensure the flush process is executed only once, preventing event duplication.
  * In-app Image Handling: Fixed an issue where an empty URL in in-app message images could cause unexpected crashes.


## Release Notes for 3.5.1
#### May 27, 2025
* Fixed:
  * Fixes SafeArea insets usage for In-app dialog showing to accept app layout paddings
  * Fixes and updates some links in the documentation
  * Moves caching of In-app images to the background thread to not block the main UI thread


## Release Notes for 3.5.0
#### May 20, 2025
* Added:
  * IsRichText public: IsRichText has been made accessible for customers
  * Custom font cache: Added cache for smooth run
* Fixed:
  * Content Block serialization: Removed CodableIngored, which caused an issue with RN
  * Button style: Corrected button style key
  * Identify customer: Resolved an issue where only the last identifyCustomer request was persisted due to the inAppRefreshCallback overwriting previous storeTrackEvent requests
  * URLOpener: Refactored URLOpener to support async/callback-based handling, enabling delayed deep link/URL resolution without breaking existing synchronous logic


## Release Notes for 3.4.0
#### April 22, 2025
* Added:
  * Height Calculator: The height calculator of content block has been made accessible for improved height calculations within the SDK.
* Fixed:
  * Carousel Freezing Issue: Fixed a bug causing the carousel to freeze under certain conditions.
  * Carousel Bug Fixes: Multiple issues in the carousel component have been resolved, including inaccuracies in the getShownCount method and performance enhancements.
  * Banner Count Return Fixes: Specific bug fixes related to the accurate returning of banner counts in the carousel.


## Release Notes for 3.3.0
#### April 11, 2025
* Added:
  * Adds a new stopIntegration method for improved SDK integration management and clears all locally stored data.
  * Minor documentation improvements about using identifyCustomer with soft ID


## Release Notes for 3.2.1
#### March 28, 2025
* Fixed:
  * Fixed incorect import of Foundation instead of UIKit which cause compilation errors


## Release Notes for 3.2.0
#### March 27, 2025
* Added:
  * Adds rich styling support for native in-app messages.
  * Improves how in-app personalizations are processed.
* Fixed:
  * Removes incorrectly listed customer attributes endpoint from documentation.
  * Fixes possible dual init case caused by lazy property.
  * Fixes and updates in-app message carousel type callback inconsistency.


## Release Notes for 3.1.0
#### January 28, 2025
* Added:
  * Defines an empty action on tap for an empty App Inbox.
  * Improves the documentation about manual tracking of push notifications.
  * Adds support for the iPhone 16 line and new tablets to be correctly identified in tracking events.
  * Improves logging for the anonymize() method.
  * Adds in-app content block carousel view updates required by wrappers SDKs.
* Fixed:
  * Fixes the invalid parsing of a float number required for an App Inbox style setting.
  * Fixes an issue with an empty image source for an HTML in-app message by dismissing the HTML in-app view in the main thread.
  * Fixes an issue where a long URL in an in-app action would cause an error.
  * Fixes an issue with an empty App Inbox causing "invisible" space around.
  * Fixes an issue that caused an in-app message to be displayed while the user is anonymized.
  * Fixes an issue that could cause multiple invocations and initializations of the SDK from multiple threads and adds a sync and check to prevent this from happening.
  * Fixes an issue where a date filter was not applied and evaluated for in-app content blocks.
  * Fixes a case in which an in-app content block fetch could be zombied by unlocking refresh inside a guard.
  * Fixes an issue that caused infinite fetch repeats for zero in-app content blocks without calling onNoMessageFound.
  * Fixes an issue where dismiss was not handled on the main thread for InAppMessageWebView.
  * Fixes an issue where in some cases customer IDs and attributes were not tracked correctly and missing when using immediate flush mode.
  * Fixes an issue where campaign data were not inserted in the session event triggered by a push notification for session_start.
  * Fixes an incorrect swiftSoup version in .xcodeproj.
  * Removes unnecessary fetch for in-app content block personalized content in case of zero messages.


## Release Notes for 3.0.1
#### October 17, 2024
* Fixed:
  * Fixes SPM compilation error for ManualSegmentationManager.swift due missing Foundation import.


## Release Notes for 3.0.0
#### October 11, 2024
  * Added:
    * Aligns GIF support across App Inbox, In-app messages, and In-app content blocks. 
    * Removes tracking by the SDK of the apple_push_notification_authorized customer parameter. 
    * Adds tracking of session end when calling anonymize() while auto session tracking is enabled. 
    * Adds a manualSessionAutoClose configuration parameter to override automatic session end tracking for open sessions when sessionStart is called multiple times.
    * Adds tracking of a new state parameter to push notification delivery events. 
    * Updates the default session timeout to 60 seconds. 
    * Improves In-app content block carousel documentation. 
    * Improves the behavior of the Segmentation API’s getSegments method. 
    * Adds the identification of Cancel button clicks in In-app message close events and inclusion of the button label in the tracked event. 
    * Adds several minor documentation improvements. 
  * Fixed:
    * Fixes the Segmentation API linkIds log level and improves the log messages. 
    * Fixes an issue where manual gestures caused an infinite loop in an In-app content block carousel. 
    * Fixes an issue where afterInit was called twice for a specific configure() function. 
    * Fixes an issue causing In-app content block carousel messages to flicker. 
    * Fixes an issue where reloading In-app messages triggered an infinite loop. 
    * Fixes an issue where multiple close events were tracked for HTML messages. 
    * Fixes an issue where fetching App Inbox after calling identifyCustomer returned corrupt data. 
    * Fixes incorrect URLs in the documentation. 
    * Fixes an issue where the In-app message selector ignored the presentation state. 
    * Fixes the InAppMesagePresenter log level. 
    * Fixes refreshing of In-app content blocks after identifyCustomer. 
    * Fixes incorrect Segmentation API category enum type from merchandise to merchandising. 
    * Fixes incorrect handling and tracking of multiple close buttons in HTML messages. 
    * Fixes case when segmentation callback do not return all data.


## Release Notes for 2.28.0
#### August 01, 2024
* Added:
  * ContentBlockCarouselCallback extended with additional callback methods.
  * Adds an improvement ensuring that In-App Messages are only fetched while the app is in the foreground.
  * InAppContentBlock.Content struct exposed to have public constructor.
  * PersonalizedInAppContentBlockResponse struct exposed to have public constructor.
  * Tracking of campaign/clicks event updated only for cases when xnpe_cmp is present, described more deeply in documentation.
  * AppInboxListViewController extended with onItemClicked callback.
  * Carousel documentation updated.
* Fixed:
  * Fixed: InAppContentBlock deserialisation now able to handle NIL.
  * Fixed: Crash caused by calling track events for not configured SDK from multiple threads fixed by adding atomicity to actionBlocks array in ExpoInitManager.
  * Fixed: Carousel timer inconsistency for next message after resuming from action.
  * Fixed: Duplicity of App Inbox event_type in events - removed from show/click/etc. event.
  * Fixed: Missing UTM params added for HTML App Inbox message markAsRead and trackOpen.
  * Fixed: Possible runtime crash caused by not initialised Tracking manager fixed.


## Release Notes for 2.27.1
#### July 01, 2024
* Fixed:
  * Fixes an issue with wrong minimal iOS version (11 instead of 13 as should be) for SPM causing build error


## Release Notes for 2.27.0
#### June 27, 2024
* Added:
  * Adds support for multiple In-App Content Blocks in the same placeholder through `InAppContentBlockCarouselView`. The SDK will loop through the content blocks one at a time in order of the configured Priority.
  * Adds `inAppMessageShown` and `inAppMessageError` methods to `InAppMessageCallback` to improve support for customized In-App Message behavior.
  * Increases the minimum required iOS version to 13.
  * Adds support for newer Swift versions in Podspec.
* Fixed:
  * Fixes an issue where iPhone 15 devices would not be recognized in tracked events.
  * Fixes a broken README link and outdated info in the Podspec.


## Release Notes for 2.26.2
#### June 19, 2024
* Features
  * Segmentation API documentation improvements
* Bug Fixes
  * Fixed: SDK Privacy manifest value is assigned under wrong key
  * Fixed: App Inbox HTML message ignore data-actiontype parameter for action URL
  * Fixed: In-app content block filtration flag and filter out valid messages without image as images with corrupted image


## Release Notes for 2.26.1
#### May 03, 2024
* Bug Fixes
  * Fixed: In-app content block track dual show event
  * Fixed: In-app message dismiss callback is not called in some specific case
  * Fixed: Generic view in-app content block has default padding on the bottom


## Release Notes for 2.26.0
#### April 26, 2024
* Features
  * Segmentation API feature support


## Release Notes for 2.25.3
#### April 19, 2024
* Bug Fixes
  * Fixed: In-app content blocks ignores handleUrlClick because of nil message state
  * Fixed: In-app content block with not successfully loaded image is shown
  * Fixed: App Inbox HTML message ignore action type
  * Fixed: In-app content blocks logging in debug verbose mode slowing down the app and cause glitching


## Release Notes for 2.25.2
#### April 10, 2024
* Bug Fixes
  * Fixed: SDK Privacy manifest file is not linked correctly for SPM usage


## Release Notes for 2.25.1
#### April 09, 2024
* Bug Fixes
  * Fixed: SDK Privacy manifest file is not linked correctly in bundle


## Release Notes for 2.25.0
#### April 05, 2024
* Features
  * In-app message load refactoring (show on the first load etc.)
  * Logging for In-app content blocks is extended
  * Privacy manifest added
* Bug Fixes
  * Fixed: Some of variables missing self so it is not possible to compile SDK with XCode 14.2
  * Fixed: Documentation contain invalid URLs and not correct info about default session timeout duration
  * Fixed: App Inbox provider setter disable AppInboxButton so it is not possible to click on it


## Release Notes for 2.24.0
#### March 20, 2024
* Features
  * Introducing SDK documentation 2.0
* Bug Fixes
  * Fixed: SDK notifies initialization finish prematurely and causes ignoring of postponed SDK API methods


## Release Notes for 2.23.0
#### February 15, 2024
* Features
  * App Inbox addSubviews from UIView are now internal
  * In-app messages docu extended describing events and consent more deeply
* Bug Fixes
  * Fixed: Calling anonymize not saving configuration to User Defaults
  * Fixed: Stored unprocessed PUSH events not storing and loading proper configuration in some cases
  * Fixed: PUSH setup docu missing step of setting APNS integration in channels part


## Release Notes for 2.22.0
#### February 02, 2024
* Features
  * New optional data-actiontype attribute added for HTML messages
* Bug Fixes
  * Fixed: In-app content block tracks error for each URL change also for about:blank


## Release Notes for 2.21.3
#### January 11, 2024
* Bug Fixes
  * Fixed: Invoking of In-app content blocks behaviour callback from outside is not reflected to local flags about showing and interaction


## Release Notes for 2.21.2
#### December 23, 2023
* Bug Fixes
  * Fixed: Using of HtmlNormalizer is not available as public, and able to normalization process can not be set


## Release Notes for 2.21.1
#### December 21, 2023
* Features
  * More detailed logging added to In-app content blocks
* Bug Fixes
  * Removed: Explicitly defined arm7 and arm7s arch is causing problem during build
  * Fixed: In-app content block tableView has been shown and tracked for bad placeholderID value


## Release Notes for 2.21.0
#### December 18, 2023
* Features
  * In-app content blocks behaviour handler for view lifecycle events
  * In-app content blocks tracking API with handling of tracking consent according to DSGVO/GDPR
  * In-app content blocks support for height update
* Bug Fixes
  * Removed: Dev debug log in StaticInAppContentBlockView class
  * Fixed: Could not find module 'ExponeaSDK' for simulator target x86_64
  * Fixed: Extensions were defined as public
  * Fixed: AppInbox list item image was stretched by longer dimension
  * Fixed: Showing of alert was causing crash for opened push in Example app


## Release Notes for 2.20.0
#### November 27, 2023
* Features
  * In-app content blocks with deferred load and onContentReady listener
* Bug Fixes
  * Fixed: Xcode 14.2 compiler issue for capture of isDebugModeEnabled


## Release Notes for 2.19.0
#### October 27, 2023
* Features
  * Xcode 15 and iOS 17 support added
    * iOS minimal version increased to 12
  * Push notification token tracking frequency has been documented
  * Anonymize feature has been described with more details in documentation
  * Rich Push notification has clickable image with default action
  * Viewport meta tag was removed from forbidden constructs for all HTML messages due to scaling issues
  * Debug mode was refactored
* Bug Fixes
  * Fixed: Action button not working for HTML In-app messages created via Visual editor
  * Fixed: Push notification payload docu has wrong field names
  * Fixed: Multiple flush timers invocation


## Release Notes for 2.18.0
#### September 14, 2023
* Features
  * Added EXP prefix for for SDK-related log output
  * Added dynamic scaling for App Inbox PUSH message
  * Add support for darkmode in App Inbox PUSH messages and native In-app messages in by isDarkMode
  * Documentation extension with PUSH notification payload structure description, PUSH handling and more
  * Small internal refactoring for better compatibility with MAUI wrapper
* Bug Fixes
  * Fixed: Image is under navbar in App Inbox PUSH message detail


## Release Notes for 2.17.0
#### August 02, 2023
* Features
  * In-app content block feature has been added into SDK
  * Handling of nil/null values inside objects sending tracking in requestFactory to avoid crashes
  * Documentation is updated to describe fetching of In-app messages while identifyCustomer process in detail
  * New devices supported for tracking events
* Bug Fixes
  * Fixed: Action click event from In-app messages, and App Inbox HTML Inbox messages tracked button text with HTML tags
  * Fixed: banner_type for HTML In-app messages is null instead of freeform
  * Fixed: Webview for HTML In-app messages and App Inbox HTML Inbox messages not fully offline

## Release Notes for 2.16.4
#### July 11, 2023
* Features
  * XCode 14.3 support added
* Bug Fixes
  * Fixed: Property `platform` was not tracked for campaign events


## Release Notes for 2.16.3
#### June 01, 2023
* Features
  * Brings public visibility to App Inbox style API 


## Release Notes for 2.16.2
#### May 22, 2023
* Features
  * New AppInbox provider has been created for easier styling of UI components
  * API for push token handling as string and push notification tracking
  * Small internal refactoring for better compatibility with other wrappers
  * Documentation about FCMID handling was described more deeply


## Release Notes for 2.16.1
#### May 04, 2023
* Bug Fixes
  * Fixed: Carthage dependency linking and wrong file name


## Release Notes for 2.16.0
#### April 25, 2023
* Features
  * Ability to track a user 'interaction' while closing InApp message
  * Support section added to main Readme
  * InApp loading flow has been described more deeply in documentation
  * Push notification track action has been described more deeply in documentation
  * SDK initialization performance improve
* Bug Fixes
  * Fixed: SwiftSoup takes large space because of xcframework assignment
  * Fixed: Marking of App Inbox message as read failed due to invalid usage of Customer IDs
  * Fixed: Empty in-app message response did not clear the cache so previously loaded messages persisted there
  * Fixed: Remove invalid link to developers hub from Useful links


## Release Notes for 2.15.2
#### March 06, 2023
* Bug Fixes
  * Fixed: AppInbox detail layout fixes


## Release Notes for 2.15.1
#### February 27, 2023
* Bug Fixes
  * Fixed: Fixed: App Inbox layout was reworked from using storyboard to native code implementation for better compatibility with SDK wrappers


## Release Notes for 2.15.0
#### February 16, 2023
* Features
  * Extended App Inbox functionality with new HTML message type - Inbox message
  * All SDK methods are invoked after SDK has been initialised
  * Added support for Customer token authorization

## Release Notes for 2.14.0
#### December 15, 2022
* Features
  * Added App Inbox feature with PUSH message type support

## Release Notes for 2.13.1
#### November 24, 2022
* Features
  * Added Configuration flag to be able to disable tracking of default properties along with customer properties
  * Increased support for iOS SDK 11+
  * Updated guide documentation for Push notifications service setup
* Bug Fixes
  * Fixed: Handling of InApp messages may cause race-condition crash
  * Fixed: Handling of universal links in HTML InApp messages was not working properly


## Release Notes for 2.13.0
#### October 19, 2022
* Features
  * Added feature to handle tracking consent according to DSGVO/GDPR
  * Guiding documentation added for Push notification update after certain circumstances
* Bug Fixes
  * Fixed: Webview configuration updated according to newer XCode14


## Release Notes for 2.12.3
#### September 20, 2022
* Bug Fixes
  * Fixed: Webview configuration setup compatible with swift5.7


## Release Notes for 2.12.2
#### September 06, 2022
* Bug Fixes
  * Fixed: DatabaseManager init with Bundle creation for Swift Package Manager usage


## Release Notes for 2.12.1
#### September 01, 2022
* Bug Fixes
  * Fixed: License established to MIT
  * Fixed: Warn log for developer for old SDK usage has been fixed for compatibility with SDK wrappers


## Release Notes for 2.12.0
#### August 09, 2022
* Features
  * Added a support of HTML InApp messages


## Release Notes for 2.11.4
#### May 30, 2022
* Features
  * Shows a warn log for developer if old SDK version is used
  * Documentation note for Universal Links data tracking with new vs resumed session
  * List of human-readable model names are updated to latest models
  * Documentation update for recommendation_id to match Android SDK example
  * Provisional push notifications support for iOS 12+
* Bug Fixes
  * Fixed: Track internal development and tests to special internal app center project
  * Fixed: Duplicated push open action track is not called on app cold start 


## Release Notes for 2.11.3
#### March 03, 2022
* Features
  * Delegate for reacting on in-app message action clicks - check [In-app messages documentation](https://documentation.bloomreach.com/engagement/docs/ios-sdk-in-app-messages) 

## Release Notes for 2.11.2
#### January 13, 2022
* Features
  * Tracking button URL as link attribute for banner click event [Issue #31](https://github.com/exponea/exponea-ios-sdk/issues/31)
* Bug Fixes
  * Fixed: ExponeaSDKObjC and ExponeaSDKShared frameworks are no longer embedded [Issue #33](https://github.com/exponea/exponea-ios-sdk/issues/33)
  * Fixed: UI blocking when fetching in-app messages
  * Fixed: Caching in-app message images
  * Fixed: Padding and text truncating differences in In-app message buttons on web preview and in the app
  * Fixed: Warnings appearing with XCode12 and above [Issue #35](https://github.com/exponea/exponea-ios-sdk/issues/35)


## Release Notes for 2.11.1
#### July 06, 2021
* Features
  * The device model property now contains a complete device model name, not only info whether it's iPad or iPhone.
  * Flexible event attributes in mobile push notifications. Custom tracking attributes added into push notification payload are automatically included in the events as properties.
  * Documentation improvements.

* Bug Fixes
  * Fixed: Duplicate tracking of in-app messages close event on X button tap.
  * Fixed: Frameworks not found, when installing via Carthage.
  * Fixed: An in-app message always shown as a modal, regardless of the configuration.
  * Fixed: Event property of list type containing objects not getting tracked.


## Release Notes for 2.11.0
#### April 21, 2021
* Features
  * Added Swift Package Manager support.
  * Push notification events are now chronologically synced (event with status `sent` occurs before event with status `delivered`)
* Bug Fixes
  * Fixed: Configuration of base URL works with and without the trailing slash [Issue #24](https://github.com/exponea/exponea-ios-sdk/issues/24).
  * Fixed: In-app message with A/B testing now correctly handles the control group.


## Release Notes for 2.10.0
#### January 07, 2021
* Features
  * SDK will now hold opened push notifications until `pushNotificationsDelegate` is set.
  * In-app message clicked event now contains property `text` with label of the button that was interacted with.
  * XCode 12.2 and Swift 5.3.1 compatibility.
* Bug Fixes
  * **BREAKING CHANGE:**
  The SDK now processes notification open events that start the application. Before, the app had to running and minimized for the notification to be processed.
  To respond to notifications that start the application, the SDK needs to run some processing in `application:didFinishLaunchingWithOptions`.
  `ExponeaAppDelegate` now implements this method where it processes the notification and sets notification center delegate. Your `AppDelegate application:didFinishLaunchingWithOptions` now requires a `override` keyword and a **call to super** `super.application(application, didFinishLaunchingWithOptions: launchOptions)`. Calling `Exponea.shared.pushNotificationsDelegate = self` is no longer required. See [push notifications documentation](https://documentation.bloomreach.com/engagement/docs/ios-sdk-push-notifications) for more details.
  * Fixed: Events are now sorted based on timestamp before uploading to Exponea servers.



## Release Notes for 2.9.3
#### November 20, 2020
* Features
  * Updated swiftlint to 0.41.0
  * Documentation improvements
* Bug Fixes
  * Fixed: Carthage build for XCode 12


## Release Notes for 2.9.2
#### October 07, 2020
* Bug Fixes
  * Fixed: Xcode 12 compatibility. Test run was broken, new warnings appeared. Good times.
  * Fixed: Consents fetching issue - consents with null translations caused the request to fail. Translation values are now optional.


## Release Notes for 2.9.1
#### October 06, 2020
* Because of bad push, this release on cocoapods is the same as 2.9.0

## Release Notes for 2.9.0
#### September 09, 2020
* Features
  * Default properties that are tracked with every event can be changed at runtime by setting `Exponea.shared.defaultProperties` property.
  * In-app messages definitions are re-downloaded every time the customer is identified. After customer identification, the set of in-app messages available for the customer may change due to targeting.
* Bug Fixes
  * **BREAKING CHANGE:** The SDK can only be configured once. Reconfiguration of the SDK caused some of the handlers to be registered multiple times which then resulted in automatic events to be tracked multiple times. You should be able to change most of the setting on the fly. To change project tokens, you can use `anonymize()` method (see [ANONYMIZE.md](https://documentation.bloomreach.com/engagement/docs/ios-sdk-tracking#anonymize))
  * When a push notification was opened before the SDK was configured(e.g. the app was killed in the background) it was not processed - no event was tracked, action was not resolved. This issue is resolved by saving the “push opening event” until the SDK in configured and tracking/performing action once the SDK is ready.


## Release Notes for 2.8.0
#### August 07, 2020
* Features
  * Support for new in-app message delay and timeout fields soon to be available in Exponea web app.
  * Troubleshooting guide for [In-app messages](https://documentation.bloomreach.com/engagement/docs/ios-sdk-in-app-messages).
  * **BREAKING CHANGE**: tracking of event properties with array and object type has been overhauled, supporting nesting. The API has changed slightly, but should not affect most developers, since array/object property type is rarely used.
  * Swift 5 added to list of supported swift versions in podspec.
* Bug Fixes
  * Fixed: Push notification registration is now always performed on the main thread.
  * **BREAKING CHANGE**: Only strings are now allowed for customer ids. Exponea would ignore all other types, so this change should not break any functionality, possibly just clean up non-functioning code.
  * Fixed: In-app messages are now stored in Caches directory instead of Documents where users can see them.
  * Fixed: Core Data is now accessed from background thread instead of main thread to prevent blocking the application execution.
  * Fixed: Merge policy has been set on Core Data preventing occasional issues when reporting events.


## Release Notes for 2.7.0
#### July 20, 2020
* Features
  * **DEPRECATION NOTICE**: Automatic push notifications are now deprecated. Please check the [Push notification](https://documentation.bloomreach.com/engagement/docs/ios-sdk-push-notifications) documentation to see new setup instructions. In most cases, just extending `ExponeaAppDelegate` should be enough. The reason for this change is to remove method swizzling that causes issues when multiple SDKs that handle push notifications are integrated into one application. This way you're more in control of the push notification flow.
  * Silent push notifications support. You're now able to send background updates to your application and respond to them by implementing `silentPushNotificationReceived` method on `PushNotificationManagerDelegate`. Delivery of silent push notifications is tracked to Exponea backend.
  * SDK now supports animated GIFs in push notifications. We advice to keep the images small, official attachment size limit is 10MB, but there is no guarantee.
  * When the application is started from a push notification, resulting session will contain UTM parameters.
  * Updated push notifications documentation and self-check mechanism to make notifications integration easier.


## Release Notes for 2.6.4
#### June 30, 2020
* Features
  * Internal features required for Exponea React Native SDK. Developers using Swift/Objective C can ignore this release completely.


## Release Notes for 2.6.3
#### May 14, 2020
* Bug Fixes
  * Fixed: Properties of ConsentSources and ConsentProperties now have `public` access level.

## Release Notes for 2.6.2
#### May 01, 2020
* Features
  * Switching projects in `anonymize()` method. If you need to switch projects, you can use `anonymize()` method to create a new customer and start fresh tracking into a new project. Please see [ANONYMIZE.md](https://documentation.bloomreach.com/engagement/docs/ios-sdk-tracking#anonymize) for more information.
  * Retrieve the cookie of the current customer used for tracking by calling `Exponea.shared.customerCookie`.
  * Improved logging for in-app messages explaining why each message should/shouldn’t be displayed.
* Bug Fixes
  * Fixed: Tracking to multiple projects. It now requires both project token and authorization token. Please see [CONFIG.md](https://documentation.bloomreach.com/engagement/docs/ios-sdk-configuration) for more information.
  * Removed: Legacy banners implementation that wasn’t working properly.

## Release Notes for 2.6.1
#### March 24, 2020
* Features
  * Push notification delivery is tracked at the time of delivery. Before, the app had to be started again to flush the events to the server.
  * Push notification token is removed from Exponea servers when user changes push notification permission.
* Bug fixes
  * Fixed: Random crash in log reporting.
  * Fixed: Push notification token wasn't tracked in `DAILY` mode.

## Release Notes for 2.6.0
#### March 02, 2020
* Features
  * New in-app messages - display rich messages when app starts or an event is tracked - even when offline. This SDK is fully ready for the feature when it is publicly available soon.
  * The SDK is now able to report the SDK-related crashes to Exponea. This helps us keep the SDK in a good shape and work on fixes as soon as possible.
* Bug fixes
  * Fixed: Browser notification action now always opens the url browser
  * Fixed: Default properties are now added to all events, including system events
  * Removed: Automatic payment tracking was broken and has been removed from the Exponea iOS SDK. In case you're interested in this functionality let us know.

## Release Notes for 2.5.2
#### January 10, 2020
* Bug Fixes
  * Fixed: Fetch recommendations functionality was calling obsolete endpoint. (see [FETCH.md](https://documentation.bloomreach.com/engagement/docs/ios-sdk-fetch-data#fetch-recommendations))
  * Fixed: Notification image was not displayed when notification did not contain any action buttons.

## Release Notes for 2.5.1
#### December 19, 2019
* Bug Fixes
  * Fixed an issue where anonymize() would fail with automatic push notification tracking enabled on iOS 10

## Release Notes for 2.5.0
#### November 26, 2019
* Features
  * The SDK can now be fully configured also in the code, not only with the configuration file and thus making it more flexible. This new feature is based on https://github.com/exponea/exponea-ios-sdk/issues/10.
* Bug Fixes
  * Fixed: https://github.com/exponea/exponea-ios-sdk/issues/8 - A push notification might have opened the application multiple times if there are multiple SDKs integrated in the application. This shouldn't happen anymore.
  * Fixed: URL link checking is now more robust and handles also incorrectly formatted URL links.

## 2.4.0
#### November 05, 2019
* Features
  * The SDK has a new protective layer for the public API as well as for the interaction with the operating system. It means that in the production setup it prefers to fail silently instead of crashing the whole application.
  * Push notification events now contain more information about campaigns and the action taken and are consistent with Exponea Android SDK.
* Bug Fixes
  * Increased overall code quality by fixing many lint errors. This makes many warnings from the SDK disappear when the application is compiled.
  * The internal mechanisms of the SDK are now really hidden and not usable by the application. It prevents developers from using some undocumented internal part of the SDK in an inappropriate way.
  * Fixed: We fixed a networking issue which cancelled all network requests made by the whole application (not only the SDK) after calling the anonymize() method.
  * Fixed: SDK Initialization now handles database initialization properly. Previously there were some critical errors that could crash the application.
  * There are significant improvements in the unit tests of the SDK.

### 2.3.0
#### September 30, 2019
* Features
	* [Universal link tracking](https://documentation.bloomreach.com/engagement/docs/ios-sdk-universal-links): SDK can now track app opens from Universal link. Sessions that are started from Universal link contain campaign data.
* Bug Fixes
  * The SDK is now better at handling parallel tasks which lead to nasty crashes in the past.  
  * Fixed: Internal event database thread-safety issues that caused random crashes in previous versions. Database layer only exposes immutable projections of database objects to the outside world. All operations on those objects have to be performed using Database layer itself.
  * Fixed: Event flushing can now only be performed once at a time. Simultaneous calls to `Exponea.shared.flushData()` will only flush data to Exponea once. Flush uses semaphore to ensure that only one thread can perform flushing process.

### 2.2.3
* Configuration now has a token update frequency, which specifies how often should the push token be sent to Exponea (on change, on every start, daily)

### 2.2.2
* Rich push notifications deep link handling mechanism improvements
	- deeplinks which are not a valid URL will not produce a crash on NSUserActivity continuation (eg. MYLINK::HOME:SCREEN:1)

### 2.2.1
* Added option to define default properties (see [FETCH.md](https://documentation.bloomreach.com/engagement/docs/ios-sdk-configuration))
* Example app updated to use default properties

### 2.2.0
* Added option to fetch consent cateogires (see [FETCH.md](https://documentation.bloomreach.com/engagement/docs/ios-sdk-fetch-data#fetch-consent-categories))
* Raised Swift version to 5.0
* Various small improvements

### 2.1.3
* Improve push notification tracking parameters

### 2.1.2
* Improve push notification tracking parameters
* Handle universal links better when opening them as push actions

### 2.1.1

* Change notification action_type to "mobile notification" for better tracking purposes
* Improve rich push notifications documentation to be explicit about category identifier in content extension

### 2.1.0

* Track additional parameters on automatic push notification clicked tracking
* Add support for tracking push delivered notifications when they are delivered even withou the user opening them, please [see this guide](https://documentation.bloomreach.com/engagement/docs/ios-sdk-push-notifications) on how to set this up

### 2.0.1

* Fix issues with notification extension when integrating through CocoaPods
	- **Note:** It is now required to add `pod 'ExponeaSDK-Notifications'` to your Podfile instead of the previous `pod 'ExponeaSDK/Notifications'`

### 2.0.0

* Removal of deprecated and unsupported functions
* Documentation improvements
* Support for legacy categories for notification actions
* Better support of dynamic buttons in notification actions in iOS 12+

### 1.2.0-beta5

* Make sure to handle cases where push notification payload does not contain `data` structure

### 1.2.0-beta4

* Add support for rich notification default action on notification tap
* Improve how notification actions (both default and buttons) are parsed and handled

### 1.2.0-beta3

* Fix parsing of button actions
* Make sure notification actions open in foreground

### 1.2.0-beta2

* Fixes for sound not working properly in rich push
* Better campaing data and action info parsing in rich push tracking
* Fix open app action button key for notification service

### 1.2.0-beta1

* Adds support for the new rich push notification feature

### 1.1.8

* Basic authorization and features relying on it (Fetch Events, Fetch Attributes) have been deprecated
* Token authorization has been added and can be now used as for tracking
* Stress unit tests were added
* Issue with creating big amounts of database objects has been fixed

### 1.1.7

* Refactored automatic push notification tracking to support all edge case configurations
* Fix issues when parsing push payload and make sure all parameters related to push are always respected
* Fix crashes related to improper escaping of closures in swizzled push receive methods

### 1.1.6

* Fix issue where timestamp milliseconds were not always respected due to type casting

### 1.1.5

* Improved push handling, prevent crashes caused by swizzling

### 1.1.4

* Minor bugfixes

### 1.1.3

* Improved connection checking
* Fix iOS 12 CoreData scalar type bug with retries

### 1.1.2

* Added better connection handling and flush retrying

### 1.1.1

* Failed requests will now be retried
* Add option to configure the maximum amount of retries (see [Config](https://documentation.bloomreach.com/engagement/docs/ios-sdk-configuration))
* Documentation improvements

### 1.1.0

* [Anonymize feature](https://documentation.bloomreach.com/engagement/docs/ios-sdk-tracking#anonymize)
* Dependencies update
* Crash bugfixes related to CoreData threading
* Various other improvements and bugfixes

### 1.0

Initial release.
