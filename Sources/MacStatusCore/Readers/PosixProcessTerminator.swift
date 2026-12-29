import Foundation
import AppKit
import Darwin

public struct PosixProcessTerminator: ProcessTerminating, Sendable {
    public static let protectedProcessNames: Set<String> = [
        "kernel_task",
        "launchd",
        "WindowServer",
        "loginwindow"
    ]

    public init() {}

    public func terminate(pid: pid_t, force: Bool) async -> TerminationResult {
        if pid <= 1 {
            return .protectedProcess(pid: pid, reason: "Sistem çekirdek veya başlatma süreci kapatılamaz (PID \(pid))")
        }
        if pid == getpid() {
            return .protectedProcess(pid: pid, reason: "MacStatus kendi sürecini kapatamaz")
        }

        if let name = processName(for: pid), Self.protectedProcessNames.contains(name) {
            return .protectedProcess(pid: pid, reason: "Korumalı sistem süreci kapatılamaz: \(name)")
        }

        if !force {
            let appTerminated = await MainActor.run {
                if let app = NSRunningApplication(processIdentifier: pid) {
                    return app.terminate()
                }
                return false
            }

            if !appTerminated {
                let killRes = Darwin.kill(pid, SIGTERM)
                if killRes == -1 {
                    return mapErrno(errno, pid: pid)
                }
            }

            if await waitForExit(pid: pid, maxAttempts: 20, interval: .milliseconds(50)) {
                return .terminatedGracefully(pid: pid)
            }

            return .failed(
                pid: pid,
                code: ETIMEDOUT,
                message: "Süreç nazik kapatma isteğine yanıt vermedi"
            )
        } else {
            let appTerminated = await MainActor.run {
                if let app = NSRunningApplication(processIdentifier: pid) {
                    return app.terminate()
                }
                return false
            }

            if !appTerminated {
                let termRes = Darwin.kill(pid, SIGTERM)
                if termRes == -1 {
                    return mapErrno(errno, pid: pid)
                }
            }

            if await waitForExit(pid: pid, maxAttempts: 6, interval: .milliseconds(50)) {
                return .terminatedGracefully(pid: pid)
            }

            let sigkillRes = Darwin.kill(pid, SIGKILL)
            if sigkillRes == -1 {
                let err = errno
                if err == ESRCH {
                    return .terminatedGracefully(pid: pid)
                }
                return mapErrno(err, pid: pid)
            }

            if await waitForExit(pid: pid, maxAttempts: 15, interval: .milliseconds(40)) {
                return .terminatedForcefully(pid: pid)
            }

            return .failed(
                pid: pid,
                code: ETIMEDOUT,
                message: "Süreç SIGKILL sonrasında henüz sonlanmadı"
            )
        }
    }

    private func mapErrno(_ err: Int32, pid: pid_t) -> TerminationResult {
        switch err {
        case ESRCH:
            return .notFound(pid: pid)
        case EPERM:
            return .permissionDenied(pid: pid)
        default:
            return .failed(pid: pid, code: err, message: String(cString: strerror(err)))
        }
    }

    private func waitForExit(pid: pid_t, maxAttempts: Int, interval: Duration) async -> Bool {
        for _ in 0..<maxAttempts {
            if isProcessDead(pid: pid) {
                return true
            }
            try? await Task.sleep(for: interval)
        }
        return isProcessDead(pid: pid)
    }

    private func isProcessDead(pid: pid_t) -> Bool {
        if Darwin.kill(pid, 0) == -1 && errno == ESRCH {
            return true
        }
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let res = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size)
        if res <= 0 {
            // If proc_pidinfo fails with ESRCH via errno or process vanished
            return Darwin.kill(pid, 0) == -1 && errno == ESRCH
        }
        return bsd.pbi_status == UInt32(SZOMB)
    }

    private func processName(for pid: pid_t) -> String? {
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        let res = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size)
        guard res == size else {
            return nil
        }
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
        return comm.isEmpty ? nil : comm
    }
}
