//
//  MobileBundleInAppMessages.swift
//  ExponeaSDK
//
//  Created by Marek Polak on 17/11/2026.
//  Copyright © 2026 Exponea. All rights reserved.
//

import Foundation

struct MobileBundleInAppMessages: Decodable {
    let success: Bool?
    let inAppMessages: [InAppMessage]?

    enum CodingKeys: String, CodingKey {
        case success
        case inAppMessages = "in_app_messages"
    }
}
