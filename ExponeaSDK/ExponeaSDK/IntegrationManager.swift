//
//  IntegrationManager.swift
//  ExponeaSDK
//
//  Created by Ankmara on 06.03.2025.
//  Copyright © 2025 Exponea. All rights reserved.
//

import Foundation

public class IntegrationManager {
    public static let shared = IntegrationManager()
    public var onIntegrationStoppedCallbacks: [EmptyBlock] = []
    internal var isStopped: Bool = false {
        willSet {
            UserDefaults(suiteName: Exponea.shared.configuration?.appGroup ?? Constants.General.userDefaultsSuite)?.set(newValue, forKey: "isStopped")
        }
        didSet {
            if isStopped && !oldValue { stopEpoch += 1 }
        }
    }
    /// Goes up on every stop and never goes back, unlike `isStopped`, which `configure` resets.
    /// Views record it when they render and ignore results from renders started before a stop.
    internal var stopEpoch = 0
    private init() {}
}
