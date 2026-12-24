import Darwin
import Foundation

/// One synchronous request, not a Live transport. Only the reader closes its
/// descriptor. Disarming under the same lock prevents shutdown after FD reuse.
package final class RuntimeRequestWait: @unchecked Sendable {
    private let lock = NSLock()
    private var descriptor: Int32?
    private var interrupted = false
    private var submitted = false

    // Remains true after disarm: a failed write may still have reached the peer.
    var submissionStarted: Bool { lock.withLock { submitted } }

    package init() {}

    package func interrupt() {
        lock.withLock {
            interrupted = true
            if let descriptor { _ = shutdown(descriptor, SHUT_RDWR) }
        }
    }

    func checkCancellation() throws {
        try lock.withLock {
            if interrupted { throw RuntimeClientError.interrupted }
        }
    }

    // The hello lease can wake a blocked reader but is not a business write.
    func bindHandshake(_ descriptor: Int32) throws {
        try lock.withLock {
            guard !interrupted else { throw RuntimeClientError.interrupted }
            self.descriptor = descriptor
        }
    }

    func arm(_ descriptor: Int32) throws {
        try lock.withLock {
            guard !interrupted else { throw RuntimeClientError.interrupted }
            submitted = true
            self.descriptor = descriptor
        }
    }

    func disarm() { lock.withLock { descriptor = nil } }
}
