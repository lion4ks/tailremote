import Foundation

extension MainActor {
    static func compatAssumeIsolated<T>(_ operation: @MainActor () throws -> T) rethrows -> T {
        precondition(Thread.isMainThread)
        return try withoutActuallyEscaping(operation) { body in
            try unsafeBitCast(body, to: (() throws -> T).self)()
        }
    }
}
