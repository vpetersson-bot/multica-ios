#if DEBUG
    import Darwin
    import Foundation

    /// UI-test diagnostics, compiled into Debug builds only. When the main
    /// thread stops answering for 5 seconds, writes its backtrace to the file
    /// named by `MULTICA_STALL_LOG`, then again every 5 seconds the stall
    /// lasts, so a UI test that times out can attach where the app was stuck.
    /// XCTest can't take spindumps on the simulator.
    enum MainThreadWatchdog {
        /// Starts watching when launched with `-ui-testing` and a log path.
        /// Call on the main thread.
        static func startIfRequested() {
            let process = ProcessInfo.processInfo
            guard process.arguments.contains("-ui-testing"),
                let path = process.environment["MULTICA_STALL_LOG"], !path.isEmpty,
                stallLog < 0
            else { return }
            let file = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
            guard file >= 0 else { return }
            stallLog = file
            // The UI test checks for this line, so a log it can't read fails loudly.
            append("Watching the main thread.\n")
            stallFrames = .allocate(capacity: Int(maxFrames))
            mainThread = pthread_self()
            signal(SIGUSR2, writeMainThreadBacktrace)
            let heartbeat = Heartbeat()
            Thread.detachNewThread { watch(heartbeat) }
        }

        private static func watch(_ heartbeat: Heartbeat) {
            var samples = 0
            while true {
                DispatchQueue.main.async { heartbeat.beat() }
                Thread.sleep(forTimeInterval: 1)
                let silence = Int(heartbeat.silence)
                guard silence >= 5 else {
                    samples = 0
                    continue
                }
                guard samples < 12, silence / 5 > samples, let mainThread else { continue }
                samples += 1
                append("\nMain thread unresponsive for \(silence) s:\n")
                // The handler runs on the main thread, wherever it is stuck.
                pthread_kill(mainThread, SIGUSR2)
            }
        }

        private static func append(_ text: String) {
            text.utf8CString.withUnsafeBufferPointer { _ = write(stallLog, $0.baseAddress, $0.count - 1) }
        }
    }

    /// When the main thread last ran a block from the watchdog.
    private final class Heartbeat: @unchecked Sendable {
        private let lock = NSLock()
        private var last = Date()

        func beat() { lock.withLock { last = Date() } }
        var silence: TimeInterval { lock.withLock { Date().timeIntervalSince(last) } }
    }

    // Read by the signal handler, so set up front: it must not allocate or lock.
    private nonisolated(unsafe) var stallLog: Int32 = -1
    private nonisolated(unsafe) var stallFrames: UnsafeMutablePointer<UnsafeMutableRawPointer?>?
    private nonisolated(unsafe) var mainThread: pthread_t?
    private let maxFrames: Int32 = 128

    private func writeMainThreadBacktrace(_: Int32) {
        guard let stallFrames else { return }
        let count = backtrace(stallFrames, maxFrames)
        backtrace_symbols_fd(stallFrames, count, stallLog)
    }
#endif
