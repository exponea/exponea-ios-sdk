//
//  InAppMessagesRequest.swift
//  ExponeaSDK
//
//  Created by Panaxeo on 28/11/2019.
//  Copyright © 2019 Exponea. All rights reserved.
//

import Foundation

struct InAppMessagesRequest: Codable, RequestParametersType {
    var messageIds: [String]?
    var parameters: [String: JSONValue] {
        var params: [String: JSONValue] = ["device": "ios".jsonValue]
        if let messageIds, !messageIds.isEmpty {
            params["message_ids"] = .array(messageIds.map { .string($0) })
        }
        return params
    }
}
