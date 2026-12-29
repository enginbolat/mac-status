import Foundation

public protocol ProcessTerminating: Sendable {
    func terminate(pid: pid_t, force: Bool) async -> TerminationResult
}
