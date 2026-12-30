import Foundation

// Stand-ins for APIs that arrived in macOS 13. Declarations in this module
// take precedence over the system ones with the same name.

/// Launch at login and lock screen access are not available on Monterey.
final class SMAppService: Sendable {
    enum Status { case notRegistered, enabled, requiresApproval, notFound }

    struct Unsupported: LocalizedError {
        var errorDescription: String? { "This needs macOS 13 or later." }
    }

    static var mainApp: SMAppService { SMAppService() }
    static func daemon(plistName: String) -> SMAppService { SMAppService() }
    static func openSystemSettingsLoginItems() {}

    var status: Status { .notFound }
    func register() throws { throw Unsupported() }
    func unregister() throws {}
}

struct Duration: Sendable, Equatable {
    let nanoseconds: UInt64

    static func seconds<T: BinaryInteger>(_ value: T) -> Duration {
        Duration(nanoseconds: UInt64(value) * 1_000_000_000)
    }

    static func milliseconds<T: BinaryInteger>(_ value: T) -> Duration {
        Duration(nanoseconds: UInt64(value) * 1_000_000)
    }
}

extension Task where Success == Never, Failure == Never {
    static func sleep(for duration: Duration) async throws {
        try await Task.sleep(nanoseconds: duration.nanoseconds)
    }
}
