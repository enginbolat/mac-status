import Foundation
import IOKit
import IOKit.ps

public struct PowerSourceBatteryReader: Sendable {
    public init() {}

    public func readBattery() -> SensorState<BatteryStatus> {
        let smartBatteryProps = readAppleSmartBatteryProperties()
        let hasSmartBatteryService = smartBatteryProps.serviceExists

        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            if hasSmartBatteryService {
                return .unavailable(reason: "Güç kaynağı bilgisine erişilemiyor (sandbox veya sistem kısıtlaması)")
            }
            return .notEquipped(reason: "Bu Mac modelinde dahili pil yok")
        }

        var internalBatteryDesc: [String: Any]?
        for item in list {
            guard let desc = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey as String] as? String
            if type == kIOPSInternalBatteryType {
                internalBatteryDesc = desc
                break
            }
        }

        guard let desc = internalBatteryDesc else {
            if hasSmartBatteryService {
                return .unavailable(reason: "Pil verisi okunamadı (IOPowerSources erişimi kısıtlı)")
            }
            return .notEquipped(reason: "Bu Mac modelinde dahili pil yok")
        }

        let currentCap = desc[kIOPSCurrentCapacityKey as String] as? Int ?? 0
        let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int ?? 100
        let rawCharge = maxCap > 0
            ? Int((Double(currentCap) / Double(maxCap) * 100.0).rounded())
            : currentCap
        let chargePercent = min(100, max(0, rawCharge))

        let isCharging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
        let powerSource = (desc[kIOPSPowerSourceStateKey as String] as? String) ?? "Bilinmiyor"

        let timeRemainingMinutes: Int?
        if isCharging {
            if let toFull = desc[kIOPSTimeToFullChargeKey as String] as? Int, toFull > 0 {
                timeRemainingMinutes = toFull
            } else {
                timeRemainingMinutes = nil
            }
        } else {
            if let toEmpty = desc[kIOPSTimeToEmptyKey as String] as? Int, toEmpty > 0 {
                timeRemainingMinutes = toEmpty
            } else {
                timeRemainingMinutes = nil
            }
        }

        let props = smartBatteryProps.properties
        let cycleCount = props?["CycleCount"] as? Int

        let healthPercent: Int?
        if let rawMax = (props?["AppleRawMaxCapacity"] as? Int) ?? (props?["NominalChargeCapacity"] as? Int),
           let designCap = props?["DesignCapacity"] as? Int,
           designCap > 0 {
            healthPercent = min(100, max(0, (rawMax * 100) / designCap))
        } else {
            healthPercent = nil
        }

        let powerWatts: Double?
        if let voltageMV = props?["Voltage"] as? Int,
           let amperageMA = props?["InstantAmperage"] as? Int {
            powerWatts = (Double(voltageMV) * Double(amperageMA)) / 1_000_000.0
        } else {
            powerWatts = nil
        }

        let temperatureCelsius: Double?
        if let rawTemp = props?["Temperature"] as? Int {
            let celsius = Double(rawTemp) / 100.0
            temperatureCelsius = (0.0...100.0).contains(celsius) ? celsius : nil
        } else {
            temperatureCelsius = nil
        }

        return .available(
            BatteryStatus(
                chargePercent: chargePercent,
                isCharging: isCharging,
                powerSource: powerSource,
                timeRemainingMinutes: timeRemainingMinutes,
                cycleCount: cycleCount,
                healthPercent: healthPercent,
                powerWatts: powerWatts,
                temperatureCelsius: temperatureCelsius
            )
        )
    }

    private func readAppleSmartBatteryProperties() -> (serviceExists: Bool, properties: [String: Any]?) {
        guard let matching = IOServiceMatching("AppleSmartBattery") else {
            return (false, nil)
        }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else {
            return (false, nil)
        }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        let kr = IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0)
        guard kr == kIOReturnSuccess, let dict = propsRef?.takeRetainedValue() as? [String: Any] else {
            return (true, nil)
        }
        return (true, dict)
    }
}
