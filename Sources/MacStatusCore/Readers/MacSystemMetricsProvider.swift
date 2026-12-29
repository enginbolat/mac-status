import Foundation

public struct MacSystemMetricsProvider: SystemMetricsProviding, Sendable {
    private let iohidReader: IOHIDTemperatureReader
    private let smcReader: SMCTemperatureAndFanReader
    private let cpuAndMemoryReader: HostCPUAndMemoryReader
    private let batteryReader: PowerSourceBatteryReader

    public init(
        iohidReader: IOHIDTemperatureReader = IOHIDTemperatureReader(),
        smcReader: SMCTemperatureAndFanReader = SMCTemperatureAndFanReader(),
        cpuAndMemoryReader: HostCPUAndMemoryReader = HostCPUAndMemoryReader(),
        batteryReader: PowerSourceBatteryReader = PowerSourceBatteryReader()
    ) {
        self.iohidReader = iohidReader
        self.smcReader = smcReader
        self.cpuAndMemoryReader = cpuAndMemoryReader
        self.batteryReader = batteryReader
    }

    public func sample() async -> SystemMetricsSnapshot {
        async let hidStateTask = Task.detached(priority: .utility) { [iohidReader] in
            iohidReader.readTemperatures()
        }.value
        async let smcResultTask = Task.detached(priority: .utility) { [smcReader] in
            smcReader.readAll()
        }.value
        async let batteryTask = Task.detached(priority: .utility) { [batteryReader] in
            batteryReader.readBattery()
        }.value
        async let cpuTask = cpuAndMemoryReader.readCPUUsage()
        async let memoryTask = cpuAndMemoryReader.readMemoryUsage()

        let hidState = await hidStateTask
        let smcResult = await smcResultTask
        let batteryState = await batteryTask
        let cpuState = await cpuTask
        let memoryState = await memoryTask

        let combinedThermal = combineThermal(hid: hidState, smc: smcResult.temperatures)

        return SystemMetricsSnapshot(
            timestamp: Date(),
            thermal: combinedThermal,
            cpuUsagePercent: cpuState,
            fans: smcResult.fans,
            battery: batteryState,
            memory: memoryState
        )
    }

    private func combineThermal(
        hid: SensorState<[TemperatureSensorReading]>,
        smc: SensorState<[TemperatureSensorReading]>
    ) -> ThermalSummary {
        var combined: [TemperatureSensorReading] = []
        if case let .available(hidReadings) = hid {
            combined.append(contentsOf: hidReadings)
        }
        if case let .available(smcReadings) = smc {
            combined.append(contentsOf: smcReadings)
        }

        if !combined.isEmpty {
            return ThermalSummary(state: .available(combined))
        }

        let reasons = [hid.statusReason, smc.statusReason].compactMap { $0 }
        let combinedReason = reasons.isEmpty
            ? "Sıcaklık sensörlerine erişilemedi"
            : reasons.joined(separator: " • ")
        return ThermalSummary(state: .unavailable(reason: combinedReason))
    }
}
