//
//  DeviceProperties.swift
//  ExponeaSDK
//
//  Created by Ricardo Tokashiki on 12/04/2018.
//  Copyright © 2018 Exponea. All rights reserved.
//

import Foundation
import UIKit

/// Basic information about the device
struct DeviceProperties {
    internal let bundle: Bundle

    /// Operational system name
    public var osName: String = Constants.DeviceInfo.osName

    /// OS version
    public var osVersion: String = UIDevice.current.systemVersion

    /// SDK Name
    public var sdk: String = Constants.DeviceInfo.sdk

    /// Device model
    public var deviceModel: String = UIDevice.modelName

    /// Device type
    public var deviceType: String {
        if UIDevice.current.model.hasPrefix("iPad") { return "tablet" } else { return "mobile" }
    }

    /// App version number, eg. "1.0".
    public var appVersion: String {
        return bundle.infoDictionary?[Constants.Keys.appVersion] as? String ?? "N/A"
    }

    /// Returns an array with all device properties.
    internal var properties: [String: JSONValue] = [:]

    internal init(bundle: Bundle = Bundle.main) {
        self.bundle = bundle
        
        var data = [String: JSONValue]()

        data["os_name"] = .string(osName)
        data["platform"] = .string(osName)
        data["os_version"] = .string(osVersion)
        data["sdk"] = .string(sdk)
        data["sdk_version"] = .string(Exponea.version)
        data["device_model"] = .string(deviceModel)
        data["device_type"] = .string(deviceType)
        data["app_version"] = .string(appVersion)

        properties = data
    }
}

public extension UIDevice {

    static let modelName: String = {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machineMirror = Mirror(reflecting: systemInfo.machine)
        let identifier = machineMirror.children.reduce("") { identifier, element in
            guard let value = element.value as? Int8, value != 0 else { return identifier }
            return identifier + String(UnicodeScalar(UInt8(value)))
        }
        return mapDeviceIdentifier(identifier)
    }()
}

// Kept as a separate (internal-by-default) extension so any helper added here fail-safes to
// `internal` visibility instead of inheriting `public` from the extension above. External SDK
// consumers continue to see only the resolved `modelName`; the lookup primitives stay confined
// to the SDK and its `@testable import` test target.
extension UIDevice {

    /// Maps an Apple hardware identifier (e.g. `iPhone18,1`) to its marketing name (e.g. `"iPhone 17 Pro"`).
    ///
    /// Source of truth: [theapplewiki.com](https://theapplewiki.com). For identifiers not present in the
    /// table — typically hardware released after this SDK version shipped — returns the raw identifier so
    /// the wire `device_model` field stays debuggable. Simulator architecture identifiers
    /// (`i386` / `x86_64` / `arm64`) route through `simulatorModelName()` and read
    /// `SIMULATOR_MODEL_IDENTIFIER` from the process environment.
    static func mapDeviceIdentifier(_ identifier: String) -> String {
        switch identifier {
            // source of truth: https://theapplewiki.com/wiki/List_of_iPhones
            case "iPhone1,1":                                       return "iPhone"
            case "iPhone1,2":                                       return "iPhone 3G"
            case "iPhone2,1":                                       return "iPhone 3GS"
            case "iPhone3,1", "iPhone3,2", "iPhone3,3":             return "iPhone 4"
            case "iPhone4,1":                                       return "iPhone 4s"
            case "iPhone5,1", "iPhone5,2":                          return "iPhone 5"
            case "iPhone5,3", "iPhone5,4":                          return "iPhone 5c"
            case "iPhone6,1", "iPhone6,2":                          return "iPhone 5s"
            case "iPhone7,2":                                       return "iPhone 6"
            case "iPhone7,1":                                       return "iPhone 6 Plus"
            case "iPhone8,1":                                       return "iPhone 6s"
            case "iPhone8,2":                                       return "iPhone 6s Plus"
            case "iPhone8,4":                                       return "iPhone SE"
            case "iPhone9,1", "iPhone9,3":                          return "iPhone 7"
            case "iPhone9,2", "iPhone9,4":                          return "iPhone 7 Plus"
            case "iPhone10,1", "iPhone10,4":                        return "iPhone 8"
            case "iPhone10,2", "iPhone10,5":                        return "iPhone 8 Plus"
            case "iPhone10,3", "iPhone10,6":                        return "iPhone X"
            case "iPhone11,2":                                      return "iPhone XS"
            case "iPhone11,4", "iPhone11,6":                        return "iPhone XS Max"
            case "iPhone11,8":                                      return "iPhone XR"
            case "iPhone12,1":                                      return "iPhone 11"
            case "iPhone12,3":                                      return "iPhone 11 Pro"
            case "iPhone12,5":                                      return "iPhone 11 Pro Max"
            case "iPhone12,8":                                      return "iPhone SE (2nd generation)"
            case "iPhone13,1":                                      return "iPhone 12 mini"
            case "iPhone13,2":                                      return "iPhone 12"
            case "iPhone13,3":                                      return "iPhone 12 Pro"
            case "iPhone13,4":                                      return "iPhone 12 Pro Max"
            case "iPhone14,4":                                      return "iPhone 13 mini"
            case "iPhone14,5":                                      return "iPhone 13"
            case "iPhone14,2":                                      return "iPhone 13 Pro"
            case "iPhone14,3":                                      return "iPhone 13 Pro Max"
            case "iPhone14,6":                                      return "iPhone SE (3rd generation)"
            case "iPhone14,7":                                      return "iPhone 14"
            case "iPhone14,8":                                      return "iPhone 14 Plus"
            case "iPhone15,2":                                      return "iPhone 14 Pro"
            case "iPhone15,3":                                      return "iPhone 14 Pro Max"
            case "iPhone15,4":                                      return "iPhone 15"
            case "iPhone15,5":                                      return "iPhone 15 Plus"
            case "iPhone16,1":                                      return "iPhone 15 Pro"
            case "iPhone16,2":                                      return "iPhone 15 Pro Max"
            case "iPhone17,3":                                      return "iPhone 16"
            case "iPhone17,4":                                      return "iPhone 16 Plus"
            case "iPhone17,1":                                      return "iPhone 16 Pro"
            case "iPhone17,2":                                      return "iPhone 16 Pro Max"
            case "iPhone17,5":                                      return "iPhone 16e"
            case "iPhone18,3":                                      return "iPhone 17"
            // iPhone Air replaces the "Plus" line for the iPhone 17 generation (Apple rebrand).
            case "iPhone18,4":                                      return "iPhone Air"
            case "iPhone18,1":                                      return "iPhone 17 Pro"
            case "iPhone18,2":                                      return "iPhone 17 Pro Max"
            case "iPhone18,5":                                      return "iPhone 17e"
            case "iPhone19,2":                                      return "iPhone 18 Pro"
            case "iPhone19,3", "iPhone19,7":                        return "iPhone 18 Pro Max"
            case "iPhone19,4":                                      return "iPhone Duo"
            // source of truth: https://theapplewiki.com/wiki/List_of_iPads
            case "iPad1,1":                                         return "iPad"
            case "iPad2,1", "iPad2,2", "iPad2,3", "iPad2,4":        return "iPad (2nd generation)"
            case "iPad3,1", "iPad3,2", "iPad3,3":                   return "iPad (3rd generation)"
            case "iPad3,4", "iPad3,5", "iPad3,6":                   return "iPad (4th generation)"
            case "iPad6,11", "iPad6,12":                            return "iPad (5th generation)"
            case "iPad7,5", "iPad7,6":                              return "iPad (6th generation)"
            case "iPad7,11", "iPad7,12":                            return "iPad (7th generation)"
            case "iPad11,6", "iPad11,7":                            return "iPad (8th generation)"
            case "iPad12,1", "iPad12,2":                            return "iPad (9th generation)"
            case "iPad13,18", "iPad13,19":                          return "iPad (10th generation)"
            case "iPad15,7", "iPad15,8":                            return "iPad (A16)"
            // source of truth: https://theapplewiki.com/wiki/List_of_iPad_Airs
            case "iPad4,1", "iPad4,2", "iPad4,3":                   return "iPad Air"
            case "iPad5,3", "iPad5,4":                              return "iPad Air (2nd generation)"
            case "iPad11,3", "iPad11,4":                            return "iPad Air (3rd generation)"
            case "iPad13,1", "iPad13,2":                            return "iPad Air (4th generation)"
            case "iPad13,16", "iPad13,17":                          return "iPad Air (5th generation)"
            case "iPad14,8", "iPad14,9":                            return "iPad Air 11-inch (M2)"
            case "iPad14,10", "iPad14,11":                          return "iPad Air 13-inch (M2)"
            case "iPad15,3", "iPad15,4":                            return "iPad Air 11-inch (M3)"
            case "iPad15,5", "iPad15,6":                            return "iPad Air 13-inch (M3)"
            case "iPad16,8", "iPad16,9":                            return "iPad Air 11-inch (M4)"
            case "iPad16,10", "iPad16,11":                          return "iPad Air 13-inch (M4)"
            // source of truth: https://theapplewiki.com/wiki/List_of_iPad_minis
            case "iPad2,5", "iPad2,6", "iPad2,7":                   return "iPad mini"
            case "iPad4,4", "iPad4,5", "iPad4,6":                   return "iPad mini (2nd generation)"
            case "iPad4,7", "iPad4,8", "iPad4,9":                   return "iPad mini (3rd generation)"
            case "iPad5,1", "iPad5,2":                              return "iPad mini (4th generation)"
            case "iPad11,1", "iPad11,2":                            return "iPad mini (5th generation)"
            case "iPad14,1", "iPad14,2":                            return "iPad mini (6th generation)"
            case "iPad16,1", "iPad16,2":                            return "iPad mini (A17 Pro)"
            // source of truth: https://theapplewiki.com/wiki/List_of_iPad_Pros
            case "iPad6,3", "iPad6,4":                              return "iPad Pro (9.7-inch)"
            case "iPad7,3", "iPad7,4":                              return "iPad Pro (10.5-inch)"
            case "iPad8,1", "iPad8,2", "iPad8,3", "iPad8,4":        return "iPad Pro (11-inch)"
            case "iPad8,9", "iPad8,10":                             return "iPad Pro (11-inch) (2nd generation)"
            case "iPad13,4", "iPad13,5", "iPad13,6", "iPad13,7":    return "iPad Pro (11-inch) (3rd generation)"
            case "iPad6,7", "iPad6,8":                              return "iPad Pro (12.9-inch) (1st generation)"
            case "iPad7,1", "iPad7,2":                              return "iPad Pro (12.9-inch) (2nd generation)"
            case "iPad8,5", "iPad8,6", "iPad8,7", "iPad8,8":        return "iPad Pro (12.9-inch) (3rd generation)"
            case "iPad8,11", "iPad8,12":                            return "iPad Pro (12.9-inch) (4th generation)"
            case "iPad13,8", "iPad13,9", "iPad13,10", "iPad13,11":  return "iPad Pro (12.9-inch) (5th generation)"
            case "iPad14,3", "iPad14,4":                            return "iPad Pro (11-inch) (4th generation)"
            case "iPad14,5", "iPad14,6":                            return "iPad Pro (12.9-inch) (6th generation)"
            case "iPad16,3", "iPad16,4":                            return "iPad Pro 11-inch (M4)"
            case "iPad16,5", "iPad16,6":                            return "iPad Pro 13-inch (M4)"
            case "iPad17,1", "iPad17,2":                            return "iPad Pro 11-inch (M5)"
            case "iPad17,3", "iPad17,4":                            return "iPad Pro 13-inch (M5)"
            // simulator
            // `arm64` covers iOS simulators running natively on Apple Silicon Macs; `i386` / `x86_64`
            // cover Intel-host runs and Rosetta-translated simulator profiles. All three route to the
            // env-var lookup so the wire payload reports the *simulated* device, not the host arch.
            case "i386", "x86_64", "arm64":                         return simulatorModelName()
            // Return the raw hardware identifier (e.g. "iPhone20,1") rather than the generic
            // form-factor name from `UIDevice.current.model` ("iPhone" / "iPad"). This keeps
            // the `device_model` wire field debuggable for hardware released after this SDK
            // version ships — analytics can still bucket the device, and the next SDK update
            // can promote the identifier to a marketing name without backend changes.
            default:                                                return identifier
        }
    }

    private static func simulatorModelName() -> String {
        let simulatorModel = ProcessInfo().environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "iOS"
        // Defensive guard: if SIMULATOR_MODEL_IDENTIFIER ever surfaces an architecture token,
        // looking it back up would re-enter this branch and recurse indefinitely. Falls back
        // to "iOS" so the wire payload reports "Simulator iOS" rather than blowing the stack.
        let resolved = ["i386", "x86_64", "arm64"].contains(simulatorModel) ? "iOS" : simulatorModel
        return "Simulator \(mapDeviceIdentifier(resolved))"
    }
}
