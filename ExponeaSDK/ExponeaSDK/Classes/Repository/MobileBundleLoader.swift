//
//  MobileBundleLoader.swift
//  ExponeaSDK
//
//  Created by Marek Polak on 11/11/2026.
//  Copyright © 2026 Exponea. All rights reserved.
//

import Foundation
#if canImport(ExponeaSDKShared)
import ExponeaSDKShared
#endif

/// Loads the mobile bundle once for all consumers: concurrent loads share one request, a valid
/// bundle is reused for `memoTtl`, and after that it is revalidated with its ETag.
final class MobileBundleLoader {
    typealias Completion = (Result<Data>, Int?) -> Void

    static let shared = MobileBundleLoader()
    static let memoTtl: TimeInterval = 5

    private struct Memo {
        let body: Data
        let etag: String?
        var validatedAt: Date
    }

    /// Callers waiting for one request; survives `clear()` so they still complete.
    private final class Flight {
        var callers: [Completion]
        init(_ caller: @escaping Completion) { callers = [caller] }
    }

    private let now: () -> Date
    private let lock = NSLock()
    private var memos: [String: Memo] = [:]
    private var flights: [String: Flight] = [:]
    private var generation = 0

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    /// Loads the raw mobile bundle. `completion` runs on a background queue with the result and,
    /// when a response arrived, its HTTP status code.
    func load(
        router: RequestFactory,
        session: URLSession,
        completion: @escaping Completion
    ) {
        let key = (try? router.getPath()) ?? ""
        lock.lock()
        if let memo = memos[key], now().timeIntervalSince(memo.validatedAt) < Self.memoTtl {
            lock.unlock()
            Exponea.logger.log(.verbose, message: "[Bundle] Reusing bundle fetched less than \(Int(Self.memoTtl))s ago")
            DispatchQueue.global(qos: .utility).async {
                completion(.success(memo.body), nil)
            }
            return
        }
        if let flight = flights[key] {
            flight.callers.append(completion)
            lock.unlock()
            Exponea.logger.log(.verbose, message: "[Bundle] Joining running bundle fetch")
            return
        }
        let flight = Flight(completion)
        flights[key] = flight
        let etag = memos[key]?.etag
        let startedGeneration = generation
        lock.unlock()
        request(
            key: key,
            flight: flight,
            etag: etag,
            generation: startedGeneration,
            router: router,
            session: session
        )
    }

    /// Drops stored bundles. Requests already running still complete their callers but are not stored.
    func clear() {
        lock.lock()
        memos.removeAll()
        flights.removeAll()
        generation += 1
        lock.unlock()
    }

    private func request(
        key: String,
        flight: Flight,
        etag: String?,
        generation startedGeneration: Int,
        router: RequestFactory,
        session: URLSession
    ) {
        Exponea.logger.log(.verbose, message: "[Bundle] Fetching bundle, revalidation=\(etag != nil)")
        var statusCode: Int?
        var responseEtag: String?
        var executeRequest: ((@escaping (Bool) -> Void) -> Void)?
        let (handler, startRequest) = router.handlerWithRetry(
            executeRequest: { setRequestHadJwt in
                executeRequest?(setRequestHadJwt)
            },
            onNotModified: { [weak self] in
                self?.notModified(
                    key: key,
                    flight: flight,
                    sentEtag: etag,
                    generation: startedGeneration,
                    router: router,
                    session: session
                )
            },
            onEtagHeader: { responseEtag = $0 },
            completion: { [weak self] result in
                // The handler completes on main, and checking the bundle parses all of it.
                DispatchQueue.global(qos: .utility).async {
                    self?.finish(
                        key: key,
                        flight: flight,
                        result: result,
                        statusCode: statusCode,
                        etag: responseEtag,
                        generation: startedGeneration
                    )
                }
            }
        )
        executeRequest = { setRequestHadJwt in
            do {
                var request = try router.prepareRequest()
                request.cachePolicy = .reloadIgnoringLocalCacheData
                if let etag {
                    request.setValue(etag, forHTTPHeaderField: "If-None-Match")
                }
                setRequestHadJwt(request.value(forHTTPHeaderField: Constants.Repository.headerAuthorization) != nil)
                session.dataTask(with: request) { data, response, error in
                    if let http = response as? HTTPURLResponse {
                        statusCode = http.statusCode
                        let responseEtag = http.value(forHTTPHeaderField: "ETag") ?? "nil"
                        Exponea.logger.log(.verbose, message: "[Bundle] Response code=\(http.statusCode), etag=\(responseEtag)")
                    }
                    handler(data, response, error)
                }.resume()
            } catch {
                Exponea.logger.log(.error, message: "[Bundle] Unable to start bundle fetch: \(error)")
                self.complete(key: key, flight: flight, result: .failure(RepositoryError.unknown(error)), statusCode: nil)
            }
        }
        startRequest()
    }

    private func notModified(
        key: String,
        flight: Flight,
        sentEtag: String?,
        generation startedGeneration: Int,
        router: RequestFactory,
        session: URLSession
    ) {
        guard sentEtag != nil else {
            Exponea.logger.log(.warning, message: "[Bundle] Mobile bundle answered 304 to a request without ETag")
            complete(key: key, flight: flight, result: .failure(RepositoryError.invalidResponse(nil)), statusCode: 304)
            return
        }
        lock.lock()
        guard generation == startedGeneration, var memo = memos[key] else {
            // The stored body was cleared while the request ran, ask for the full body again.
            let currentGeneration = generation
            lock.unlock()
            request(key: key, flight: flight, etag: nil, generation: currentGeneration, router: router, session: session)
            return
        }
        memo.validatedAt = now()
        memos[key] = memo
        lock.unlock()
        complete(key: key, flight: flight, result: .success(memo.body), statusCode: 304)
    }

    private func finish(
        key: String,
        flight: Flight,
        result: Result<Data>,
        statusCode: Int?,
        etag: String?,
        generation startedGeneration: Int
    ) {
        if case .success(let body) = result {
            lock.lock()
            if generation == startedGeneration {
                if Self.isSuccessfulBundle(body) {
                    memos[key] = Memo(body: body, etag: etag, validatedAt: now())
                } else {
                    memos[key] = nil
                }
            }
            lock.unlock()
        }
        complete(key: key, flight: flight, result: result, statusCode: statusCode)
    }

    private func complete(key: String, flight: Flight, result: Result<Data>, statusCode: Int?) {
        lock.lock()
        if flights[key] === flight {
            flights[key] = nil
        }
        let callers = flight.callers
        flight.callers = []
        lock.unlock()
        DispatchQueue.global(qos: .utility).async {
            callers.forEach { $0(result, statusCode) }
        }
    }

    private static func isSuccessfulBundle(_ body: Data) -> Bool {
        let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        return json?["success"] as? Bool == true
    }
}
