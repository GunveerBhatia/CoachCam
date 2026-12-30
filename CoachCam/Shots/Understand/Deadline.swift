import Foundation

/// Races work against a clock without waiting for work that ignores cancellation.
/// (A task group would wait for every child; Apple's model may not stop when cancelled.)
enum Deadline {
    /// The work's value, or nil if `seconds` pass first (or the caller is cancelled).
    /// The work is cancelled when the clock wins. `late` gets the value if it still arrives
    /// after the clock won (for the log; it is never shown).
    static func run<T: Sendable>(seconds: Double,
                                 late: (@Sendable (T) -> Void)? = nil,
                                 _ work: @escaping @Sendable () async -> T) async -> T? {
        let gate = Gate<T>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<T?, Never>) in
                gate.set(c)
                let job = Task {
                    let v = await work()
                    if !gate.resume(v) { late?(v) }
                }
                gate.job = job
                Task {
                    try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
                    if gate.resume(nil) { job.cancel() }
                }
            }
        } onCancel: {
            if gate.resume(nil) { gate.job?.cancel() }
        }
    }

    /// Resumes the continuation once; later callers get false.
    private final class Gate<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T?, Never>?
        private var done = false
        private var _job: Task<Void, Never>?

        var job: Task<Void, Never>? {
            get { lock.lock(); defer { lock.unlock() }; return _job }
            set { lock.lock(); _job = newValue; lock.unlock() }
        }

        func set(_ c: CheckedContinuation<T?, Never>) {
            lock.lock()
            if done { lock.unlock(); c.resume(returning: nil); return }
            continuation = c
            lock.unlock()
        }

        /// True if this call delivered the result.
        func resume(_ value: T?) -> Bool {
            lock.lock()
            guard !done else { lock.unlock(); return false }
            done = true
            let c = continuation
            continuation = nil
            lock.unlock()
            c?.resume(returning: value)
            return true
        }
    }
}
