import Foundation
import Darwin

public actor HostCPUAndMemoryReader {
    private struct CPUTicks {
        let user: UInt64
        let system: UInt64
        let idle: UInt64
        let nice: UInt64
    }

    private let hostPort: mach_port_t
    private var previousCPUTicks: CPUTicks?

    public init() {
        self.hostPort = mach_host_self()
    }

    deinit {
        if hostPort != MACH_PORT_NULL {
            mach_port_deallocate(mach_task_self_, hostPort)
        }
    }

    public func readCPUUsage() -> SensorState<Double> {
        guard hostPort != MACH_PORT_NULL else {
            return .unavailable(reason: "Host Mach portu alınamadı")
        }

        var size = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        var info = host_cpu_load_info_data_t()
        let kr = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { intPtr in
                host_statistics64(hostPort, HOST_CPU_LOAD_INFO, intPtr, &size)
            }
        }

        guard kr == KERN_SUCCESS else {
            return .unavailable(reason: "CPU istatistiği okunamadı (kern_return: \(kr))")
        }

        let current = CPUTicks(
            user: UInt64(info.cpu_ticks.0),
            system: UInt64(info.cpu_ticks.1),
            idle: UInt64(info.cpu_ticks.2),
            nice: UInt64(info.cpu_ticks.3)
        )

        defer { previousCPUTicks = current }

        guard let previous = previousCPUTicks else {
            return .unavailable(reason: "İlk CPU ölçüm tabanı hazırlanıyor")
        }

        let dUser = current.user >= previous.user ? current.user - previous.user : 0
        let dSystem = current.system >= previous.system ? current.system - previous.system : 0
        let dIdle = current.idle >= previous.idle ? current.idle - previous.idle : 0
        let dNice = current.nice >= previous.nice ? current.nice - previous.nice : 0

        let active = dUser + dSystem + dNice
        let total = active + dIdle
        guard total > 0 else {
            return .unavailable(reason: "CPU örnekleme aralığı sıfır")
        }

        let percent = min(100.0, max(0.0, (Double(active) / Double(total)) * 100.0))
        return .available(percent)
    }

    public func readMemoryUsage() -> SensorState<MemoryUsage> {
        guard hostPort != MACH_PORT_NULL else {
            return .unavailable(reason: "Host Mach portu alınamadı")
        }

        var pageSize: vm_size_t = 0
        let pageResult = host_page_size(hostPort, &pageSize)
        guard pageResult == KERN_SUCCESS, pageSize > 0 else {
            return .unavailable(reason: "Bellek sayfa boyutu okunamadı")
        }

        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        var vmInfo = vm_statistics64_data_t()
        let kr = withUnsafeMutablePointer(to: &vmInfo) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(hostPort, HOST_VM_INFO64, intPtr, &count)
            }
        }

        guard kr == KERN_SUCCESS else {
            return .unavailable(reason: "Bellek istatistiği okunamadı (kern_return: \(kr))")
        }

        let pageBytes = UInt64(pageSize)
        let activeBytes = UInt64(vmInfo.active_count) * pageBytes
        let wiredBytes = UInt64(vmInfo.wire_count) * pageBytes
        let compressedBytes = UInt64(vmInfo.compressor_page_count) * pageBytes
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        let usedBytes = min(totalBytes, activeBytes + wiredBytes + compressedBytes)

        let pressure = readMemoryPressureLevel()
        return .available(
            MemoryUsage(
                usedBytes: usedBytes,
                totalBytes: totalBytes,
                compressedBytes: compressedBytes,
                pressure: pressure
            )
        )
    }

    private func readMemoryPressureLevel() -> MemoryPressureLevel {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.stride
        let res = sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0)
        guard res == 0 else {
            return .unknown
        }
        switch level {
        case 1:
            return .normal
        case 2:
            return .warning
        case 4:
            return .critical
        default:
            return .unknown
        }
    }
}
