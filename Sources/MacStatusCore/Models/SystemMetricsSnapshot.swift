import Foundation

public struct FanReading: Identifiable, Sendable, Equatable {
    public let id: Int
    public let actualRPM: Double
    public let minRPM: Double?
    public let maxRPM: Double?

    public init(id: Int, actualRPM: Double, minRPM: Double? = nil, maxRPM: Double? = nil) {
        self.id = id
        self.actualRPM = actualRPM
        self.minRPM = minRPM
        self.maxRPM = maxRPM
    }
}

public struct BatteryStatus: Sendable, Equatable {
    public let chargePercent: Int
    public let isCharging: Bool
    public let powerSource: String
    public let timeRemainingMinutes: Int?
    public let cycleCount: Int?
    public let healthPercent: Int?
    public let powerWatts: Double?
    public let temperatureCelsius: Double?

    public init(
        chargePercent: Int,
        isCharging: Bool,
        powerSource: String,
        timeRemainingMinutes: Int? = nil,
        cycleCount: Int? = nil,
        healthPercent: Int? = nil,
        powerWatts: Double? = nil,
        temperatureCelsius: Double? = nil
    ) {
        self.chargePercent = chargePercent
        self.isCharging = isCharging
        self.powerSource = powerSource
        self.timeRemainingMinutes = timeRemainingMinutes
        self.cycleCount = cycleCount
        self.healthPercent = healthPercent
        self.powerWatts = powerWatts
        self.temperatureCelsius = temperatureCelsius
    }
}

public enum MemoryPressureLevel: String, Sendable, Equatable {
    case normal
    case warning
    case critical
    case unknown
}

public struct MemoryUsage: Sendable, Equatable {
    public let usedBytes: UInt64
    public let totalBytes: UInt64
    public let compressedBytes: UInt64
    public let pressure: MemoryPressureLevel

    public init(
        usedBytes: UInt64,
        totalBytes: UInt64,
        compressedBytes: UInt64,
        pressure: MemoryPressureLevel
    ) {
        self.usedBytes = usedBytes
        self.totalBytes = totalBytes
        self.compressedBytes = compressedBytes
        self.pressure = pressure
    }

    public var usedRatio: Double {
        totalBytes > 0 ? Double(usedBytes) / Double(totalBytes) : 0
    }
}

public struct SystemMetricsSnapshot: Sendable, Equatable {
    public let timestamp: Date
    public let thermal: ThermalSummary
    public let cpuUsagePercent: SensorState<Double>
    public let fans: SensorState<[FanReading]>
    public let battery: SensorState<BatteryStatus>
    public let memory: SensorState<MemoryUsage>

    public init(
        timestamp: Date,
        thermal: ThermalSummary,
        cpuUsagePercent: SensorState<Double>,
        fans: SensorState<[FanReading]>,
        battery: SensorState<BatteryStatus>,
        memory: SensorState<MemoryUsage>
    ) {
        self.timestamp = timestamp
        self.thermal = thermal
        self.cpuUsagePercent = cpuUsagePercent
        self.fans = fans
        self.battery = battery
        self.memory = memory
    }
}
