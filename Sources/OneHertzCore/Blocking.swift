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

/// Lets a few pieces of work run at once. The rest wait their turn without holding a thread.
actor Gate {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(atOnce count: Int) {
        free = count
    }

    private func enter() async {
        if free > 0 {
            free -= 1
        } else {
            await withCheckedContinuation { waiting.append($0) }
        }
    }

    private func leave() {
        if waiting.isEmpty {
            free += 1
        } else {
            waiting.removeFirst().resume()
        }
    }

    nonisolated func run<Value>(_ work: () async throws -> Value) async throws -> Value {
        await enter()
        do {
            let value = try await work()
            await leave()
            return value
        } catch {
            await leave()
            throw error
        }
    }
}
