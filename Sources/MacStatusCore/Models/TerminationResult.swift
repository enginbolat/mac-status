import Foundation

public enum TerminationResult: Sendable, Equatable {
    case terminatedGracefully(pid: pid_t)
    case terminatedForcefully(pid: pid_t)
    case notFound(pid: pid_t)
    case protectedProcess(pid: pid_t, reason: String)
    case permissionDenied(pid: pid_t)
    case failed(pid: pid_t, code: Int32, message: String)
}
