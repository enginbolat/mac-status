import Foundation

public enum ProcessSortMetric: String, CaseIterable, Sendable, Equatable {
    case energyImpact
    case memory
}

public struct ProcessMetric: Identifiable, Sendable, Equatable {
    public let pid: pid_t
    public let name: String
    public let bundleIdentifier: String?
    public let residentMemoryBytes: UInt64
    public let cpuPercent: Double
    public let wakeupsPerSecond: Double
    public let energyImpactScore: Double
    public let isProtectedSystemProcess: Bool

    public var id: pid_t { pid }

    public init(
        pid: pid_t,
        name: String,
        bundleIdentifier: String? = nil,
        residentMemoryBytes: UInt64,
        cpuPercent: Double,
        wakeupsPerSecond: Double,
        energyImpactScore: Double,
        isProtectedSystemProcess: Bool
    ) {
        self.pid = pid
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.residentMemoryBytes = residentMemoryBytes
        self.cpuPercent = cpuPercent
        self.wakeupsPerSecond = wakeupsPerSecond
        self.energyImpactScore = energyImpactScore
        self.isProtectedSystemProcess = isProtectedSystemProcess
    }
}
