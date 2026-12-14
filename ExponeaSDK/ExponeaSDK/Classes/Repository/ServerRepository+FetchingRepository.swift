//
//  ServerRepository+FetchingRepository.swift
//  ExponeaSDK
//
//  Created by Panaxeo on 05/03/2020.
//  Copyright © 2020 Exponea. All rights reserved.
//

#if canImport(ExponeaSDKShared)
import ExponeaSDKShared
#endif
import Foundation

extension ServerRepository: FetchRepository {

    /// In Stream mode, JWT is required for App Inbox. If missing, invokes `onAuthorizationError` once so the app can set the token; if still missing, returns an error (caller must not send the request).
    /// - Parameter path: Endpoint path for the error callback (e.g. from `router.getPath()`).
    /// - Returns: `RepositoryError.notAuthorized(nil)` when JWT is still missing after giving the app one chance; `nil` to proceed.
    private func requireStreamJwtForAppInbox(path: String) -> RepositoryError? {
        guard case .stream = configuration.integrationConfig.type else { return nil }
        let token = streamAuthProvider?.getAuthorizationToken()
        guard token == nil || token?.isEmpty == true else { return nil }
        onAuthorizationError?(path, 401, nil)
        let tokenAfter = streamAuthProvider?.getAuthorizationToken()
        guard let tokenAfter, !tokenAfter.isEmpty else {
            return .notAuthorized(nil)
        }
        return nil
    }

    func fetchRecommendation<T: RecommendationUserData>(
        options: RecommendationOptions,
        for customerIds: [String: String],
        completion: @escaping (Result<RecommendationResponse<T>>) -> Void
    ) {
        do {
            let project = configuration.mainProject

            switch project.type {
            case .project:
                let parameters = RecommendationRequest(options: options)
                let router = makeRouter(for: .customerAttributes, project: project)
                let request = try router.prepareRequest(parameters: parameters, customerIds: customerIds)

                session
                    .dataTask(
                        with: request,
                        completionHandler: router.handler(
                            with: { (result: Result<WrappedRecommendationResponse<T>>) in
                                if let response = result.value {
                                    if response.success, response.results.count > 0 {
                                        completion(Result.success(response.results[0]))
                                    } else {
                                        completion(Result.failure(RepositoryError.serverError(nil)))
                                    }
                                } else {
                                    completion(Result.failure(result.error ?? RepositoryError.serverError(nil)))
                                }
                            }
                        )
                    )
                    .resume()
            case .stream:
                let parameters = RecommendationsStreamRequest(
                    customerIds: customerIds,
                    engineId: options.id,
                    fillWithRandom: options.fillWithRandom,
                    size: options.size,
                    items: options.items,
                    noTrack: options.noTrack,
                    catalogAttributesWhitelist: options.catalogAttributesWhitelist
                )
                let router = makeRouter(for: .recommendations, project: project)
                var executeRequest: ((@escaping (Bool) -> Void) -> Void)?
                let (handler, startRequest) = router.handler(
                    withRetry: { setRequestHadJwt in executeRequest?(setRequestHadJwt) },
                    completion: { (result: Result<RecommendationsStreamResponse<T>>) in
                        if let response = result.value {
                            if response.success, let data = response.data {
                                let recommendationResponseData = RecommendationResponse(
                                    success: response.success,
                                    error: response.errors,
                                    value: data
                                )
                                completion(Result.success(recommendationResponseData))
                            } else {
                                completion(Result.failure(RepositoryError.serverError(nil)))
                            }
                        } else {
                            completion(Result.failure(result.error ?? RepositoryError.serverError(nil)))
                        }
                    }
                )
                executeRequest = { setRequestHadJwt in
                    do {
                        let request = try router.prepareRequest(parameters: parameters, customerIds: customerIds)
                        setRequestHadJwt(request.value(forHTTPHeaderField: Constants.Repository.headerAuthorization) != nil)
                        self.session.dataTask(with: request, completionHandler: handler).resume()
                    } catch {
                        completion(.failure(RepositoryError.unknown(error)))
                    }
                }
                startRequest()
            }
        } catch let error {
            completion(.failure(RepositoryError.unknown(error)))
        }
    }

    func fetchConsents(completion: @escaping (Result<ConsentsResponse>) -> Void) {
        let router = makeRouter(for: .consents, project: configuration.mainProject)
        var executeRequest: ((@escaping (Bool) -> Void) -> Void)?
        let (handler, startRequest) = router.handler(withRetry: { setRequestHadJwt in executeRequest?(setRequestHadJwt) }, completion: completion)
        executeRequest = { setRequestHadJwt in
            do {
                let request = try router.prepareRequest()
                setRequestHadJwt(request.value(forHTTPHeaderField: Constants.Repository.headerAuthorization) != nil)
                self.session.dataTask(with: request, completionHandler: handler).resume()
            } catch {
                completion(.failure(RepositoryError.unknown(error)))
            }
        }
        startRequest()
    }

    private func requestInAppMessages(
        for customerIds: [String: String],
        messageIds: [String]? = nil,
        completion: @escaping (Result<InAppMessagesResponse>) -> Void
    ) {
        let router = makeRouter(
            for: .inAppMessages,
            project: configuration.mainProject
        )
        var executeRequest: ((@escaping (Bool) -> Void) -> Void)?
        let (handler, startRequest) = router.handler(
            withRetry: { setRequestHadJwt in
                executeRequest?(setRequestHadJwt)
            },
            completion: completion)
        executeRequest = { setRequestHadJwt in
            do {
                var request = try router.prepareRequest(
                    parameters: InAppMessagesRequest(messageIds: messageIds),
                    customerIds: customerIds
                )
                if messageIds != nil {
                    // Idle timeout, not a total limit: content later than the 10 s display window is never shown,
                    // and the running load blocks other picks.
                    request.timeoutInterval = 10
                }
                setRequestHadJwt(request.value(forHTTPHeaderField: Constants.Repository.headerAuthorization) != nil)
                self.session.dataTask(
                    with: request,
                    completionHandler: handler
                ).resume()
            } catch {
                completion(.failure(RepositoryError.unknown(error)))
            }
        }
        startRequest()
    }

    func fetchInAppMessages(
        for customerIds: [String: String],
        completion: @escaping (Result<InAppMessagesResponse>) -> Void
    ) {
        if configuration.inAppMessagesOfflineEnabled {
            Exponea.logger.log(.verbose, message: "[InApp] Fetching in-app messages with content (catalog disabled)")
            requestInAppMessages(for: customerIds, completion: completion)
            return
        }
        MobileBundleLoader.shared.load(
            router: makeRouter(
                for: .inAppContentBlocks,
                project: configuration.mainProject
            ),
            session: session
        ) { [weak self] result, statusCode in
            let reason: String
            switch result {
            case .failure:
                reason = statusCode.map { "bundle code=\($0)" } ?? "bundle network error"
            case .success(let data):
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .secondsSince1970
                do {
                    let bundle = try decoder.decode(MobileBundleInAppMessages.self, from: data)
                    if bundle.success == true, var entries = bundle.inAppMessages {
                        for index in entries.indices {
                            entries[index].isCatalogEntry = true
                        }
                        onMain {
                            completion(.success(InAppMessagesResponse(success: true, data: entries)))
                        }
                        return
                    }
                    reason = "bundle without in-app message catalog"
                } catch {
                    Exponea.logger.log(.error, message: "[InApp] Unable to decode in-app message catalog: \(error)")
                    reason = "invalid in-app message catalog"
                }
            }
            Exponea.logger.log(.verbose, message: "[InApp] Fetching in-app messages with content (\(reason))")
            guard let self else {
                onMain {
                    completion(.failure(RepositoryError.connectionError))
                }
                return
            }
            self.requestInAppMessages(
                for: customerIds,
                completion: completion
            )
        }
    }

    func fetchInAppMessageContent(
        id: String,
        for customerIds: [String: String],
        completion: @escaping (Result<InAppMessage?>) -> Void
    ) {
        requestInAppMessages(for: customerIds, messageIds: [id]) { result in
            switch result {
            case .success(let response):
                completion(.success(response.data?.first { $0.id == id }))
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    func fetchAppInbox(
        for customerIds: [String: String],
        with syncToken: String?,
        completion: @escaping (Result<AppInboxResponse>) -> Void
    ) {
        let router = makeRouter(for: .appInbox)
        let path = (try? router.getPath()) ?? ""
        if let error = requireStreamJwtForAppInbox(path: path) {
            DispatchQueue.main.async { completion(.failure(error)) }
            return
        }
        var executeRequest: ((@escaping (Bool) -> Void) -> Void)?
        let (handler, startRequest) = router.handler(withRetry: { setRequestHadJwt in executeRequest?(setRequestHadJwt) }, completion: completion)
        executeRequest = { setRequestHadJwt in
            do {
                let request = try router.prepareRequest(
                    parameters: AppInboxRequest(
                        syncToken: syncToken,
                        applicationID: self.configuration.applicationID
                    ),
                    customerIds: customerIds
                )
                setRequestHadJwt(request.value(forHTTPHeaderField: Constants.Repository.headerAuthorization) != nil)
                self.session.dataTask(with: request, completionHandler: handler).resume()
            } catch {
                completion(.failure(RepositoryError.unknown(error)))
            }
        }
        startRequest()
    }

    func postReadFlagAppInbox(
        on messageIds: [String],
        for customerIds: [String: String],
        with syncToken: String,
        completion: @escaping (EmptyResult<RepositoryError>) -> Void
    ) {
        let router = makeRouter(for: .appInboxMarkRead)
        let path = (try? router.getPath()) ?? ""
        if let error = requireStreamJwtForAppInbox(path: path) {
            DispatchQueue.main.async { completion(.failure(error)) }
            return
        }
        var executeRequest: ((@escaping (Bool) -> Void) -> Void)?
        let (handler, startRequest) = router.handler(withRetry: { setRequestHadJwt in executeRequest?(setRequestHadJwt) }, completion: completion)
        executeRequest = { setRequestHadJwt in
            do {
                let request = try router.prepareRequest(
                    parameters: AppInboxMarkReadRequest(messageIds: messageIds, syncToken: syncToken),
                    customerIds: customerIds
                )
                setRequestHadJwt(request.value(forHTTPHeaderField: Constants.Repository.headerAuthorization) != nil)
                self.session.dataTask(with: request, completionHandler: handler).resume()
            } catch {
                completion(.failure(RepositoryError.unknown(error)))
            }
        }
        startRequest()
    }

    func getInAppContentBlocks(
        completion: @escaping TypeBlock<Result<InAppContentBlocksDataResponse>>
    ) {
        MobileBundleLoader.shared.load(
            router: makeRouter(for: .inAppContentBlocks),
            session: session
        ) { result, _ in
            switch result {
            case .success(let data):
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .secondsSince1970
                do {
                    let decoded = try decoder.decode(
                        InAppContentBlocksDataResponse.self,
                        from: data
                    )
                    onMain {
                        completion(.success(decoded))
                    }
                } catch {
                    onMain {
                        completion(.failure(error))
                    }
                }
            case .failure(let error):
                onMain {
                    completion(.failure(error))
                }
            }
        }
    }

    func personalizedInAppContentBlocks(
        customerIds: [String: String],
        inAppContentBlocksIds: [String],
        completion: @escaping (Result<PersonalizedInAppContentBlockResponseData>) -> Void
    ) {
        personalizedInAppContentBlocks(
            customerIds: customerIds,
            inAppContentBlocksIds: inAppContentBlocksIds,
            etag: nil,
            onNotModified: nil,
            onEtagHeader: nil,
            completion: completion
        )
    }

    func personalizedInAppContentBlocks(
        customerIds: [String: String],
        inAppContentBlocksIds: [String],
        etag: String?,
        onNotModified: (() -> Void)?,
        onEtagHeader: ((String) -> Void)?,
        completion: @escaping (Result<PersonalizedInAppContentBlockResponseData>) -> Void
    ) {
        let router = makeRouter(for: .personalizedInAppContentBlocks)
        var executeRequest: ((@escaping (Bool) -> Void) -> Void)?
        let (handler, startRequest) = router.handler(
            withRetry: { setRequestHadJwt in executeRequest?(setRequestHadJwt) },
            onNotModified: onNotModified,
            onEtagHeader: onEtagHeader,
            completion: completion
        )
        executeRequest = { setRequestHadJwt in
            do {
                var request = try router.prepareRequest(
                    parameters: InAppContentBlocksRequest(messageIds: inAppContentBlocksIds),
                    customerIds: customerIds
                )
                if let etag = etag {
                    request.setValue(etag, forHTTPHeaderField: "If-None-Match")
                }
                setRequestHadJwt(request.value(forHTTPHeaderField: Constants.Repository.headerAuthorization) != nil)
                self.session.dataTask(with: request, completionHandler: handler).resume()
            } catch {
                completion(.failure(RepositoryError.unknown(error)))
            }
        }
        startRequest()
    }

    func getSegmentations(
        cookie: String,
        completion: @escaping TypeBlock<Result<SegmentDataDTO>>
    ) {
        let router = makeRouter(for: .segmentation(cookie: cookie))
        var executeRequest: ((@escaping (Bool) -> Void) -> Void)?
        let (handler, startRequest) = router.handler(withRetry: { setRequestHadJwt in executeRequest?(setRequestHadJwt) }, completion: completion)
        executeRequest = { setRequestHadJwt in
            do {
                let request = try router.prepareRequest()
                setRequestHadJwt(request.value(forHTTPHeaderField: Constants.Repository.headerAuthorization) != nil)
                self.session.dataTask(with: request, completionHandler: handler).resume()
            } catch {
                completion(.failure(RepositoryError.unknown(error)))
            }
        }
        startRequest()
    }

    func getLinkIds(
        cookie: String,
        externalIds: [String: String],
        completion: @escaping TypeBlock<EmptyResult<RepositoryError>>
    ) {
        let router = makeRouter(for: .linkIds(cookie: cookie))
        var executeRequest: ((@escaping (Bool) -> Void) -> Void)?
        let (handler, startRequest) = router.handler(withRetry: { setRequestHadJwt in executeRequest?(setRequestHadJwt) }, completion: completion)
        executeRequest = { setRequestHadJwt in
            do {
                let request = try router.prepareRequest(
                    parameters: LinkIdsRequest(externalIds: externalIds)
                )
                setRequestHadJwt(request.value(forHTTPHeaderField: Constants.Repository.headerAuthorization) != nil)
                self.session.dataTask(with: request, completionHandler: handler).resume()
            } catch {
                completion(.failure(RepositoryError.unknown(error)))
            }
        }
        startRequest()
    }
}
