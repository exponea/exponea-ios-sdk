//
//  MockRepository.swift
//  ExponeaSDKTests
//
//  Created by Panaxeo on 05/12/2019.
//  Copyright © 2019 Exponea. All rights reserved.
//

@testable import ExponeaSDK

final class MockRepository: RepositoryType {
    func getSegmentations(cookie: String, completion: @escaping TypeBlock<Result<SegmentDataDTO>>) {
        getSegmentationsCookies.append(cookie)
        onGetSegmentations?(cookie)
        if let fetchSegmentationsResult = fetchSegmentationsResult {
            completion(fetchSegmentationsResult)
        }
    }
    
    func getLinkIds(cookie: String, externalIds: [String : String], completion: @escaping TypeBlock<EmptyResult<RepositoryError>>) {
        getLinkIdsCount += 1
        if let fetchLinkIdsResult = fetchLinkIdsResult {
            completion(fetchLinkIdsResult)
        }
    }
    
    
    func getInAppContentBlocks(
        completion: @escaping TypeBlock<Result<InAppContentBlocksDataResponse>>
    ) {
        completion(fetchInAppContentBlocksPlaceholdersResult)
    }

    func personalizedInAppContentBlocks(
        customerIds: [String: String],
        inAppContentBlocksIds: [String],
        completion: @escaping TypeBlock<Result<PersonalizedInAppContentBlockResponseData>>
    ) {
        completion(fetchInAppContentBlocksResult)
    }

    var configuration: Configuration

    var trackObjectResult: EmptyResult<RepositoryError> = EmptyResult.failure(RepositoryError.connectionError)
    var trackObjectHook: ((TrackingObject) -> Void)?
    var fetchRecommendationResult: Result<RecommendationResponse<EmptyRecommendationData>>
        = Result.failure(RepositoryError.connectionError)
    var fetchConsentsResult: Result<ConsentsResponse> = Result.failure(RepositoryError.connectionError)
    var fetchInAppMessagesResult: Result<InAppMessagesResponse> = Result.failure(RepositoryError.connectionError)
    /// When > 0, `fetchInAppMessages` completes asynchronously after this delay (seconds).
    var fetchInAppMessagesDelay: TimeInterval = 0
    /// Invoked synchronously, on whatever queue triggers the fetch, right before the (possibly
    /// delayed) completion is scheduled. Lets tests deterministically synchronize with "the mocked
    /// fetch has started" instead of racing a fixed sleep against the async identify flow.
    var onFetchInAppMessagesStarted: (() -> Void)?
    /// Content per message id; ids not listed get `fetchInAppMessageContentResult`.
    var fetchInAppMessageContentResults: [String: Result<InAppMessage?>] = [:]
    var fetchInAppMessageContentResult: Result<InAppMessage?> = Result.failure(RepositoryError.connectionError)
    /// Seconds before `fetchInAppMessageContent` completes on the main queue.
    var fetchInAppMessageContentDelay: TimeInterval = 0
    /// Message ids passed to `fetchInAppMessageContent`, in call order.
    @Atomic var fetchInAppMessageContentRequests: [String] = []
    var fetchAppInboxResult: Result<AppInboxResponse> = Result.failure(RepositoryError.connectionError)
    var fetchAppInboxAction: ((_ syncToken: String?, _ completion: @escaping (Result<AppInboxResponse>) -> Void) -> Void)?
    var fetchInAppContentBlocksPlaceholdersResult: Result<InAppContentBlocksDataResponse> = Result.failure(RepositoryError.connectionError)
    var fetchInAppContentBlocksResult: Result<PersonalizedInAppContentBlockResponseData> = Result.failure(RepositoryError.connectionError)
    /// When nil, `getSegmentations` never completes (the previous behaviour other specs rely on).
    var fetchSegmentationsResult: Result<SegmentDataDTO>?
    /// When nil, `getLinkIds` never completes (the previous behaviour other specs rely on).
    var fetchLinkIdsResult: EmptyResult<RepositoryError>?
    var getSegmentationsCookies: [String] = []
    var onGetSegmentations: ((String) -> Void)?
    var getLinkIdsCount = 0

    init(configuration: Configuration) {
        IntegrationManager.shared.isStopped = false
        self.configuration = configuration
    }

    func cancelRequests() {
        fatalError("Not implemented")
    }

    func trackObject(
        _ object: TrackingObject,
        completion: @escaping ((EmptyResult<RepositoryError>) -> Void)
    ) {
        trackObjectHook?(object)
        completion(trackObjectResult)
    }

    func fetchRecommendation<T>(
        options: RecommendationOptions,
        for customerIds: [String: String],
        completion: @escaping (Result<RecommendationResponse<T>>) -> Void
    ) where T: RecommendationUserData {
        fatalError("Only implemented for EmptyRecommendationData")
    }

    func fetchRecommendation(
        options: RecommendationOptions,
        for customerIds: [String: String],
        completion: @escaping (Result<RecommendationResponse<EmptyRecommendationData>>) -> Void
    ) {
        completion(fetchRecommendationResult)
    }

    func fetchConsents(completion: @escaping (Result<ConsentsResponse>) -> Void) {
        completion(fetchConsentsResult)
    }

    func fetchInAppMessages(
        for customerIds: [String: String],
        completion: @escaping (Result<InAppMessagesResponse>) -> Void
    ) {
        let result = fetchInAppMessagesResult
        let delay = fetchInAppMessagesDelay
        onFetchInAppMessagesStarted?()
        if delay > 0 {
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) {
                completion(result)
            }
        } else {
            completion(result)
        }
    }

    func fetchInAppMessageContent(
        id: String,
        for customerIds: [String: String],
        completion: @escaping (Result<InAppMessage?>) -> Void
    ) {
        _fetchInAppMessageContentRequests.changeValue { $0.append(id) }
        let result = fetchInAppMessageContentResults[id] ?? fetchInAppMessageContentResult
        DispatchQueue.main.asyncAfter(deadline: .now() + fetchInAppMessageContentDelay) {
            completion(result)
        }
    }

    func requestSelfCheckPush(
        for customerIds: [String: String],
        pushToken: String,
        completion: @escaping (EmptyResult<RepositoryError>) -> Void
    ) {
        completion(EmptyResult.success)
    }

    func requestLastSDKVersion(
        completion: @escaping (Result<String>) -> Void
    ) {
        completion(.success("1.0.0"))
    }

    func fetchAppInbox(
        for customerIds: [String : String],
        with syncToken: String?,
        completion: @escaping (Result<AppInboxResponse>) -> Void
    ) {
        if let action = fetchAppInboxAction {
            action(syncToken, completion)
        } else {
            completion(fetchAppInboxResult)
        }
    }

    func postReadFlagAppInbox(
        on messageIds: [String],
        for customerIds: [String: String],
        with syncToken: String,
        completion: @escaping (EmptyResult<RepositoryError>) -> Void
    ) {
        completion(.success)
    }
}
