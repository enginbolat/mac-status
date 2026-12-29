import Darwin
import Foundation
import Testing
@testable import MacStatusCore

@Suite("System Metrics & Sensor Decoding")
struct SystemMetricsTests {
    @Test("HostCPUAndMemoryReader returns valid memory and CPU delta after baseline")
    func hostCPUAndMemory() async throws {
        let reader = HostCPUAndMemoryReader()

        let firstCPU = await reader.readCPUUsage()
        #expect(!firstCPU.isAvailable)
        #expect(firstCPU.statusReason != nil)

        var resolvedCPU: Double?
        var lastCPUState = firstCPU
        for _ in 0..<10 {
            // Perform light deterministic CPU work and sleep briefly so host_statistics64 ticks advance even on idle hosts
            var checksum: UInt64 = 0x9E37_79B9_7F4A_7C15
            for iteration in 1...150_000 {
                checksum = checksum &* 6_364_136_223_846_793_005 &+ UInt64(iteration)
            }
            withExtendedLifetime(checksum) {}

            try await Task.sleep(for: .milliseconds(100))

            let sample = await reader.readCPUUsage()
            lastCPUState = sample
            if case let .available(cpuPercent) = sample {
                resolvedCPU = cpuPercent
                break
            }
            if case let .unavailable(reason) = sample,
               reason != "CPU örnekleme aralığı sıfır" {
                break
            }
        }

        guard let cpuPercent = resolvedCPU else {
            Issue.record("Expected available CPU usage after baseline delta, got \(lastCPUState)")
            return
        }
        #expect(cpuPercent >= 0.0 && cpuPercent <= 100.0)

        let memoryState = await reader.readMemoryUsage()
        guard case let .available(memory) = memoryState else {
            Issue.record("Expected available memory usage, got \(memoryState)")
            return
        }
        #expect(memory.totalBytes == ProcessInfo.processInfo.physicalMemory)
        #expect(memory.usedBytes > 0)
        #expect(memory.usedBytes <= memory.totalBytes)
        #expect(memory.usedRatio > 0.0 && memory.usedRatio <= 1.0)
    }

    @Test("SMC value decoder handles flt, sp78, fpe2, ui8, ui16, and ui32 accurately")
    func smcDecoding() {
        // IEEE-754 little-endian float 48.5 (0x42420000 -> [0x00, 0x00, 0x42, 0x42])
        let fltVal = SMCTemperatureAndFanReader.decodeValue(dataType: "flt ", bytes: [0x00, 0x00, 0x42, 0x42])
        #expect(fltVal != nil)
        if let fltVal {
            #expect(abs(fltVal - 48.5) < 0.001)
        }

        // sp78 big-endian signed 7.8 fixed point: 45.25 = 45*256 + 64 = 0x2D40
        let sp78Pos = SMCTemperatureAndFanReader.decodeValue(dataType: "sp78", bytes: [0x2D, 0x40])
        #expect(sp78Pos == 45.25)

        // sp78 negative: -2.5 = -640 = 0xFD80
        let sp78Neg = SMCTemperatureAndFanReader.decodeValue(dataType: "sp78", bytes: [0xFD, 0x80])
        #expect(sp78Neg == -2.5)

        // fpe2 big-endian unsigned 14.2 fixed point: 1200.5 RPM = 4802 = 0x12C2
        let fpe2Val = SMCTemperatureAndFanReader.decodeValue(dataType: "fpe2", bytes: [0x12, 0xC2])
        #expect(fpe2Val == 1200.5)

        // ui8, ui16, ui32
        #expect(SMCTemperatureAndFanReader.decodeValue(dataType: "ui8 ", bytes: [0x02]) == 2.0)
        #expect(SMCTemperatureAndFanReader.decodeValue(dataType: "ui16", bytes: [0x01, 0x00]) == 256.0)
        #expect(SMCTemperatureAndFanReader.decodeValue(dataType: "ui32", bytes: [0x00, 0x00, 0x02, 0x58]) == 600.0)
    }

    @Test("ThermalSummary computes average/peak or nil when unavailable")
    func thermalSummary() {
        let available = ThermalSummary(
            state: .available([
                TemperatureSensorReading(id: "s1", label: "CPU", celsius: 50.0, source: "IOHID"),
                TemperatureSensorReading(id: "s2", label: "GPU", celsius: 60.0, source: "IOHID")
            ])
        )
        #expect(available.averageCelsius == 55.0)
        #expect(available.peakCelsius == 60.0)

        let unavailable = ThermalSummary(state: .unavailable(reason: "İzin yok"))
        #expect(unavailable.averageCelsius == nil)
        #expect(unavailable.peakCelsius == nil)
        #expect(unavailable.readings.isEmpty)
    }

    @Test("Hardware readers return honest typed states without crashing")
    func liveHardwareReadersIntegrity() async {
        let provider = MacSystemMetricsProvider()
        _ = await provider.sample()
        try? await Task.sleep(for: .milliseconds(50))
        let snapshot = await provider.sample()

        switch snapshot.thermal.state {
        case let .available(readings):
            #expect(!readings.isEmpty)
            for reading in readings {
                #expect(reading.celsius > 0.0 && reading.celsius < 130.0)
            }
        case let .unavailable(reason), let .notEquipped(reason):
            #expect(!reason.isEmpty)
        }

        switch snapshot.fans {
        case let .available(fans):
            #expect(!fans.isEmpty)
            for fan in fans {
                #expect(fan.actualRPM >= 0.0)
            }
        case let .unavailable(reason), let .notEquipped(reason):
            #expect(!reason.isEmpty)
        }

        switch snapshot.battery {
        case let .available(battery):
            #expect(battery.chargePercent >= 0 && battery.chargePercent <= 100)
        case let .unavailable(reason), let .notEquipped(reason):
            #expect(!reason.isEmpty)
        }
    }

    @Test("HostCPUAndMemoryReader does not leak mach_host_self() Mach port references across polls or deinit")
    func hostReaderDoesNotLeakMachPortReferences() async {
        let probePort = mach_host_self()
        #expect(probePort != MACH_PORT_NULL)
        defer {
            if probePort != MACH_PORT_NULL {
                mach_port_deallocate(mach_task_self_, probePort)
            }
        }

        func currentSendRefs() -> mach_port_urefs_t {
            var refs: mach_port_urefs_t = 0
            let kr = mach_port_get_refs(mach_task_self_, probePort, MACH_PORT_RIGHT_SEND, &refs)
            #expect(kr == KERN_SUCCESS)
            return refs
        }

        func exerciseSingleReaderSteadyState() async -> (afterWarmup: mach_port_urefs_t, afterBurst: mach_port_urefs_t) {
            let reader = HostCPUAndMemoryReader()
            _ = await reader.readCPUUsage()
            _ = await reader.readMemoryUsage()
            let afterWarmup = currentSendRefs()

            for _ in 0..<50 {
                _ = await reader.readCPUUsage()
                _ = await reader.readMemoryUsage()
            }
            let afterBurst = currentSendRefs()
            return (afterWarmup, afterBurst)
        }

        // 1. Steady-state check: 50 polls (100 Mach calls) must not accumulate send rights (tolerates <= 2 concurrent suite noise vs 100-ref leak)
        let (afterWarmup, afterBurst) = await exerciseSingleReaderSteadyState()
        #expect(
            afterBurst <= afterWarmup + 2,
            "Mach port send-right leak across 50 polls: afterWarmup=\(afterWarmup), afterBurst=\(afterBurst)"
        )

        // 2. Lifetime / deinit check: creating and releasing 10 readers must not leak their cached hostPort
        let beforeBatch = currentSendRefs()
        for _ in 0..<10 {
            let scopedReader = HostCPUAndMemoryReader()
            _ = await scopedReader.readCPUUsage()
            _ = await scopedReader.readMemoryUsage()
        }
        await Task.yield()
        let afterBatch = currentSendRefs()
        #expect(
            afterBatch <= beforeBatch + 2,
            "Mach port send-right leak across 10 reader lifecycles: beforeBatch=\(beforeBatch), afterBatch=\(afterBatch)"
        )
    }
}
