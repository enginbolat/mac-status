import Foundation
import IOKit
import CSMC

public struct SMCTemperatureAndFanReader: Sendable {
    public struct SMCResult: Sendable, Equatable {
        public let temperatures: SensorState<[TemperatureSensorReading]>
        public let fans: SensorState<[FanReading]>

        public init(
            temperatures: SensorState<[TemperatureSensorReading]>,
            fans: SensorState<[FanReading]>
        ) {
            self.temperatures = temperatures
            self.fans = fans
        }
    }

    public init() {}

    public func readAll() -> SMCResult {
        guard let matching = IOServiceMatching("AppleSMC") else {
            let reason = "AppleSMC eşleştirme sözlüğü oluşturulamadı"
            return SMCResult(temperatures: .unavailable(reason: reason), fans: .unavailable(reason: reason))
        }

        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else {
            let reason = "AppleSMC servisi bulunamadı"
            return SMCResult(temperatures: .unavailable(reason: reason), fans: .unavailable(reason: reason))
        }
        defer { IOObjectRelease(service) }

        var connection: io_connect_t = 0
        let openResult = IOServiceOpen(service, mach_task_self_, 0, &connection)
        guard openResult == kIOReturnSuccess else {
            let reason: String
            if openResult == kIOReturnNotPermitted {
                reason = "AppleSMC erişimi reddedildi (kIOReturnNotPermitted)"
            } else {
                reason = "AppleSMC bağlantısı açılamadı (kod: \(openResult))"
            }
            return SMCResult(temperatures: .unavailable(reason: reason), fans: .unavailable(reason: reason))
        }
        defer { IOServiceClose(connection) }

        let fans = readFans(connection: connection)
        let temperatures = readTemperatures(connection: connection)
        return SMCResult(temperatures: temperatures, fans: fans)
    }

    // MARK: - Fan Reading

    private func readFans(connection: io_connect_t) -> SensorState<[FanReading]> {
        guard let fNumVal = readNumericValue(connection: connection, key: "FNum") else {
            return .notEquipped(reason: "Bu cihazda fiziksel fan yok")
        }
        let fanCount = Int(fNumVal.rounded())
        if fanCount <= 0 {
            return .notEquipped(reason: "Bu cihazda fiziksel fan yok (FNum = 0)")
        }

        var readings: [FanReading] = []
        let clampedCount = min(fanCount, 16)
        for index in 0..<clampedCount {
            let actualKey = "F\(index)Ac"
            let minKey = "F\(index)Mn"
            let maxKey = "F\(index)Mx"
            if let actualRPM = readNumericValue(connection: connection, key: actualKey) {
                let minRPM = readNumericValue(connection: connection, key: minKey)
                let maxRPM = readNumericValue(connection: connection, key: maxKey)
                readings.append(
                    FanReading(
                        id: index,
                        actualRPM: max(0.0, actualRPM),
                        minRPM: minRPM,
                        maxRPM: maxRPM
                    )
                )
            }
        }

        if readings.isEmpty {
            return .unavailable(reason: "Fan sayısı (\(fanCount)) algılandı ancak RPM değerleri okunamadı")
        }
        return .available(readings)
    }

    // MARK: - Temperature Reading

    private func readTemperatures(connection: io_connect_t) -> SensorState<[TemperatureSensorReading]> {
        let candidateKeys = discoverTemperatureKeys(connection: connection)
        var readings: [TemperatureSensorReading] = []
        readings.reserveCapacity(candidateKeys.count)

        for key in candidateKeys {
            guard let celsius = readTemperatureKey(connection: connection, key: key) else {
                continue
            }
            guard celsius.isFinite, celsius > 5.0, celsius < 130.0 else {
                continue
            }
            readings.append(
                TemperatureSensorReading(
                    id: "smc:\(key)",
                    label: Self.friendlyLabel(for: key),
                    celsius: celsius,
                    source: "AppleSMC"
                )
            )
        }

        if readings.isEmpty {
            return .unavailable(reason: "AppleSMC sıcaklık anahtarları okunamadı")
        }

        readings.sort { $0.id < $1.id }
        return .available(readings)
    }

    private func discoverTemperatureKeys(connection: io_connect_t) -> [String] {
        var keys: [String] = []
        if let keyCountDouble = readNumericValue(connection: connection, key: "#KEY") {
            let keyCount = Int(keyCountDouble)
            let limit = min(max(keyCount, 0), 2500)
            for index in 0..<limit {
                if let keyName = readKeyAtIndex(connection: connection, index: UInt32(index)),
                   keyName.hasPrefix("T") {
                    keys.append(keyName)
                }
            }
        }

        if !keys.isEmpty {
            return Array(Set(keys)).sorted()
        }

        // Fallback list of well-known Intel & Apple Silicon SMC temperature keys to probe on hardware
        return [
            "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0T", "Tp0X", "Tp0b",
            "Tg0f", "Tg0j", "Tg0D", "Tg0P",
            "TC0P", "TC0D", "TC0E", "TC0F", "TG0P", "TG0D", "Tm0P", "Ts0P", "TW0P", "TB0T"
        ]
    }

    private func readKeyAtIndex(connection: io_connect_t, index: UInt32) -> String? {
        var input = SMCKeyData_t()
        var output = SMCKeyData_t()
        input.data8 = UInt8(SMC_CMD_READ_INDEX)
        input.data32 = index

        guard callSMC(connection: connection, input: &input, output: &output) == kIOReturnSuccess else {
            return nil
        }
        return Self.fourCCToString(output.key)
    }

    private func readTemperatureKey(connection: io_connect_t, key: String) -> Double? {
        guard let (dataType, bytes) = readRawKey(connection: connection, key: key) else {
            return nil
        }
        let typeStr = Self.fourCCToString(dataType)
        guard typeStr == "flt " || typeStr == "sp78" else {
            return nil
        }
        return Self.decodeValue(dataType: typeStr, bytes: bytes)
    }

    private func readNumericValue(connection: io_connect_t, key: String) -> Double? {
        guard let (dataType, bytes) = readRawKey(connection: connection, key: key) else {
            return nil
        }
        let typeStr = Self.fourCCToString(dataType)
        return Self.decodeValue(dataType: typeStr, bytes: bytes)
    }

    private func readRawKey(connection: io_connect_t, key: String) -> (dataType: UInt32, bytes: [UInt8])? {
        guard let keyCode = Self.stringToFourCC(key) else {
            return nil
        }

        var input = SMCKeyData_t()
        var output = SMCKeyData_t()
        input.key = keyCode
        input.data8 = UInt8(SMC_CMD_READ_KEYINFO)

        guard callSMC(connection: connection, input: &input, output: &output) == kIOReturnSuccess,
              output.result == 0,
              output.keyInfo.dataSize > 0,
              output.keyInfo.dataSize <= 32
        else {
            return nil
        }

        let dataSize = output.keyInfo.dataSize
        let dataType = output.keyInfo.dataType

        input = SMCKeyData_t()
        input.key = keyCode
        input.keyInfo.dataSize = dataSize
        input.data8 = UInt8(SMC_CMD_READ_BYTES)
        output = SMCKeyData_t()

        guard callSMC(connection: connection, input: &input, output: &output) == kIOReturnSuccess,
              output.result == 0
        else {
            return nil
        }

        let byteArray = withUnsafeBytes(of: output.bytes) { raw in
            Array(raw.prefix(Int(dataSize)))
        }
        return (dataType, byteArray)
    }

    private func callSMC(
        connection: io_connect_t,
        input: inout SMCKeyData_t,
        output: inout SMCKeyData_t
    ) -> kern_return_t {
        let inputSize = MemoryLayout<SMCKeyData_t>.stride
        var outputSize = MemoryLayout<SMCKeyData_t>.stride
        return withUnsafeMutablePointer(to: &input) { inPtr in
            withUnsafeMutablePointer(to: &output) { outPtr in
                IOConnectCallStructMethod(
                    connection,
                    UInt32(SMC_KERNEL_INDEX),
                    inPtr,
                    inputSize,
                    outPtr,
                    &outputSize
                )
            }
        }
    }

    // MARK: - Decoding Helpers (Internal for testing)

    static func decodeValue(dataType: String, bytes: [UInt8]) -> Double? {
        switch dataType {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bitPattern = UInt32(bytes[0])
                | (UInt32(bytes[1]) << 8)
                | (UInt32(bytes[2]) << 16)
                | (UInt32(bytes[3]) << 24)
            let value = Double(Float(bitPattern: bitPattern))
            return value.isFinite ? value : nil

        case "sp78":
            guard bytes.count >= 2 else { return nil }
            let raw = Int16(bitPattern: (UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
            return Double(raw) / 256.0

        case "fpe2":
            guard bytes.count >= 2 else { return nil }
            let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
            return Double(raw) / 4.0

        case "ui8 ":
            guard let b0 = bytes.first else { return nil }
            return Double(b0)

        case "ui16":
            guard bytes.count >= 2 else { return nil }
            let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
            return Double(raw)

        case "ui32":
            guard bytes.count >= 4 else { return nil }
            let raw = (UInt32(bytes[0]) << 24)
                | (UInt32(bytes[1]) << 16)
                | (UInt32(bytes[2]) << 8)
                | UInt32(bytes[3])
            return Double(raw)

        default:
            return nil
        }
    }

    private static func stringToFourCC(_ str: String) -> UInt32? {
        let utf8 = Array(str.utf8)
        guard utf8.count == 4 else { return nil }
        return (UInt32(utf8[0]) << 24)
            | (UInt32(utf8[1]) << 16)
            | (UInt32(utf8[2]) << 8)
            | UInt32(utf8[3])
    }

    private static func fourCCToString(_ code: UInt32) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        return String(decoding: bytes, as: UTF8.self)
    }

    private static func friendlyLabel(for key: String) -> String {
        switch key {
        case "TC0P", "TC0D", "TC0E", "TC0F":
            return "CPU Yakını (\(key))"
        case "TG0P", "TG0D", "Tg0f", "Tg0j", "Tg0D", "Tg0P":
            return "GPU (\(key))"
        case "TB0T", "TB1T", "TB2T":
            return "Pil (\(key))"
        case "TW0P":
            return "Kablosuz Modül (\(key))"
        case "Tm0P":
            return "Anakart (\(key))"
        case "Ts0P":
            return "Avuç İçi / Kasa (\(key))"
        default:
            if key.hasPrefix("Tp") {
                return "CPU Çekirdek (\(key))"
            } else if key.hasPrefix("Te") {
                return "Verimlilik Çekirdeği (\(key))"
            } else if key.hasPrefix("Tf") {
                return "SoC / NAND (\(key))"
            } else if key.hasPrefix("Tg") {
                return "GPU (\(key))"
            }
            return "SMC \(key)"
        }
    }
}
