import Foundation
import CoreFoundation
import Darwin

public struct IOHIDTemperatureReader: Sendable {
    private struct HIDFunctions: Sendable {
        typealias CreateClientFn = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
        typealias SetMatchingFn = @convention(c) (UnsafeMutableRawPointer, CFDictionary) -> Void
        typealias CopyServicesFn = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
        typealias CopyPropertyFn = @convention(c) (UnsafeRawPointer, CFString) -> UnsafeMutableRawPointer?
        typealias CopyEventFn = @convention(c) (UnsafeRawPointer, Int64, UnsafeRawPointer?, UInt32) -> UnsafeMutableRawPointer?
        typealias GetFloatValueFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Double

        let createClient: CreateClientFn
        let setMatching: SetMatchingFn
        let copyServices: CopyServicesFn
        let copyProperty: CopyPropertyFn
        let copyEvent: CopyEventFn
        let getFloatValue: GetFloatValueFn
    }

    private static let functions: HIDFunctions? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else {
            return nil
        }
        guard
            let createSym = dlsym(handle, "IOHIDEventSystemClientCreate"),
            let setMatchingSym = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
            let copyServicesSym = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
            let copyPropertySym = dlsym(handle, "IOHIDServiceClientCopyProperty"),
            let copyEventSym = dlsym(handle, "IOHIDServiceClientCopyEvent"),
            let getFloatSym = dlsym(handle, "IOHIDEventGetFloatValue")
        else {
            return nil
        }
        return HIDFunctions(
            createClient: unsafeBitCast(createSym, to: HIDFunctions.CreateClientFn.self),
            setMatching: unsafeBitCast(setMatchingSym, to: HIDFunctions.SetMatchingFn.self),
            copyServices: unsafeBitCast(copyServicesSym, to: HIDFunctions.CopyServicesFn.self),
            copyProperty: unsafeBitCast(copyPropertySym, to: HIDFunctions.CopyPropertyFn.self),
            copyEvent: unsafeBitCast(copyEventSym, to: HIDFunctions.CopyEventFn.self),
            getFloatValue: unsafeBitCast(getFloatSym, to: HIDFunctions.GetFloatValueFn.self)
        )
    }()

    public init() {}

    public func readTemperatures() -> SensorState<[TemperatureSensorReading]> {
        guard let fn = Self.functions else {
            return .unavailable(reason: "IOHID sıcaklık API sembolleri yüklenemedi")
        }

        guard let clientPtr = fn.createClient(kCFAllocatorDefault) else {
            return .unavailable(reason: "IOHIDEventSystemClient oluşturulamadı")
        }
        defer {
            Unmanaged<AnyObject>.fromOpaque(clientPtr).release()
        }

        let matching: [String: Any] = [
            "PrimaryUsagePage": 0xFF00,
            "PrimaryUsage": 5
        ]
        fn.setMatching(clientPtr, matching as CFDictionary)

        guard let servicesPtr = fn.copyServices(clientPtr) else {
            return .unavailable(reason: "IOHID termal servis listesi alınamadı (sandbox veya izin kısıtı)")
        }
        let services = Unmanaged<CFArray>.fromOpaque(servicesPtr).takeRetainedValue()
        let count = CFArrayGetCount(services)
        if count == 0 {
            return .unavailable(reason: "IOHID termal sensörü bulunamadı veya erişim kısıtlı")
        }

        let kIOHIDEventTypeTemperature: Int64 = 15
        let kIOHIDEventFieldTemperatureLevel: Int32 = 15 << 16
        let productKey = "Product" as CFString

        var readings: [TemperatureSensorReading] = []
        readings.reserveCapacity(count)

        for index in 0..<count {
            guard let servicePtr = CFArrayGetValueAtIndex(services, index) else {
                continue
            }

            var label = "Termal Sensör \(index + 1)"
            if let propPtr = fn.copyProperty(servicePtr, productKey) {
                let propObj = Unmanaged<AnyObject>.fromOpaque(propPtr).takeRetainedValue()
                if let name = propObj as? String, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    label = name
                }
            }

            guard let eventPtr = fn.copyEvent(servicePtr, kIOHIDEventTypeTemperature, nil, 0) else {
                continue
            }
            defer {
                Unmanaged<AnyObject>.fromOpaque(eventPtr).release()
            }

            let celsius = fn.getFloatValue(eventPtr, kIOHIDEventFieldTemperatureLevel)
            guard celsius.isFinite, celsius > 0.0, celsius < 130.0 else {
                continue
            }

            readings.append(
                TemperatureSensorReading(
                    id: "hid:\(label)#\(index)",
                    label: label,
                    celsius: celsius,
                    source: "IOHID"
                )
            )
        }

        if readings.isEmpty {
            return .unavailable(reason: "IOHID sensörlerinden geçerli sıcaklık okunamadı")
        }

        readings.sort { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
        return .available(readings)
    }
}
