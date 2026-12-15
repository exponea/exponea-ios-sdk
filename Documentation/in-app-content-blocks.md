---
title: In-app content blocks for iOS SDK
slug: ios-sdk-in-app-content-blocks
category:
  uri: /branches/2/categories/guides/Developers
parent:
  uri: ios-sdk-in-app-personalization
content:
  excerpt: >-
    Display native in-app content blocks based on definitions set up in
    Marketing using the iOS SDK
---

In-app content blocks provide a way to display campaigns within your mobile applications that seamlessly blend with the overall app design. Unlike [In-app messages for iOS SDK](https://documentation.bloomreach.com/engagement/docs/ios-sdk-in-app-messages) that appear as overlays or pop-ups demanding immediate attention, in-app content blocks display inline with the app's existing content.

You can strategically position placeholders for in-app content blocks within your app. You can customize the behavior and presentation to meet your specific requirements.

> 📘
>
> Refer to the [In-app content blocks](https://documentation.bloomreach.com/engagement/docs/in-app-content-blocks) user guide for instructions on how to create in-app content blocks in {user.mkg}.

![In-app content blocks in the example app](https://raw.githubusercontent.com/exponea/exponea-ios-sdk/main/Documentation/images/in-app-content-blocks.png)

## Integration of a placeholder view

You can integrate in-app content blocks by adding one or more placeholder views in your app. Each in-app content block must have a `Placeholder ID` specified in its [settings](https://documentation.bloomreach.com/engagement/docs/in-app-content-blocks#3-fill-the-settings) in {user.mkg}. The SDK will display an in-app content block in the corresponding placeholder in the app if the current app user matches the target audience.

### In a generic view

In a generic [view](https://developer.apple.com/documentation/uikit/uiview), initialize a `StaticInAppContentBlockView` to the view controller with its `placeholderId`:

```swift
lazy var placeholder = StaticInAppContentBlockView(placeholder: "example_content_block")
```

Then, place the placeholder view at the desired location by adding it as a sub view to a parent view:
```swift
view.addSubview(placeholder)
```

Use the `.reload()` method if you need to force a fresh fetch of the content block, ignoring any cached state (for example, on a pull-to-refresh action):

```swift
placeholder.reload()
```

### In a SwiftUI app

In-app content blocks are built with UIKit, and the SDK doesn't currently provide a native SwiftUI view. To display a placeholder in a SwiftUI app, wrap the UIKit view in a `UIViewRepresentable`. For general guidance, refer to Apple's [Interfacing with UIKit](https://developer.apple.com/tutorials/swiftui/interfacing-with-uikit) tutorial.

The following example wraps a `StaticInAppContentBlockView`. The SDK reports the content block's height through `publicHeightUpdate` (available from version 5.1.0), so use it to size the view in SwiftUI. The SDK calls it only once there is content to show, and once more with height `0` if that content goes away.

```swift
import SwiftUI
import ExponeaSDK

struct StaticContentBlockRepresentable: UIViewRepresentable {
    let placeholderId: String
    var onHeightChange: ((CGFloat) -> Void)?

    func makeUIView(context: Context) -> StaticInAppContentBlockView {
        let view = StaticInAppContentBlockView(placeholder: placeholderId, deferredLoad: true)
        view.publicHeightUpdate = { data in
            // Updates SwiftUI state after the current view update, not during it.
            DispatchQueue.main.async {
                onHeightChange?(data.height)
            }
        }
        DispatchQueue.main.async {
            view.load()
        }
        return view
    }

    func updateUIView(_ uiView: StaticInAppContentBlockView, context: Context) {}
}

struct ContentBlockPlaceholderView: View {
    let placeholderId: String
    @State private var height: CGFloat = 0

    var body: some View {
        StaticContentBlockRepresentable(
            placeholderId: placeholderId,
            onHeightChange: { newHeight in height = newHeight }
        )
        .frame(height: height)
    }
}
```

Use `ContentBlockPlaceholderView(placeholderId: "example_content_block")` wherever you want to show the in-app content block. For a complete working version, including a product list with in-app content blocks between rows, see the [example app](https://documentation.bloomreach.com/engagement/docs/ios-sdk-example-app).

The same approach works for `CarouselInAppContentBlockView`. The example app contains a wrapper for it.

### In a table view or collection view

In a [table view](https://developer.apple.com/documentation/uikit/uitableview/) or [collection view](https://developer.apple.com/documentation/uikit/uicollectionview/), use the `prepareInAppContentBlockView` method, specifying the content block's `placeholderID` and the `indexPath` of the table row or collection item where you want to add the in-app content block.

```swift
Exponea.shared.inAppContentBlocksManager?.prepareInAppContentBlockView(placeholderId: "example_content_block", indexPath: 5)
```

Use the SDK's `refreshCallback` to reload your entire table view or collection view when needed:

```swift
Exponea.shared.inAppContentBlocksManager?.refreshCallback = { [weak self] indexPath in
    onMain {
        self?.tableView.reloadSections(IndexSet(integer: indexPath.section), with: .automatic)
    }
}
```

> 👍
>
> Always us descriptive, human-readable placeholder IDs. They are tracked as an event property and can be used for analytics within {user.mkg}.

## Integration of a carousel view

If you want to show multiple in-app content blocks to the user for the same `Placeholder ID`, consider using `CarouselInAppContentBlockView`. The SDK will display the in-app content blocks for the current app user in a loop, in order of `Priority`. The in-app content blocks are displayed in a loop until the user interacts with them or until the carousel view instance is reloaded programmatically.

If the carousel view's placeholder ID only matches a single in-app content block, it will behave like a static placeholder view with no loop effect.

### Add a carousel view

Get a carousel view for the specified `placeholderId` with default configuration:

```swift
 let carouselView = CarouselInAppContentBlockView(placeholder: "placeholderId")
```

Optionally, you can configure the carousel view's maximum number of messages to display, custom height, and scroll delay to fit your requirements:

```swift
 let carouselView = CarouselInAppContentBlockView(
        placeholder: "placeholderId",
        maxMessagesCount: 5, // max count of visible content blocks; 0 for show all; default value is 0
        customHeight: 200, // nil for autoheight; default value is nil
        scrollDelay: 5 // delay in seconds between automatic scroll; 0 for no scroll; default value is 3
    )
```

Then, place the placeholder view at the desired location by adding it to your layout:

```swift
view.addSubview(carouselView)
```

Finally, call the following methods in the following places for correct behavior:

Inside `viewDidLoad()`/`loadView()` in your view controller:
```swift
carouselView.reload()
```

Inside `deinit`:
```swift
carouselView.release()
```

Inside `viewWillAppear`:
```swift
carouselView.continueWithTimer()
```

## Tracking

The SDK automatically tracks `banner` events for in-app content blocks with the following values for the `action` event property:

- `show`
  In-app content block displayed to user.
- `action`
  User clicked on action button inside in-app content block. The event also contains the corresponding `text` and `link` properties.
- `close`
  User clicked on close button inside in-app content block.
- `error`
  Displaying in-app content block failed. The event contains an `error` property with an error message.

> ❗️
>
> The behavior of in-app content block tracking may be affected by the tracking consent feature, which in enabled mode requires explicit consent for tracking. Refer to the [Tracking consent for iOS SDK](https://documentation.bloomreach.com/engagement/docs/ios-sdk-tracking-consent) documentation for details.

## Customization

### Runtime content control

`Exponea.shared.inAppContentBlocksController` exposes a `RuntimeInContentBlockController` that lets you warm, invalidate, and query content blocks without waiting for placeholder views to mount. The controller is available after SDK [initialization](https://documentation.bloomreach.com/engagement/docs/ios-sdk-setup#initialize-the-sdk) and is `nil` after `stopIntegration()`.

#### API overview

**`prefetch(ids:deadline:)`** — warms the cache for the supplied placeholder IDs before a screen appears. Call as early as the IDs are known.

```swift
await Exponea.shared.inAppContentBlocksController?.prefetch(ids: ["home_banner", "offer_slot"])
```

Returns `[String: InAppContentBlockAvailability]` — one entry per requested ID. Possible values:

| Value | Meaning |
|-------|---------|
| `.ready` | Content is available and cached. |
| `.empty` | No eligible content exists for this customer. Stays cached until invalidated or the customer identity changes. |
| `.loading` | Fetch didn't finish before the optional `deadline`. The background fetch continues and updates the cache. |

Pair this with `StaticInAppContentBlockView(..., deferredLoad: true)` so the view displays cached content as soon as it mounts. A callback overload, `prefetch(ids:deadline:completion:)`, is also available — its completion may run on any queue.

**`invalidate(ids:reason:mode:)`** — drops cached content for specific placeholders without affecting customer identity.

```swift
Exponea.shared.inAppContentBlocksController?.invalidate(
    ids: ["promo_banner"],
    reason: "promocode_applied"
)
```

`reason` is written to the local verbose log only. The `mode` parameter is `InAppContentBlockInvalidateMode`:

| Value | Behavior |
|-------|---------|
| `.eager` (default) | Drop cache and start a background refetch immediately. |
| `.lazy` | Drops the cache only — the next access triggers the fetch. |

Prefer `invalidate` over `anonymize()` or `identifyCustomer()` when content should update after an in-session event (a promo code or filter change) without affecting customer identity or frequency caps.

**`availability(id:deadline:)`** — waits up to `deadline` seconds for a placeholder to become ready or empty.

```swift
let decision = await Exponea.shared.inAppContentBlocksController?
    .availability(id: "ad_slot", deadline: 0.5)
```

Returns `InAppContentBlockAvailabilityDecision`:

| Value | Meaning |
|-------|---------|
| `.resolved(.ready)` | Content is available within the deadline. |
| `.resolved(.empty)` | No content exists within the deadline. |
| `.timedOut` | The deadline elapsed while the placeholder was still loading. The background fetch continues. |

The completion always runs on the main queue. After a customer identity change, the deadline covers both catalog loading and personalization.

#### Customer identity changes
**`anonymize()`** clears the in-app content block cache and controller state, then immediately reloads the catalog and prefetches placeholders listed in `inAppContentBlocksPlaceholders` for the new anonymous customer. Behavior is identical to SDK [initialization](https://documentation.bloomreach.com/engagement/docs/ios-sdk-setup#initialize-the-sdk).
**`identifyCustomer()`** with new IDs clears the in-app content block cache and controller availability state for the previous customer. The catalog **isn't** reloaded eagerly — it's fetched lazily on the first subsequent controller or manager call. Unlike `anonymize()`, configured placeholders aren't eagerly re-prefetched — call `prefetch(ids:)` explicitly after `identifyCustomer()` if you need a warm cache for the new customer.

#### Other notes

- `.empty` stays cached until you call `invalidate` or the customer identity changes.
- Don't call `inAppContentBlocksManager.prefetchPlaceholdersWithIds` and `inAppContentBlocksController.prefetch` for the same placeholder in parallel. The controller doesn't track manager-only prefetch.
- Pending `availability` waiters are resolved as `.timedOut` when `stopIntegration` runs.

### Migrating to RuntimeInContentBlockController

**Forcing a content refresh after an in-session event**

If your integration calls `identifyCustomer()` or `anonymize()` as a way to force a content refresh after a personalisation event such as a promo-code redemption, replace that with a targeted `invalidate`:

```swift
// Before
Exponea.shared.anonymize()

// After
Exponea.shared.inAppContentBlocksController?.invalidate(
    ids: ["promo_banner"],
    reason: "promocode_applied"
)
```

`invalidate` drops and refetches only the affected placeholder — no identity rotation, no frequency-cap reset, no full catalog reload.

**Bounded-time availability with fallback**

When content must render within a deadline or fall back to another source:

```swift
// Warm cache before the screen appears (call as soon as IDs are known)
await Exponea.shared.inAppContentBlocksController?.prefetch(ids: ["ad_slot"])

// At render time
switch await Exponea.shared.inAppContentBlocksController?.availability(id: "ad_slot", deadline: 0.5) {
case .resolved(.ready):
    showBloomreachBanner()
case .resolved(.empty), .timedOut, .none:
    showFallbackAd()
}
```

If `availability` times out, the background fetch continues. Mount the placeholder view with `deferredLoad: true` to display late-arriving content without re-requesting.

**Prefetch ordering**

`prefetch` is only effective when called **before** the placeholder view mounts. The canonical sequence is:

1. Receive placeholder IDs (for example, from a CMS layout response).
2. Call `prefetch(ids:)` immediately.
3. Navigate to the screen.
4. Mount `StaticInAppContentBlockView(..., deferredLoad: true)` — content is already cached.

Calling `prefetch` after the view has mounted and begun its own load provides no benefit. Repeated `prefetch` calls for the same IDs safely coalesce: if the IDs are already cached, no network call is made.

After `identifyCustomer()` the controller's availability cache is cleared. Call `prefetch(ids:)` again to restore warm-cache behavior for the new customer.

### Prefetch in-app content blocks (manager API)

The manager-level prefetch API remains available for existing integrations:

```swift
Exponea.shared.inAppContentBlocksManager?.prefetchPlaceholdersWithIds(ids: ["placeholder_1", "placeholder_2"])
```

Prefer `inAppContentBlocksController` for new work. At SDK initialization, placeholders listed in `inAppContentBlocksPlaceholders` are still prefetched automatically.

> 📘
>
> Calling `anonymize()`, `identifyCustomer()` with new IDs, or `stopIntegration()` clears all stored ETag values and the personalized content cache. ETags persist across app process restarts (cold start) but are cleared when the SDK session is torn down or the customer identity is reset. This ensures requests issued under a new customer identity never carry an ETag derived from a previous identity's response.

### Handle carousel presentation status

If you need to access additional information about content blocks displayed in a carousel, you can use the following methods:

```swift
// returns complete InAppContentBlock structure of shown content block or null
let blockName = carouselView.getShownContentBlock()?.message?.name
// returns zero-base index of shown content block or -1 for empty list
let index = carouselView.getShownIndex()
// returns count of content blocks available for user
let count = carouselView.getShownCount()
```

Receive carousel presentation callbacks by providing a DefaultContentBlockCarouselCallback implementation via the behaviourCallback parameter of the carousel view initializer (see [Customize action behavior](#carousel-view) below). The protocol provides the following methods:

- `onMessageShown(placeholderId:contentBlock:index:count:)` is triggered on each scroll, providing the currently shown content block and its position index.
- `onMessagesChanged(count:messages:)` is triggered after `reload` or when a content block is removed due to user interaction.

### Defer in-app content blocks loading

Placing multiple placeholders on the same screen may have a negative impact on performance. We recommend only loading in-app content blocks that are visible to the user, especially for large scrollable screens.

To add a placeholder to your layout but defer loading of the corresponding in-app content block, enable `deferredLoad` on the `StaticInAppContentBlockView` instance:

```swift
let placeholderView = StaticInAppContentBlockView(placeholder: "placeholder", deferredLoad: true)
```

Then call `load()` when the placeholder becomes visible to the user to trigger the initial non-forced load:
```swift
placeholderView.load()
```

A placeholder doesn't create any web view until it has content to show. The SDK prepares a web view in advance only in these cases:

* On the first app start without in-app content block history, such as after you install the app or update from an SDK version without this behavior.
* When content blocks were rendered on the device recently.
* When the SDK has prefetched content for a placeholder.

Placeholders that stay empty never start the system web view engine.

If the advance preparation delays your first screen on older devices, set `prewarmInAppContentBlocks` to `false` to skip it as well. For details, see [Configuration](https://documentation.bloomreach.com/engagement/docs/ios-sdk-configuration).

> 📘
>
> Use `load()` for the initial trigger and for re-checking content when navigating back to a screen. Use `reload()` only when an explicit force-refresh is required (for example, a pull-to-refresh action). The difference is:
> - `load()` uses the server-side TTL to decide whether a network request is needed. When content hasn't expired, it renders from cache with no network call. When the TTL has expired, the SDK sends a conditional request with an `If-None-Match` header. If the server confirms nothing has changed, it responds with `304 Not Modified` and the cached content is re-displayed without re-downloading the full payload.
> - `reload()` always sends a fresh unconditional network request without an `If-None-Match` header, ignoring any cached state. The stored ETag is updated with the new value from the resulting `200 OK` response.

### Refresh content on screen re-appearance

To ensure that a placeholder re-checks its content when the user navigates back to a screen (for example, after the server-side TTL has expired), call `load()` in `viewWillAppear`:

```swift
override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    placeholderView.load()
}
```

If the server-side content has changed, the server returns `200 OK` with the updated payload, which the SDK processes and renders normally.

### Display in-app content block after content has loaded

You may want to render your app's UI differently depending on whether an in-app content block is available. For example, your layout may depend on the exact dimensions of the in-app content block, which are only known once it has been loaded.

In such use cases you can use the `contentReadyCompletion` on the placeholder view to get notified when an in-app content block has been successfully loaded or no content was found.

```swift
let placeholderView = StaticInAppContentBlockView(placeholder: "placeholder")
placeholderView.contentReadyCompletion = { [weak self] contentLoaded in
    guard let self else { return }
    if contentLoaded {
        let contentWidth = placeholderView.frame.size.width
        let contentHeight = placeholderView.frame.size.height
        // you have exact dimensions for loaded content
    } else {
        // you can hide this view because no In-app content block is available now
        placeholderView.isHidden = true
    }
}
```

In such cases, you can use the `publicHeightUpdate` callback on the placeholder view to get notified when an in-app content block's height changes. The SDK calls it on the main thread, and only after the placeholder has content to show. If the content later goes away, the SDK calls it once more with height `0`.

```swift
let placeholderView = StaticInAppContentBlockView(placeholder: "example_top", deferredLoad: true)
placeholderView.publicHeightUpdate = { calculatorData in
    print(calculatorData.height)
}
```

> 👍
>
> Use `publicHeightUpdate` on the placeholder view rather than `calculator.publicHeightUpdate`. Reading `calculator` creates a web view even when the placeholder has no content to show.

### Customize action behavior

When an in-app content block action (show, click, close, error) is performed, by default, the SDK tracks the appropriate event and, in case of a button click, opens a link. It's possible to customize this behavior.

#### Static view

You can override or customize the default action behavior by setting `behaviourCallback` on the `StaticInAppContentBlockView`.

```swift
// it is recommended to postpone message load if `onMessageShown` usage is crucial for you
// due to cached messages so message could be shown before you set `behaviourCallback`
let placeholderView = StaticInAppContentBlockView(placeholder: "placeholder", deferredLoad: true)

// you can access original callback and invokes it anytime
let originalBehaviour = placeholderView.behaviourCallback
placeholderView.behaviourCallback = CustomInAppContentBlockCallback(originalBehaviour: originalBehaviour)

// `placeholderView` has deferred load, so we trigger the initial non-forced load
placeholderView.load()
```

The callback behavior object must implement `InAppContentBlockCallbackType`. The example below calls the original (default) behavior. This is recommended but not required.

```swift
class CustomInAppContentBlockCallback: InAppContentBlockCallbackType {

    private let originalBehaviour: InAppContentBlockCallbackType

    init(
        originalBehaviour: InAppContentBlockCallbackType
    ) {
        self.originalBehaviour = originalBehaviour
    }

    func onMessageShown(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse) {
        originalBehaviour.onMessageShown(placeholderId: placeholderId, contentBlock: contentBlock)
        let htmlContent = contentBlock.content?.html ?? contentBlock.personalizedMessage?.content?.html
        // you may set this placeholder visible
    }

    func onNoMessageFound(placeholderId: String) {
        originalBehaviour.onNoMessageFound(placeholderId: placeholderId)
        // you may set this placeholder hidden
    }

    func onError(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse?, errorMessage: String) {
        guard let contentBlock else {
            return
        }
        // !!! invoke origBehaviour.onError to track 'error' or call it yourself
        Exponea.shared.trackInAppContentBlockError(
            placeholderId: placeholderId,
            message: contentBlock,
            errorMessage: errorMessage
        )
        // you may set this placeholder hidden and do any fallback
    }

    func onCloseClicked(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse) {
        // !!! invoke origBehaviour.onCloseClicked to track 'close' or call it yourself
        Exponea.shared.trackInAppContentBlockClose(
            placeholderId: placeholderId,
            message: contentBlock
        )
        // placeholder may show another content block if is assigned to placeholder ID
    }

    func onActionClicked(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse, action: ExponeaSDK.InAppContentBlockAction) {
        // content block action has to be tracked for 'click' event
        Exponea.shared.trackInAppContentBlockClick(
            placeholderId: placeholderId,
            action: action,
            message: contentBlock
        )
        // content block action has to be handled for given `action.url`
        handleUrlByYourApp(action.url)
    }

    func onActionClickedSafari(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse, action: ExponeaSDK.InAppContentBlockAction) {
        // content block action has to be tracked for 'click' event
        Exponea.shared.trackInAppContentBlockClick(
            placeholderId: placeholderId,
            action: action,
            message: contentBlock
        )
        // content block action has to be handled for given `action.url`
        handleUrlByYourApp(action.url)
    }
}
```

> 📘
>
> For a working example, see `ConsentIgnoringContentBlockCallback` in [StaticContentBlockRepresentable.swift](https://github.com/exponea/exponea-ios-sdk/blob/main/ExponeaSDK/Example/Features/ContentBlocks/StaticContentBlockRepresentable.swift) in the [Example app for iOS SDK](https://documentation.bloomreach.com/engagement/docs/ios-sdk-example-app). It tracks interactions with the `*WithoutTrackingConsent` methods and opens action links itself.

#### Carousel view

Configure the action behavior of `CarouselInAppContentBlockView` by passing a custom `DefaultContentBlockCarouselCallback` implementation using the `behaviourCallback` parameter of the initializer. The callback object controls the `trackActions` and `overrideDefaultBehavior` flags.

##### trackActions

- Default value: `true`
- If `false`, the SDK won't track `close` and `click` events on banners.

##### overrideDefaultBehavior

- Default value: `false`
- If `true`, the SDK won't open deep links or universal links.

Set these flags on your callback object and pass it to the carousel view initializer:

```swift
CarouselInAppContentBlockView(placeholder: "example_carousel", behaviourCallback: CustomCarouselCallback())
```

The callback behavior object must implement `DefaultContentBlockCarouselCallback`.

```swift
public class CustomCarouselCallback: DefaultContentBlockCarouselCallback {

    public var overrideDefaultBehavior: Bool = false
    public var trackActions: Bool = true

    public func onMessageShown(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse, index: Int, count: Int) {
        // space for custom implementation
    }

    public func onMessagesChanged(count: Int, messages: [ExponeaSDK.InAppContentBlockResponse]) {
        // space for custom implementation
    }

    public func onNoMessageFound(placeholderId: String) {
        // space for custom implementation
    }

    public func onError(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse?, errorMessage: String) {
        // space for custom implementation
    }

    public func onCloseClicked(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse) {
        // space for custom implementation
    }

    public func onActionClickedSafari(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse, action: ExponeaSDK.InAppContentBlockAction) {
        // space for custom implementation
    }

    public func onHeightUpdate(placeholderId: String, height: CGFloat) {
        // Triggered when a carousel changed its height.
    }
}
```

### Override button action type in HTML message

The SDK automatically processes button action URLs as follows:

* If the URL starts with `http` or `https`, the action type is set to `browser`.
* In all other cases, the action type is set to `deep-link`.

It's possible to override this behavior by explicitly specifying the optional attribute `data-actiontype` with one of the following values:

* `browser` - web URL, to be opened in a browser
* `deep-link` - custom URL scheme or Universal Link, to be processed by the app accordingly

You can do this in the HTML builder by inserting the `data-actiontype` attribute as in the example below:

```html
<div class="bee-block bee-block-4 bee-button">
   <div data-link="https://example.com" data-actiontype="browser" style="font-size: 14px; background-color: #f84cac; border-bottom: 0px solid transparent; border-left: 0px solid transparent; border-radius: 4px; border-right: 0px solid transparent; border-top: 0px solid transparent; color: #ffffff; direction: ltr; font-family: inherit; font-weight: 700; max-width: 100%; padding-bottom: 4px; padding-left: 18px; padding-right: 18px; padding-top: 4px; width: auto; display: inline-block;" class="bee-button-content"><span style="word-break: break-word; font-size: 14px; line-height: 200%;">Action</span></div>
</div>
```

The SDK also supports the `data-actiontype` attribute in `<a>` elements for compatibility with the Visual builder:

```html
<div class="bee-block bee-block-4 bee-button">
   <a data-link="https://example.com" data-actiontype="deep-link">Click me</a>
</div>
```

In the Visual builder, you can set the action type as follows:

1) In the preview, select the button you want to override the action type for
2) In the editor on the right side, scroll down to the `Attributes` section
3) Click on `ADD NEW ATTRIBUTE`
4) Select `data-actiontype`
5) Insert a value (either `browser` or  `deep-link`)

![Screenshot](https://raw.githubusercontent.com/exponea/exponea-ios-sdk/main/Documentation/images/actiontype.png)

### Customize presentation

If the default UI presentation of the `StaticInAppContentBlockView` doesn't fit the UX design of your app, you can create a `UIView` element that wraps the existing `StaticInAppContentBlockView` instance.

The exact implementation will depend on your use case but should, in general, have the following four elements:

1. Prepare a `StaticInAppContentBlockView` instance with deferred loading enabled, and set `behaviourCallback` (you will implement the behavior in the next step):
```swift
class CustomView: UIViewController {

    lazy var placeholder = StaticInAppContentBlockView(placeholder: "placeholder_1", deferredLoad: true)

    override func viewDidLoad() {
        super.viewDidLoad()
        placeholder.behaviourCallback = CustomBehaviourCallback(
            placeholder.behaviourCallback,
            placeholder,
            self
        )
        placeholder.load()
    }
}
```
2. Implement `InAppContentBlockCallbackType` with the desired behavior:
```swift
class CustomBehaviourCallback: InAppContentBlockCallbackType {

    private let originalBehaviour: InAppContentBlockCallbackType
    private let ownerView: StaticInAppContentBlockView
    private let viewDelegate: InAppCbViewDelegate

    init(
        _ originalBehaviour: InAppContentBlockCallbackType,
        _ ownerView: StaticInAppContentBlockView,
        _ viewDelegate: InAppCbViewDelegate
    ) {
        self.originalBehaviour = originalBehaviour
        self.ownerView = ownerView
        self.viewDelegate = viewDelegate
    }

    func onMessageShown(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse) {
        // Calling originalBehaviour tracks 'show' event and opens URL
        originalBehaviour.onMessageShown(placeholderId: placeholderId, contentBlock: contentBlock)
        viewDelegate.showMessage(contentBlock)
    }

    func onNoMessageFound(placeholderId: String) {
        viewDelegate.showNoMessage()
    }

    func onError(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse?, errorMessage: String) {
        // Calling originalBehaviour tracks 'error' event
        originalBehaviour.onError(placeholderId: placeholderId, contentBlock: contentBlock, errorMessage: errorMessage)
        viewDelegate.showError()
    }

    func onCloseClicked(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse) {
        // Calling originalBehaviour tracks 'close' event
        originalBehaviour.onCloseClicked(placeholderId: placeholderId, contentBlock: contentBlock)
        viewDelegate.hideMe()
    }

    func onActionClicked(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse, action: ExponeaSDK.InAppContentBlockAction) {
        // Calling originalBehaviour tracks 'click' event
        originalBehaviour.onActionClicked(placeholderId: placeholderId, contentBlock: contentBlock, action: action)
    }

    func onActionClickedSafari(placeholderId: String, contentBlock: ExponeaSDK.InAppContentBlockResponse, action: ExponeaSDK.InAppContentBlockAction) {
        // Calling originalBehaviour tracks 'click' event and opens in SFSafariViewController
        originalBehaviour.onActionClickedSafari(placeholderId: placeholderId, contentBlock: contentBlock, action: action)
    }
}
```
3. Implement a view delegate in your custom view to display the in-app content block:
```swift
protocol InAppCbViewDelegate {
    func showMessage(_ contentBlock: ExponeaSDK.InAppContentBlockResponse)
    func showNoMessage()
    func showError()
    func hideMe()
}

class CustomView: UIViewController, InAppCbViewDelegate {
    /// Update your customized content.
    /// This method could be called multiple times for every content block update, especially in case multiple messages are assigned to given "placeholder_1" ID
    func showMessage(_ contentBlock: ExponeaSDK.InAppContentBlockResponse) {
        // ...
    }
}
```
4. Call `invokeActionClick` on the placeholder manually. For example, if `CustomView` contains a `UIButton` that is registered with `addTarget` for action URL and is calling the `onMyActionClick` method:
```swift
@objc func onMyActionClick(sender: UIButton) {
    // retrieve `actionUrl` from extended UIButton or stored in some private field, it is up to you
    let actionUrl = getActionUrl(sender)
    placeholder.invokeActionClick(actionUrl: actionUrl)
}
```
### Customize carousel view filtration and sorting

A carousel view filters available content blocks in the same way as a placeholder view:

- The content block must meet the `Display` setting configured in the {user.mkg} web app
- The content must be valid and supported by the SDK

The order in which content blocks are displayed is determined by:

1. By the `Priority` setting, descending
2. By the `Name`, ascending (alphabetically)

You can extend `CarouselInAppContentBlockView` to override methods such as `func filterContentBlocks(placeholder: String, continueCallback: TypeBlock<[InAppContentBlockResponse]>?, expiredCompletion: EmptyBlock?)` and `func sortContentBlocks(data: [StaticReturnData]) -> [StaticReturnData]`. For an example implementation, see [`ExampleFilteredCarouselView`](https://github.com/exponea/exponea-ios-sdk/blob/main/ExponeaSDK/Example/Features/ContentBlocks/ExampleCarouselViews.swift) in the [Example app for iOS SDK](https://documentation.bloomreach.com/engagement/docs/ios-sdk-example-app).

```swift
class CustomCarouselView: CarouselInAppContentBlockView {
    override func filterContentBlocks(placeholder: String, continueCallback: TypeBlock<[InAppContentBlockResponse]>?, expiredCompletion: EmptyBlock?) {
        super.filterContentBlocks(placeholder: placeholder) { data in
            let customFilter = data.filter { !$0.name.contains("test") } // custom filter
            continueCallback?(customFilter) // data passed through this callback will be applied
        } expiredCompletion: {
            expiredCompletion?() // If you want to log expired messages or something, you can put it to this place
        }
    }

    override func sortContentBlocks(data: [StaticReturnData]) -> [StaticReturnData] {
        let origin = super.sortContentBlocks(data: data) // our filter + your update
        return origin.sorted(by: { $0.tag < $1.tag })
        
        ========= OR =========
        
        return data.sorted(by: { $0.tag < $1.tag }) // just your filter update
    }
}
```

> ❗️
>
> A carousel view accepts the results from the filtration and sorting implementations. Ensure that you return all wanted items as result from your implementations to avoid any missing items.

> ❗️
>
> A carousel view can be configured with `maxMessagesCount`. Any value higher than zero applies a maximum number of content blocks displayed, independently of the number of results from filtration and sorting methods. So if you return 10 items from filtration and sorting method but `maxMessagesCount` is set to 5 then only first 5 items from your results.


## Troubleshooting

This section provides helpful pointers for troubleshooting in-app content blocks issues.

> 👍 Enable Verbose Logging
> The SDK logs a lot of information in verbose mode while loading in-app content blocks. When troubleshooting in-app content block issues, first ensure to [set the SDK's log level](https://documentation.bloomreach.com/engagement/docs/ios-sdk-setup#log-level) to `.verbose`.

### In-app content block not displayed

- The SDK can only display an in-app content block after it has been fully loaded (including its content, any images, and its height). Therefore, the in-app content block may only show in the app after a delay.
- Always ensure that the placeholder IDs in the in-app content block configuration (in the {user.mkg} web app) and in your mobile app match.
- If the backend environment doesn't support conditional revalidation yet (no `ETag` header returned), the SDK operates identically to its previous behavior: no `If-None-Match` header is sent and the full payload is downloaded on every TTL re-fetch. No configuration change is needed.

### ETag cache granularity

Conditional revalidation uses batch-level ETag keys derived from the exact set of message IDs included in each network request. This is a deliberate trade-off for the current release:

- For static placeholders batched together, the ID set can vary between queue ticks. This means that a previously stored ETag may not be reused even when content is unchanged.
- For embedded list placeholders, ETag is sent only on pure TTL revalidation (when the expired set exactly matches the blocks being fetched). Mixed fresh and expired blocks in one call skip ETag and fetch unconditionally.
- When one placeholder in a static batch calls `reload()`, the entire batch skips conditional revalidation for that tick.

These cases never serve stale content; they may issue a full fetch where a 304 would have been possible. Finer per-block ETag keys are a possible future improvement.

### In-app content block shows incorrect image

- To reduce the number of API calls and fetching time of in-app content blocks, the SDK caches the images contained in content blocks. Once the SDK downloads an image, an image with the same URL may not be downloaded again. If a content block contains a new image with the same URL as a previously used image, the previous image is displayed since it was already cached. For this reason, we recommend always using different URLs for different images.

### Log messages

While troubleshooting in-app content block issues, you can find useful information in the messages logged by the SDK at verbose log level. Look for messages similar to the ones below:

1. ```
    InAppCB: Placeholder ["placeholder"] has invalid state - action or message is invalid.
    ```
    Data for the message is nil. Try to call `.load()` to trigger a non-forced re-check, or `.reload()` to force a full re-fetch.

2. ```
    InAppCB: Unknown action URL: ["url"]
    ```
    Invalid action URL. Verify the URL for the content block in the {user.mkg} web app.
3. ```
    InAppCB: Manual action ["actionUrl"] invoked on placeholder ["placeholder"]
    ```
    This log message informs you which action/URL was called.
4.  ```
    WebActionManager error ["error"] and [HTML] Action URL ["url"] cannot be found as action
    ```
    Invalid URL or action can't be found. Check for a typo in the action name.
5. ```
    [HTML] Unknown action URL: ["url"]
    ```
    Invalid action - verify that the name is correct.
6. ```
    [HTML] Action ["url"] has been handled
    ```
    Everything is set up correctly.

7. ```
    ICB: 304 Not Modified — cache hit for placeholder(s): ["placeholder"]
    ```
    The server confirmed that the cached content is still current. No new payload was downloaded and the existing cached content is being re-displayed. This is expected behavior after a TTL-driven re-fetch when content hasn't changed on the backend.

