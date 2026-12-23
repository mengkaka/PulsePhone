import Darwin
import Foundation

/// One synchronous request, not a Live transport. Only the reader closes its
/// descriptor. Disarming under the same lock prevents shutdown after FD reuse.
package final class RuntimeRequestWait: @unchecked Sendable {
    private let lock = NSLock()
    private var descriptor: Int32?
    private var interrupted = false

    package init() {}

    package func interrupt() {
        lock.withLock {
            interrupted = true
            if let descriptor { _ = shutdown(descriptor, SHUT_RDWR) }
        }
    }

    func arm(_ descriptor: Int32) throws {
        try lock.withLock {
            guard !interrupted else { throw RuntimeClientError.interrupted }
            self.descriptor = descriptor
        }
    }

    func disarm() { lock.withLock { descriptor = nil } }
}
