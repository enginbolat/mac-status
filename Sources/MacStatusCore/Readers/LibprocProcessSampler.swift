import Foundation
import Darwin

public actor LibprocProcessSampler: ProcessMonitoring {
    private struct PreviousSample {
        let startAbsTime: UInt64
        let cpuNanos: UInt64
        let totalWakeups: UInt64
        let billedEnergy: UInt64
        let wallNanos: UInt64
    }

    private static let protectedProcessNames: Set<String> = [
        "kernel_task",
        "launchd",
        "WindowServer",
        "loginwindow"
    ]

    private let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        if info.denom == 0 {
            info.numer = 1
            info.denom = 1
        }
        return info
    }()

    private var previousSamples: [pid_t: PreviousSample] = [:]

    public init() {}

    public func sampleProcesses() async -> [ProcessMetric] {
        let nowWallNanos = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let pids = listAllPIDs()
        var nextSamples: [pid_t: PreviousSample] = [:]
        nextSamples.reserveCapacity(pids.count)

        var metrics: [ProcessMetric] = []
        metrics.reserveCapacity(pids.count)

        for pid in pids where pid > 0 {
            var bsd = proc_bsdinfo()
            let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
            let bsdRes = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize)
            guard bsdRes == bsdSize else {
                continue
            }

            // Skip zombie processes
            if bsd.pbi_status == UInt32(SZOMB) {
                continue
            }

            var ru = rusage_info_v4()
            let rusageRes = withUnsafeMutablePointer(to: &ru) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rptr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, rptr)
                }
            }
            guard rusageRes == 0 else {
                continue
            }

            let name = Self.extractProcessName(bsd: bsd, pid: pid)
            let cpuTicks = ru.ri_user_time &+ ru.ri_system_time
            let cpuNanos = ticksToNanoseconds(cpuTicks)
            let totalWakeups = ru.ri_interrupt_wkups &+ ru.ri_pkg_idle_wkups
            let billedEnergy = ru.ri_billed_energy
            let startAbsTime = ru.ri_proc_start_abstime

            var cpuPercent = 0.0
            var wakeupsPerSecond = 0.0
            var energyImpactScore = 0.0

            if let prev = previousSamples[pid],
               prev.startAbsTime == startAbsTime,
               nowWallNanos > prev.wallNanos {
                let deltaWallNanos = nowWallNanos - prev.wallNanos
                let deltaWallSeconds = Double(deltaWallNanos) / 1_000_000_000.0
                let deltaCPUNanos = cpuNanos >= prev.cpuNanos ? cpuNanos - prev.cpuNanos : 0
                let deltaWakeups = totalWakeups >= prev.totalWakeups ? totalWakeups - prev.totalWakeups : 0
                let deltaEnergy = billedEnergy >= prev.billedEnergy ? billedEnergy - prev.billedEnergy : 0

                cpuPercent = (Double(deltaCPUNanos) / Double(deltaWallNanos)) * 100.0
                if deltaWallSeconds > 0 {
                    wakeupsPerSecond = Double(deltaWakeups) / deltaWallSeconds
                    let energyPerSecond = Double(deltaEnergy) / deltaWallSeconds
                    energyImpactScore = cpuPercent + (wakeupsPerSecond * 0.05) + (energyPerSecond / 1_000_000.0)
                }
            }

            nextSamples[pid] = PreviousSample(
                startAbsTime: startAbsTime,
                cpuNanos: cpuNanos,
                totalWakeups: totalWakeups,
                billedEnergy: billedEnergy,
                wallNanos: nowWallNanos
            )

            let isProtected = pid <= 1
                || pid == getpid()
                || Self.protectedProcessNames.contains(name)

            metrics.append(
                ProcessMetric(
                    pid: pid,
                    name: name,
                    bundleIdentifier: Self.extractBundleIdentifierIfApp(pid: pid),
                    residentMemoryBytes: ru.ri_phys_footprint,
                    cpuPercent: cpuPercent,
                    wakeupsPerSecond: wakeupsPerSecond,
                    energyImpactScore: energyImpactScore,
                    isProtectedSystemProcess: isProtected
                )
            )
        }

        // Prune exited PIDs by replacing previousSamples with only active PIDs
        previousSamples = nextSamples
        return metrics
    }

    private func ticksToNanoseconds(_ ticks: UInt64) -> UInt64 {
        let numer = UInt64(timebase.numer)
        let denom = UInt64(timebase.denom)
        if numer == denom {
            return ticks
        }
        let (quotient, remainder) = ticks.quotientAndRemainder(dividingBy: denom)
        return quotient &* numer &+ (remainder &* numer) / denom
    }

    private func listAllPIDs() -> [pid_t] {
        let byteCount = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard byteCount > 0 else {
            return []
        }
        let estimatedCount = Int(byteCount) / MemoryLayout<pid_t>.stride + 64
        var pids = [pid_t](repeating: 0, count: estimatedCount)
        let bufferSize = Int32(pids.count * MemoryLayout<pid_t>.stride)
        let actualBytes = pids.withUnsafeMutableBytes { rawBuffer in
            proc_listpids(UInt32(PROC_ALL_PIDS), 0, rawBuffer.baseAddress, bufferSize)
        }
        guard actualBytes > 0 else {
            return []
        }
        let actualCount = Int(actualBytes) / MemoryLayout<pid_t>.stride
        return Array(pids.prefix(actualCount))
    }

    private static func extractProcessName(bsd: proc_bsdinfo, pid: pid_t) -> String {
        let name = withUnsafeBytes(of: bsd.pbi_name) { raw -> String in
            let ptr = raw.bindMemory(to: CChar.self).baseAddress!
            return String(cString: ptr)
        }
        if !name.isEmpty {
            return name
        }
        let comm = withUnsafeBytes(of: bsd.pbi_comm) { raw -> String in
            let ptr = raw.bindMemory(to: CChar.self).baseAddress!
            return String(cString: ptr)
        }
        if !comm.isEmpty {
            return comm
        }
        return "PID \(pid)"
    }

    private static func extractBundleIdentifierIfApp(pid: pid_t) -> String? {
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let len = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        guard len > 0 else {
            return nil
        }
        let path = pathBuffer.withUnsafeBufferPointer { buf -> String in
            let ptr = buf.baseAddress!
            return String(cString: ptr)
        }
        guard let range = path.range(of: ".app/Contents/MacOS/") else {
            return nil
        }
        let bundlePath = String(path[..<range.lowerBound]) + ".app"
        return Bundle(path: bundlePath)?.bundleIdentifier
    }
}
