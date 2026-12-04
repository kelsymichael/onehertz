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

/// Hands a frame to a movie writer without waiting for ever.
///
/// A writer's own `append` waits until its input is ready and has no way out: when it is
/// never woken, the copy waits for good, with nothing on any thread and no error (CI hung
/// this way about one run in ten: research/2026-12-04/test-hang). This asks again every
/// few milliseconds, gives up when
/// the writer is no longer writing, and gives up after `limit` without a frame taken.
enum Feed {
    /// Far longer than a healthy encoder ever keeps a frame waiting.
    static let stallLimit: Duration = .seconds(30)

    enum Stop: Error, Equatable {
        /// The writer left the writing state: it failed, or was finished.
        case notWriting
        /// No frame was taken for this long.
        case stalled(Duration)
    }

    /// `offer` hands the frame over and says whether it was taken.
    static func append(
        limit: Duration = stallLimit, isWriting: () -> Bool, _ offer: () throws -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let start = clock.now
        while true {
            guard isWriting() else { throw Stop.notWriting }
            if try offer() { return }
            if clock.now - start >= limit { throw Stop.stalled(limit) }
            try await Task.sleep(for: .milliseconds(2))
        }
    }
}
