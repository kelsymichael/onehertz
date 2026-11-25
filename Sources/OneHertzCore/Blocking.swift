import Dispatch

/// A Swift Concurrency `TaskExecutor` backed by GCD's global concurrent queue, for `async`
/// work that calls into blocking AVFoundation operations (`AVAssetReader` / `AVAssetWriter`).
///
/// There is one cooperative thread per CPU core and no more. When every one of them is
/// blocked inside a read or write, the work those calls wait on cannot run, and they all
/// wait for ever: CI on the eight-core M1 mini hung this way. GCD starts another thread
/// when one of its own blocks, so `withTaskExecutorPreference(BlockingExecutor.shared)`
/// keeps the cooperative pool free while staying in structured `async`/`await`.
final class BlockingExecutor: TaskExecutor {
    static let shared = BlockingExecutor()

    private let queue = DispatchQueue.global(qos: .userInitiated)

    func enqueue(_ job: consuming ExecutorJob) {
        let unowned = UnownedJob(job)
        queue.async {
            unowned.runSynchronously(on: self.asUnownedTaskExecutor())
        }
    }
}
