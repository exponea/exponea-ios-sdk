//
//  ExponeaInternal+Tracking.swift
//  ExponeaSDK
//
//  Created by Dominik Hadl on 28/05/2018.
//  Copyright © 2018 Exponea. All rights reserved.
//

import Foundation
import UIKit
import UserNotifications
#if canImport(ExponeaSDKShared)
import ExponeaSDKShared
#endif

extension ExponeaInternal {
    /// Adds new events to a customer. All events will be stored into coredata
    /// until it will be flushed (send to api).
    ///
    /// - Parameters:
    ///     - properties: Object with event values.
    ///     - timestamp: Unix timestamp when the event was created.
    ///     - eventType: Name of event
    public func trackEvent(properties: [String: JSONConvertible], timestamp: Double?, eventType: String?) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            var data: [DataType] = [.properties(properties.mapValues({ $0.jsonValue })), .timestamp(timestamp)]

            // If event type was provided, use it
            if let eventType = eventType {
                data.append(.eventType(eventType))
            }

            // Do the actual tracking
            try dependencies.trackingManager.track(.customEvent, with: data)
        }
    }

    /// Adds new payment event to a customer.
    ///
    /// - Parameters:
    ///     - properties: Object with event values.
    ///     - timestamp: Unix timestamp when the event was created.
    public func trackPayment(properties: [String: JSONConvertible], timestamp: Double?) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            let data: [DataType] = [.properties(properties.mapValues({ $0.jsonValue })), .timestamp(timestamp)]

            // Do the actual tracking
            try dependencies.trackingManager.track(.payment, with: data)
        }
    }

    /// Update the informed properties to a specific customer.
    /// All properties will be stored into coredata until it will be flushed (send to api).
    ///
    /// - Parameters:
    ///     - customerId: Specify your customer with external id, for example an email address.
    ///     - properties: Object with properties to be updated.
    ///     - timestamp: Unix timestamp when the event was created.
    @available(*, deprecated, message: "Use identifyCustomer(context:properties:timestamp:) with CustomerIdentity(customerIds:jwtToken:) instead.")
    public func identifyCustomer(customerIds: [String: String]?,
                                 properties: [String: JSONConvertible],
                                 timestamp: Double?) {
        executeSafelyWithDependencies { [weak self] dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            let previousCustomerIds = dependencies.trackingManager.customerIds
            var data: [DataType] = [.properties(properties.mapValues({ $0.jsonValue })), .timestamp(timestamp)]
            if var ids = customerIds {
                // Check for overriding cookie
                if ids["cookie"] != nil {
                    Exponea.logger.log(.warning, message: """
                    You should never set cookie ID directly on a customer. Ignoring.
                    """)
                }
                ids["cookie"] = previousCustomerIds["cookie"]
                data.append(.customerIds(ids))
            }
            try dependencies.trackingManager.track(.identifyCustomer, with: data)
            if let ids = customerIds, !ids.isEmpty,
               icbCacheNeedsReset(incomingIds: ids, currentIds: previousCustomerIds) {
                self?.concreteICBController?.prepareForCustomerChange()
                (dependencies.inAppContentBlocksManager as? InAppContentBlocksManager)?.onCustomerIdentified()
            }
            Exponea.shared.telemetryManager?.report(eventWithType: .identifyCustomer, properties: [:])
        }
    }
    
    /// Identifies a customer with authentication context.
    /// Use this method when working with Stream JWT authentication.
    ///
    /// - Parameters:
    ///   - context: Authentication context containing customer IDs and optional JWT token.
    ///   - properties: Customer properties to track.
    ///   - timestamp: Optional Unix timestamp when the event was created.
    public func identifyCustomer(
        context: CustomerIdentity,
        properties: [String: JSONConvertible],
        timestamp: Double?
    ) {
        executeSafelyWithDependencies { [weak self] dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            
            if case .stream = dependencies.configuration.integrationConfig.type,
               let jwtManager = self?.jwtAuthManager {
                jwtManager.clearSync()
                if let jwtToken = context.jwtToken {
                    jwtManager.setTokenSync(jwtToken)
                } else {
                    Exponea.logger.log(.verbose, message: "JWT: Token cleared during identify without new token")
                }
            }
            
            let previousCustomerIds = dependencies.trackingManager.customerIds
            var data: [DataType] = [.properties(properties.mapValues({ $0.jsonValue })), .timestamp(timestamp)]
            
            // Only add customer IDs if provided (non-empty)
            if !context.customerIds.isEmpty {
                var ids = context.customerIds
                
                // Check for overriding cookie
                if ids["cookie"] != nil {
                    Exponea.logger.log(.warning, message: """
                    You should never set cookie ID directly on a customer. Ignoring.
                    """)
                }
                ids["cookie"] = previousCustomerIds["cookie"]
                data.append(.customerIds(ids))
            }
            
            try dependencies.trackingManager.track(.identifyCustomer, with: data)
            if !context.customerIds.isEmpty,
               icbCacheNeedsReset(incomingIds: context.customerIds, currentIds: previousCustomerIds) {
                self?.concreteICBController?.prepareForCustomerChange()
                (dependencies.inAppContentBlocksManager as? InAppContentBlocksManager)?.onCustomerIdentified()
            }
            Exponea.shared.telemetryManager?.report(eventWithType: .identifyCustomer, properties: [:])
        }
    }

    // MARK: Push Notifications

    /// Tracks the push notification token to Exponea API with struct.
    ///
    /// - Parameter token: Token data.
    public func trackPushToken(_ token: Data) {
        // Convert token data to String
        trackPushToken(token.tokenString)
    }

    /// Tracks the push notification token to Exponea API with string.
    ///
    /// - Parameter token: String containing the push notification token.
    ///                    Under `.everyLaunch`, only one automatic `notification_state`
    ///                    is allowed per app run. Calling this method uses that allowance,
    ///                    so the SDK will skip its own automatic track on subsequent init
    ///                    or foreground checks until the app is restarted.
    public func trackPushToken(_ token: String) {
        trackPushTokenInternal(token)
    }

    /// Tracks the push notification token to Exponea API with string.
    ///
    /// - Parameter token: String containing the push notification token.
    ///                    If nil, no `notification_state` event is tracked and an error is logged;
    ///                    the existing push token is **not** deleted.
    ///                    Under `.everyLaunch`, only one automatic `notification_state`
    ///                    is allowed per app run. A non-nil call uses that allowance, so the SDK
    ///                    will skip its own automatic track on subsequent init or foreground checks
    ///                    until the app is restarted; a nil call does not.
    @available(*, deprecated, message: "Please use trackPushToken(_ token: String) instead.")
    public func trackPushToken(_ token: String?) {
        trackPushTokenInternal(token)
    }

    private func trackPushTokenInternal(_ token: String?) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            UNAuthorizationStatusProvider.current.isAuthorized { authorized in
                // Do the actual tracking
                self.executeSafely {
                    guard !IntegrationManager.shared.isStopped else {
                        Exponea.logger.log(.error, message: "trackPushToken failed, Exponea is stopped")
                        return
                    }
                    try dependencies.trackingManager.trackNotificationState(
                        pushToken: token,
                        isValid: authorized,
                        description: authorized ? "Permission granted" : "Permission denied"
                    )
                    // trackNotificationState just logs and returns on a nil token (it does not
                    // delete anything), so only mark the once-per-process `.everyLaunch` session as
                    // satisfied when a token was actually sent — otherwise a nil-token call would
                    // silently suppress the legitimate automatic track for the rest of the process.
                    if token != nil {
                        dependencies.notificationsManager.markEveryLaunchSessionTracked()
                    }
                }
            }
        }
    }

    /// Tracks the push notification clicked event to Exponea API.
    /// Event is tracked if one or both conditions met:
    //     - parameter 'has_tracking_consent' has TRUE value
    //     - provided action url has TRUE value of query parameter 'xnpe_force_track'
    public func trackPushOpened(with userInfo: [AnyHashable: Any]) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackClickedPush(data: userInfo as AnyObject, mode: .CONSIDER_CONSENT)
        }
    }

    /// Tracks the push notification clicked event to Exponea API.
    /// Event is tracked even if  notification and action link have not a tracking consent.
    public func trackPushOpenedWithoutTrackingConsent(with userInfo: [AnyHashable: Any]) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackClickedPush(data: userInfo as AnyObject, mode: .IGNORE_CONSENT)
        }
    }

    public func trackPushReceived(content: UNNotificationContent) {
        guard let userInfo = readUserInfo(content) else {
            Exponea.logger.log(.error, message: " No user info object from notification.")
            return
        }
        trackPushReceived(userInfo: userInfo)
    }

    public func trackPushReceived(userInfo: [AnyHashable: Any]) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackDeliveredPush(
                data: self.readNotificationData(from: userInfo),
                mode: .CONSIDER_CONSENT
            )
        }
    }

    public func trackPushReceivedWithoutTrackingConsent(content: UNNotificationContent) {
        guard let userInfo = readUserInfo(content) else {
            Exponea.logger.log(.error, message: " No user info object from notification.")
            return
        }
        trackPushReceivedWithoutTrackingConsent(userInfo: userInfo)
    }

    public func trackPushReceivedWithoutTrackingConsent(userInfo: [AnyHashable: Any]) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackDeliveredPush(
                data: self.readNotificationData(from: userInfo),
                mode: .IGNORE_CONSENT
            )
        }
    }

    private func readUserInfo(_ content: UNNotificationContent) -> [AnyHashable: Any]? {
        guard let userInfo = (content.mutableCopy() as? UNMutableNotificationContent)?.userInfo else {
            Exponea.logger.log(
                .error,
                message: "Failed to prepare data for delivered push notification:" +
                    " Unable to get user info object from notification."
            )
            return nil
        }
        return userInfo
    }

    private func readNotificationData(from source: [AnyHashable: Any]) -> NotificationData {
        var notificationData = NotificationData.deserialize(
            attributes: source["attributes"] as? [String: Any] ?? [:],
            campaignData: source["url_params"] as? [String: Any] ?? [:],
            consentCategoryTracking: source["consent_category_tracking"] as? String ?? nil,
            hasTrackingConsent: GdprTracking.readTrackingConsentFlag(source["has_tracking_consent"])
        ) ?? NotificationData()

        let timestamp = notificationData.timestamp
        let sentTimestamp = notificationData.sentTimestamp ?? 0
        let deliveredTimestamp = timestamp <= sentTimestamp ? sentTimestamp + 1 : timestamp
        notificationData.timestamp = deliveredTimestamp
        return notificationData
    }

    // MARK: Sessions
    public func trackSessionStart() {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingManager.manualSessionStart()
        }
    }

    public func trackSessionEnd() {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingManager.manualSessionEnd()
        }
    }

    // MARK: Campaign data

    public func trackCampaignClick(url: URL, timestamp: Double?) {
        trackCampaignData(data: CampaignData(url: url), timestamp: timestamp)
    }

    @discardableResult
    public func handleUniversalLink(_ userActivity: NSUserActivity) -> Bool {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb,
              let incomingURL = userActivity.webpageURL else {
            return false
        }
        trackCampaignClick(url: incomingURL, timestamp: nil)
        return true
    }

    func trackCampaignData(data: CampaignData, timestamp: Double?) {
        guard !IntegrationManager.shared.isStopped else {
            Exponea.logger.log(.error, message: "Campaign event not tracked, SDK is stopping")
            return
        }
        Exponea.logger.log(.verbose, message: "Tracking campaign data: \(data.description)")
        executeSafelyWithDependencies { dependencies in
            // Create initial data
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            // url and payload is required for campaigns, but missing in notifications
            if data.isValid {
                // Do the actual tracking
                var properties = data.trackingData
                properties["platform"] = .string("ios")
                try dependencies.trackingManager.track(.campaignClick, with: [.properties(properties)])
            }
            if dependencies.configuration.automaticSessionTracking {
                // Campaign click should result in new session, unless there is an active session
                dependencies.trackingManager.ensureAutomaticSessionStarted()
                // If the session was tracked before tracking campaign click, amend it
                if try dependencies.trackingManager.hasPendingEvent(ofType: Constants.EventTypes.sessionStart,
                                                                withMaxAge: Constants.Session.sessionUpdateThreshold) {
                    Exponea.logger.log(.verbose, message: "Amending session start event with campaign data")
                    try dependencies.trackingManager.updateLastPendingEvent(
                        ofType: Constants.EventTypes.sessionStart,
                        with: .properties(data.trackingData)
                    )
                } else {
                    // store campaign click for upcoming session track
                    dependencies.campaignRepository.set(data)
                }
            }
        }
    }

    /// Handles push notification opened - user action for alert notifications, delivery into app for silent pushes.
    /// This method will parse the data, track it and perform actions if needed.
    public func handlePushNotificationOpened(response: UNNotificationResponse) {
        handlePushNotificationOpened(
            userInfo: response.notification.request.content.userInfo,
            actionIdentifier: response.actionIdentifier
        )
    }

    /// Handles push notification opened - user action for alert notifications, delivery into app for silent pushes.
    /// This method will parse the data, track it and perform actions if needed.
    /// Event is tracked if one or both conditions met:
    //     - parameter 'has_tracking_consent' has TRUE value
    //     - provided action url has TRUE value of query parameter 'xnpe_force_track'
    public func handlePushNotificationOpened(userInfo: [AnyHashable: Any], actionIdentifier: String? = nil) {
        guard Exponea.isExponeaNotification(userInfo: userInfo) else {
            Exponea.logger.log(.verbose, message: "Skipping non-Exponea notification")
            return
        }
        guard !IntegrationManager.shared.isStopped else {
            Exponea.logger.log(.verbose, message: "Skipping notification, SDK is stopping")
            return
        }
        executeSafelyWithDependencies { dependencies in
            dependencies.notificationsManager.handlePushOpened(
                userInfoObject: userInfo as AnyObject?,
                actionIdentifier: actionIdentifier
            )
        }
    }

    /// Handles push notification opened - user action for alert notifications, delivery into app for silent pushes.
    /// This method will parse the data, track it and perform actions if needed.
    /// Event is tracked even if Notification and button link have not a tracking consent.
    public func handlePushNotificationOpenedWithoutTrackingConsent(userInfo: [AnyHashable: Any], actionIdentifier: String? = nil) {
        guard Exponea.isExponeaNotification(userInfo: userInfo) else {
            Exponea.logger.log(.verbose, message: "Skipping non-Exponea notification")
            return
        }
        executeSafelyWithDependencies { dependencies in
            dependencies.notificationsManager.handlePushOpenedWithoutTrackingConsent(
                userInfoObject: userInfo as AnyObject?,
                actionIdentifier: actionIdentifier
            )
        }
    }

    /// Handles push notification token registration - compared to trackPushToken respects requirePushAuthorization
    public func handlePushNotificationToken(token: String) {
        // Persist the token to a crash-survivable buffer BEFORE going
        // through `executeSafelyWithDependencies`. The existing
        // `ExpoInitManager.actionBlocks` path handles the
        // pre-init in-memory queue (fires after configure) but is lost
        // on process crash; `PreInitTokenBuffer` covers that gap.
        // Calls made post-configure still persist, which is harmless
        // because `PushNotificationManager.init` only drains on startup.
        if !isConfigured {
            PreInitTokenBuffer.shared.buffer(token: token)
        }
        executeSafelyWithDependencies { dependencies in
            dependencies.notificationsManager.handlePushTokenRegistered(token: token)
        }
    }

    /// Handles push notification token registration - compared to trackPushToken respects requirePushAuthorization
    public func handlePushNotificationToken(deviceToken: Data) {
        // See `handlePushNotificationToken(token:)`.
        if !isConfigured {
            PreInitTokenBuffer.shared.buffer(token: deviceToken.tokenString)
        }
        executeSafelyWithDependencies { dependencies in
            dependencies.notificationsManager.handlePushTokenRegistered(
                dataObject: deviceToken as AnyObject?
            )
        }
    }

    public func trackCurrentPushNotificationToken() {
        executeSafelyWithDependencies { dependencies in
            dependencies.notificationsManager.verifyPushStatusAndTrackPushToken()
        }
    }

    // MARK: Flushing
    /// This method can be used to manually flush all available data to Exponea.
    public func flushData() {
        flushData(completion: nil)
    }

    /// This method can be used to manually flush all available data to Exponea.
    /// Once the SDK is configured and not concurrently being stopped, the completion is always
    /// invoked on the main thread on the happy data-upload path and on the public-API
    /// short-circuit paths (SDK stopped, prior internal exception, insufficient authorization).
    /// The existing flushing-pipeline short-circuits (no internet, already in progress, empty
    /// queue) continue to deliver their typed `FlushResult` cases. On the public-API
    /// short-circuits no flush is performed and `FlushResult.error(_:)` carries the underlying
    /// `ExponeaError` so callers (including wrapper SDKs) can diagnose the cause.
    /// Calls placed before `configure(...)` finishes are queued; the callback fires when
    /// configuration completes if the deferred call succeeds. Deferred failures (insufficient
    /// authorization, prior internal exception, NSException during deferred execution) are
    /// logged via `Exponea.logger` and may not surface in the callback.
    public func flushData(completion: ((FlushResult) -> Void)?) {
        if IntegrationManager.shared.isStopped {
            Exponea.logger.log(.warning, message: "flushData skipped: SDK is stopped")
            DispatchQueue.main.async { completion?(.error(ExponeaError.isStopped)) }
            return
        }
        executeSafelyWithDependencies({ dependencies, _ in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            // Trampoline the inner completion onto the main queue so callers see a single,
            // consistent threading contract regardless of which internal short-circuit the
            // flushing pipeline takes (caller thread, background reachability check, etc.).
            // Normalize the inner stopped-state ExponeaError so the public API exposes a single
            // case (`.isStopped`) regardless of which guard caught the stopped flag first.
            dependencies.flushingManager.flushData(completion: { result in
                let normalized: FlushResult
                if case .error(let err as ExponeaError) = result, case .stoppedProcess = err {
                    normalized = .error(ExponeaError.isStopped)
                } else {
                    normalized = result
                }
                DispatchQueue.main.async { completion?(normalized) }
            })
        }, completion: flushDataSafetyHandler(completion: completion))
    }

    // MARK: Anonymize

    /// Anonymizes the user and starts tracking as if the app was just installed.
    /// All customer identification (including cookie) will be permanently deleted.
    public func anonymize() {
        anonymize(completion: nil)
    }

    /// Anonymizes the user with an optional completion callback.
    /// In Stream mode, pending events are flushed with the current JWT before the identity is cleared.
    /// Once the SDK is configured and not concurrently being stopped, the completion is always
    /// invoked on the main thread on the happy path (after the anonymize and optional flush
    /// finish) and on the public-API short-circuit paths (SDK stopped via `stopIntegration`,
    /// prior internal exception). On the short-circuit paths no anonymize is performed and the
    /// callback signals only that the call has been resolved.
    /// Calls placed before `configure(...)` finishes are queued; the callback fires when
    /// configuration completes if the deferred call succeeds. Deferred failures (prior internal
    /// exception, NSException during deferred execution) are logged via `Exponea.logger` and may
    /// not surface in the callback.
    public func anonymize(completion: (() -> Void)?) {
        Exponea.logger.log(.verbose, message: "Basic anonymisation requested")
        if IntegrationManager.shared.isStopped {
            Exponea.logger.log(.warning, message: "anonymize skipped: SDK is stopped")
            DispatchQueue.main.async { completion?() }
            return
        }
        executeSafelyWithDependencies({ dependencies, _ in
            self.performAnonymize(
                dependencies: dependencies,
                exponeaIntegrationType: dependencies.configuration.mainProject,
                exponeaProjectMapping: (dependencies.configuration.integrationConfig as? Exponea.ProjectSettings)?.projectMapping,
                completion: completion
            )
        }, completion: anonymizeSafetyHandler(completion: completion))
    }

    /// Anonymizes the user and starts tracking as if the app was just installed.
    /// All customer identification (including cookie) will be permanently deleted.
    /// Switches tracking into provided exponeaProject
    @available(*, deprecated, message: """
        Please use following function instead:
        func anonymize(exponeaIntegrationType: any ExponeaIntegrationType, exponeaProjectMapping: [EventType: [ExponeaProject]]? = nil) throws
    """)
    public func anonymize(
        exponeaProject: ExponeaProject,
        projectMapping: [EventType: [ExponeaProject]]?
    ) {
        Exponea.logger.log(.verbose, message: "Anonymisation requested with \(exponeaProject) and \(String(describing: projectMapping))")
        executeSafelyWithDependencies { dependencies in
            self.performAnonymize(
                dependencies: dependencies,
                exponeaIntegrationType: exponeaProject,
                exponeaProjectMapping: projectMapping,
                completion: nil
            )
        }
    }
    
    /// Use exponeaProjectMapping when integrating with project token, not stream ID
    public func anonymize(
        exponeaIntegrationType: any ExponeaIntegrationType,
        exponeaProjectMapping: [EventType: [ExponeaProject]]? = nil
    ) {
        anonymize(
            exponeaIntegrationType: exponeaIntegrationType,
            exponeaProjectMapping: exponeaProjectMapping,
            completion: nil
        )
    }
    
    /// Use exponeaProjectMapping when integrating with project token, not stream ID.
    /// Once the SDK is configured and not concurrently being stopped, the completion is always
    /// invoked on the main thread on the happy path (after the anonymize and optional flush
    /// finish) and on the public-API short-circuit paths (SDK stopped via `stopIntegration`,
    /// prior internal exception). On the short-circuit paths no anonymize is performed and the
    /// callback signals only that the call has been resolved.
    /// Calls placed before `configure(...)` finishes are queued; the callback fires when
    /// configuration completes if the deferred call succeeds. Deferred failures (prior internal
    /// exception, NSException during deferred execution) are logged via `Exponea.logger` and may
    /// not surface in the callback.
    public func anonymize(
        exponeaIntegrationType: any ExponeaIntegrationType,
        exponeaProjectMapping: [EventType: [ExponeaProject]]? = nil,
        completion: (() -> Void)?
    ) {
        Exponea.logger.log(.verbose, message: "Anonymisation requested with \(exponeaIntegrationType) and \(String(describing: exponeaProjectMapping))")
        if IntegrationManager.shared.isStopped {
            Exponea.logger.log(.warning, message: "anonymize skipped: SDK is stopped")
            DispatchQueue.main.async { completion?() }
            return
        }
        executeSafelyWithDependencies({ dependencies, _ in
            self.performAnonymize(
                dependencies: dependencies,
                exponeaIntegrationType: exponeaIntegrationType,
                exponeaProjectMapping: exponeaProjectMapping,
                completion: completion
            )
        }, completion: anonymizeSafetyHandler(completion: completion))
    }

    /// Builds a safety completion handler for `flushData(completion:)` that delivers the user
    /// completion on the main thread on every short-circuit path raised by
    /// `executeSafelyWithDependencies<Bool>`. The `.success` branch is unreachable today
    /// (`flushingManager.flushData` fires the user completion directly) but still delivers the
    /// callback as a forward-compatibility safeguard.
    private func flushDataSafetyHandler(
        completion: ((FlushResult) -> Void)?
    ) -> CompletionHandler<Bool> {
        return { result in
            switch result {
            case .success:
                Exponea.logger.log(
                    .warning,
                    message: "flushData: unexpected .success on safety completion handler"
                )
                DispatchQueue.main.async { completion?(.success(0)) }
            case .failure(let error):
                Exponea.logger.log(
                    .warning,
                    message: "flushData short-circuited: \(error.localizedDescription)"
                )
                DispatchQueue.main.async { completion?(.error(error)) }
            }
        }
    }

    /// Builds a safety completion handler for the `anonymize(...)` overloads that delivers the
    /// user completion on the main thread on every short-circuit path raised by
    /// `executeSafelyWithDependencies<Bool>`. The `.success` branch is unreachable today
    /// (`performAnonymize` fires the user completion directly) but still delivers the callback
    /// as a forward-compatibility safeguard.
    private func anonymizeSafetyHandler(
        completion: (() -> Void)?
    ) -> CompletionHandler<Bool> {
        return { result in
            switch result {
            case .success:
                Exponea.logger.log(
                    .warning,
                    message: "anonymize: unexpected .success on safety completion handler"
                )
                DispatchQueue.main.async { completion?() }
            case .failure(let error):
                Exponea.logger.log(
                    .warning,
                    message: "anonymize short-circuited: \(error.localizedDescription)"
                )
                DispatchQueue.main.async { completion?() }
            }
        }
    }

    private func performAnonymize(
        dependencies: Dependencies,
        exponeaIntegrationType: any ExponeaIntegrationType,
        exponeaProjectMapping: [EventType: [ExponeaProject]]?,
        completion: (() -> Void)?
    ) {
        Exponea.logger.log(.verbose, message: "Anonymisation request proceeding")
        do {
            if dependencies.configuration.automaticSessionTracking {
                try dependencies.trackingManager.track(.sessionEnd, with: [.timestamp(Date().timeIntervalSince1970)])
            }
        } catch {
            Exponea.logger.log(.error, message: "Failed to track session_end during anonymize: \(error.localizedDescription)")
        }

        // Invalidate push token for the current (old) customer before flush,
        // so the invalidation event is included in the pre-anonymize flush while JWT is still valid.
        do {
            try dependencies.trackingManager.trackNotificationState(
                pushToken: dependencies.trackingManager.customerPushToken,
                isValid: false,
                description: "Invalidated"
            )
        } catch {
            Exponea.logger.log(.error, message: "Failed to invalidate push token during anonymize: \(error.localizedDescription)")
        }

        let shouldFlush = dependencies.configuration.usesStreamIntegration
            && (self.jwtAuthManager?.currentTokenSnapshot != nil || self.jwtAuthManager?.hasErrorHandler == true)

        let completeAnonymize: () -> Void = { [weak self] in
            guard !IntegrationManager.shared.isStopped else {
                Exponea.logger.log(.warning, message: "Anonymize aborted, SDK is stopping")
                DispatchQueue.main.async { completion?() }
                return
            }

            dependencies.inAppMessagesManager.anonymize()
            dependencies.appInboxManager.clear()
            self?.concreteICBController?.prepareForAnonymize()
            dependencies.inAppContentBlocksManager.anonymize()
            SegmentationManager.shared.anonymize()
            // Pending getSegments callers get an empty list, as on Android.
            self?.manualSegmentationManager?.anonymize()
            dependencies.campaignRepository.clear()
            FileCache.shared.clear()
            MobileBundleLoader.shared.clear()

            self?.jwtAuthManager?.clearSync()
            Exponea.logger.log(.verbose, message: "JWT token cleared during anonymization")

            // Opt-in regeneration of device_id (telemetry install ID) on anonymize().
            // Placement: AFTER the old-profile invalidation notification_state was enqueued (above, with the
            // old device_id frozen into its payload at TrackingManager.trackInternal enqueue time), and
            // BEFORE the new-profile re-registration / install / session events fire inside trackingManager.anonymize.
            // This preserves the contract: pre-anonymize invalidation carries the old device_id,
            // post-anonymize events carry the new device_id.
            if dependencies.configuration.regenerateDeviceIdOnAnonymize {
                TelemetryUtility.clearInstallIdFromAllStores(appGroup: dependencies.configuration.appGroup)
                Exponea.logger.log(
                    .verbose,
                    message: "Anonymisation: telemetry install ID (device_id) cleared (regenerateDeviceIdOnAnonymize=true)"
                )
            }

            do {
                try dependencies.trackingManager.anonymize(
                    exponeaIntegrationType: exponeaIntegrationType,
                    exponeaProjectMapping: exponeaProjectMapping
                )
            } catch {
                Exponea.logger.log(.error, message: "Failed to anonymize tracking manager: \(error.localizedDescription)")
            }

            reloadICBCatalogAndPrefetchConfigured(
                manager: dependencies.inAppContentBlocksManager,
                placeholders: dependencies.configuration.inAppContentBlocksPlaceholders ?? []
            )

            switch exponeaIntegrationType.type {
            case .project(let projectToken):
                let authDescription = (exponeaIntegrationType as? ExponeaProject)?.authorization.description ?? Authorization.none.description
                self?.telemetryManager?.report(eventWithType: .anonymize, properties: [
                    "baseUrl": exponeaIntegrationType.baseUrl,
                    "projectToken": projectToken,
                    "authorization": authDescription
                ])
            case .stream(let streamId):
                self?.telemetryManager?.report(eventWithType: .anonymize, properties: [
                    "baseUrl": exponeaIntegrationType.baseUrl,
                    "streamId": streamId
                ])
            }

            Exponea.logger.log(.verbose, message: "Anonymisation request done")
            DispatchQueue.main.async { completion?() }
        }

        if shouldFlush {
            Exponea.logger.log(.verbose, message: "Stream mode: flushing pending events before anonymize")
            dependencies.flushingManager.flushData(isFromIdentify: false) { _ in
                DispatchQueue.main.async { completeAnonymize() }
            }
        } else {
            completeAnonymize()
        }
    }

    /// Track in-app message banner click event
    /// Event is tracked if one or both conditions met:
    //     - parameter 'message' has TRUE value of 'hasTrackingConsent' property
    //     - parameter 'buttonLink' has TRUE value of query parameter 'xnpe_force_track'
    public func trackInAppMessageClick(
        message: InAppMessage,
        buttonText: String?,
        buttonLink: String?
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppMessageClick(
                message: message,
                buttonText: buttonText,
                buttonLink: buttonLink,
                mode: .CONSIDER_CONSENT,
                isUserInteraction: true
            )
        }
    }

    /// Track in-app message banner click event
    /// Event is tracked even if InAppMessage and button link have not a tracking consent.
    public func trackInAppMessageClickWithoutTrackingConsent(
        message: InAppMessage,
        buttonText: String?,
        buttonLink: String?
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppMessageClick(
                message: message,
                buttonText: buttonText,
                buttonLink: buttonLink,
                mode: .IGNORE_CONSENT,
                isUserInteraction: true
            )
        }
    }

    /// Track in-app message banner close event
    public func trackInAppMessageClose(
        message: InAppMessage,
        buttonText: String?,
        isUserInteraction: Bool?
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppMessageClose(
                message: message,
                buttonText: buttonText,
                mode: .CONSIDER_CONSENT,
                isUserInteraction: isUserInteraction == true
            )
        }
    }

    /// Track in-app message banner close event
    public func trackInAppMessageCloseClickWithoutTrackingConsent(
        message: InAppMessage,
        buttonText: String?,
        isUserInteraction: Bool?
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppMessageClose(
                message: message,
                buttonText: buttonText,
                mode: .IGNORE_CONSENT,
                isUserInteraction: isUserInteraction == true
            )
        }
    }

    /// Track AppInbox message detail opened event
    /// Event is tracked if parameter 'message' has TRUE value of 'hasTrackingConsent' property
    public func trackAppInboxOpened(message: MessageItem) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackAppInboxOpened(
                message: message,
                mode: .CONSIDER_CONSENT
            )
        }
    }

    /// Marks AppInbox message as read
    public func markAppInboxAsRead(_ message: MessageItem, completition: ((Bool) -> Void)?) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.appInboxManager.markMessageAsRead(message, nil, completition)
        }
    }

    /// Track AppInbox message detail opened event
    public func trackAppInboxOpenedWithoutTrackingConsent(message: MessageItem) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackAppInboxOpened(
                message: message,
                mode: .IGNORE_CONSENT
            )
        }
    }

    /// Track AppInbox message click event
    /// Event is tracked if one or both conditions met:
    ///     - parameter 'message' has TRUE value of 'hasTrackingConsent' property
    ///     - parameter 'buttonLink' has TRUE value of query parameter 'xnpe_force_track'
    public func trackAppInboxClick(
        action: MessageItemAction,
        message: MessageItem
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackAppInboxClick(
                message: message,
                buttonText: action.title,
                buttonLink: action.url,
                mode: .CONSIDER_CONSENT
            )
        }
    }

    /// Track AppInbox message click event
    public func trackAppInboxClickWithoutTrackingConsent(
        action: MessageItemAction,
        message: MessageItem
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackAppInboxClick(
                message: message,
                buttonText: action.title,
                buttonLink: action.url,
                mode: .IGNORE_CONSENT
            )
        }
    }

    public func trackInAppContentBlockClick(
        placeholderId: String,
        action: InAppContentBlockAction,
        message: InAppContentBlockResponse
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppContentBlockClick(
                placeholderId: placeholderId,
                message: message,
                action: action,
                mode: .CONSIDER_CONSENT
            )
        }
    }

    public func trackInAppContentBlockClickWithoutTrackingConsent(
        placeholderId: String,
        action: InAppContentBlockAction,
        message: InAppContentBlockResponse
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppContentBlockClick(
                placeholderId: placeholderId,
                message: message,
                action: action,
                mode: .IGNORE_CONSENT
            )
        }
    }
 
    public func trackInAppContentBlockClose(
        placeholderId: String,
        message: InAppContentBlockResponse
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppContentBlockClose(
                placeholderId: placeholderId,
                message: message,
                mode: .CONSIDER_CONSENT
            )
        }
    }
    
    public func trackInAppContentBlockCloseWithoutTrackingConsent(
        placeholderId: String,
        message: InAppContentBlockResponse
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppContentBlockClose(
                placeholderId: placeholderId,
                message: message,
                mode: .IGNORE_CONSENT
            )
        }
    }
    
    public func trackInAppContentBlockShown(
        placeholderId: String,
        message: InAppContentBlockResponse
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppContentBlockShow(
                placeholderId: placeholderId,
                message: message,
                mode: .CONSIDER_CONSENT
            )
        }
    }
    
    public func trackInAppContentBlockShownWithoutTrackingConsent(
        placeholderId: String,
        message: InAppContentBlockResponse
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppContentBlockShow(
                placeholderId: placeholderId,
                message: message,
                mode: .IGNORE_CONSENT
            )
        }
    }
    
    public func trackInAppContentBlockError(
        placeholderId: String,
        message: InAppContentBlockResponse,
        errorMessage: String
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppContentBlockError(
                placeholderId: placeholderId,
                message: message,
                errorMessage: errorMessage,
                mode: .CONSIDER_CONSENT
            )
        }
    }
    
    public func trackInAppContentBlockErrorWithoutTrackingConsent(
        placeholderId: String,
        message: InAppContentBlockResponse,
        errorMessage: String
    ) {
        executeSafelyWithDependencies { dependencies in
            guard dependencies.configuration.hasSufficientAuth else {
                throw ExponeaError.authorizationInsufficient
            }
            dependencies.trackingConsentManager.trackInAppContentBlockError(
                placeholderId: placeholderId,
                message: message,
                errorMessage: errorMessage,
                mode: .IGNORE_CONSENT
            )
        }
    }
}

private func reloadICBCatalogAndPrefetchConfigured(
    manager: InAppContentBlocksManagerType,
    placeholders: [String]
) {
    manager.loadInAppContentBlockMessages {
        guard !IntegrationManager.shared.isStopped else { return }
        manager.prefetchPlaceholdersWithIds(ids: placeholders)
    }
}

private func icbCacheNeedsReset(incomingIds: [String: String], currentIds: [String: String]) -> Bool {
    incomingIds
        .filter { $0.key != "cookie" }
        .contains { currentIds[$0.key] != $0.value }
}
