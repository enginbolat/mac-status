import Foundation
import Darwin
import Testing
@testable import MacStatusCore

@Suite("Process Monitoring & Termination")
struct ProcessMonitorAndTerminationTests {
    @Test("LibprocProcessSampler observes running processes including self")
    func samplesSelfProcess() async throws {
        let sampler = LibprocProcessSampler()
        _ = await sampler.sampleProcesses()
        try await Task.sleep(for: .milliseconds(80))
        let processes = await sampler.sampleProcesses()

        let selfPID = getpid()
        let selfProcess = processes.first { $0.pid == selfPID }
        #expect(selfProcess != nil)
        if let selfProcess {
            #expect(selfProcess.residentMemoryBytes > 0)
            #expect(selfProcess.cpuPercent >= 0.0)
            #expect(selfProcess.energyImpactScore >= 0.0)
            #expect(selfProcess.isProtectedSystemProcess == true)
        }
    }

    @Test("PosixProcessTerminator refuses protected PIDs and detects missing PIDs immediately")
    func protectedAndMissingProcesses() async {
        let terminator = PosixProcessTerminator()

        let rootResult = await terminator.terminate(pid: 1, force: false)
        if case .protectedProcess(pid: 1, reason: _) = rootResult {
            // expected
        } else {
            Issue.record("Expected protectedProcess for PID 1, got \(rootResult)")
        }

        let selfPID = getpid()
        let selfResult = await terminator.terminate(pid: selfPID, force: false)
        if case .protectedProcess(pid: selfPID, reason: _) = selfResult {
            // expected
        } else {
            Issue.record("Expected protectedProcess for self PID, got \(selfResult)")
        }

        let missingPID: pid_t = 999_991
        let missingResult = await terminator.terminate(pid: missingPID, force: false)
        #expect(missingResult == .notFound(pid: missingPID))
    }

    @Test("PosixProcessTerminator gracefully terminates a real spawned child process and removes it from list")
    func terminatesControlledChildProcessGracefully() async throws {
        let sampler = LibprocProcessSampler()
        let terminator = PosixProcessTerminator()

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["60"]
        try child.run()
        let childPID = child.processIdentifier

        defer {
            if child.isRunning {
                child.terminate()
                child.waitUntilExit()
            }
        }

        var observed = false
        for _ in 0..<20 {
            let list = await sampler.sampleProcesses()
            if list.contains(where: { $0.pid == childPID }) {
                observed = true
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(observed, "Spawned process PID \(childPID) should appear in LibprocProcessSampler")

        let result = await terminator.terminate(pid: childPID, force: false)
        #expect(result == .terminatedGracefully(pid: childPID))

        child.waitUntilExit()
        #expect(!child.isRunning)

        let postTerminationList = await sampler.sampleProcesses()
        #expect(!postTerminationList.contains(where: { $0.pid == childPID }))
    }

    @Test("PosixProcessTerminator forcefully terminates a SIGTERM-ignoring child when force is true")
    func terminatesStubbornChildForcefully() async throws {
        let sampler = LibprocProcessSampler()
        let terminator = PosixProcessTerminator()

        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sh")
        child.arguments = ["-c", "trap '' TERM; while true; do sleep 1; done"]
        try child.run()
        let childPID = child.processIdentifier

        defer {
            if child.isRunning {
                Darwin.kill(childPID, SIGKILL)
                child.waitUntilExit()
            }
        }

        // Let the shell install the TERM trap and appear in sampler
        try await Task.sleep(for: .milliseconds(150))
        let initialList = await sampler.sampleProcesses()
        #expect(initialList.contains(where: { $0.pid == childPID }))

        let result = await terminator.terminate(pid: childPID, force: true)
        #expect(result == .terminatedForcefully(pid: childPID))

        child.waitUntilExit()
        #expect(!child.isRunning)

        let afterList = await sampler.sampleProcesses()
        #expect(!afterList.contains(where: { $0.pid == childPID }))
    }
}
