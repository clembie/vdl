import Foundation

/// One yt-dlp invocation. Output arrives line by line from both streams, the
/// tail of stderr is kept for classifying failures, and cancelling the calling
/// Task terminates the process.
public final class YtDlpProcess: @unchecked Sendable {
    public enum Stream: Sendable { case stdout, stderr }

    public struct Result: Sendable {
        public var status: Int32
        /// The last 16 KB of stderr.
        public var stderr: String
    }

    private let executable: URL
    private let environment: [String: String]?
    private let process = Process()
    private let lock = NSLock()
    private var buffers: [Stream: Data] = [.stdout: Data(), .stderr: Data()]
    private var stderrTail = Data()
    private var cancelled = false

    /// `environment` replaces the inherited one when given (the tests use it to
    /// configure the stub yt-dlp).
    public init(executable: URL, environment: [String: String]? = nil) {
        self.executable = executable
        self.environment = environment
    }

    /// Runs to completion and returns the exit status; a non-zero status is not
    /// an error here, since the caller decides whether to retry. Throws
    /// CancellationError if the Task is cancelled.
    public func run(_ args: [String], onLine: @escaping @Sendable (Stream, String) -> Void) async throws -> Result {
        process.executableURL = executable
        process.arguments = args
        if let environment { process.environment = environment }
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err

        let status: Int32 = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Int32, Error>) in
                // Finish once both pipes are at EOF *and* the process has exited:
                // output can still be in flight after exit (the final-path line is
                // printed just before it). Each of the three signals leaves once.
                let done = DispatchGroup()
                for (pipe, stream) in [(out, Stream.stdout), (err, .stderr)] {
                    done.enter()
                    pipe.fileHandleForReading.readabilityHandler = { h in
                        let data = h.availableData
                        if data.isEmpty {
                            h.readabilityHandler = nil
                            done.leave()
                        } else {
                            self.consume(data, from: stream, onLine)
                        }
                    }
                }
                done.enter()
                process.terminationHandler = { p in
                    if self.lock.withLock({ self.cancelled }) {
                        // Don't wait for EOF: a child (ffmpeg merging) may still hold
                        // the pipes open.
                        out.fileHandleForReading.readabilityHandler = nil
                        err.fileHandleForReading.readabilityHandler = nil
                        cont.resume(throwing: CancellationError())
                        return
                    }
                    done.leave()
                    done.notify(queue: .global()) {
                        self.flush(onLine)
                        cont.resume(returning: p.terminationStatus)
                    }
                }
                do { try process.run() } catch {
                    out.fileHandleForReading.readabilityHandler = nil
                    err.fileHandleForReading.readabilityHandler = nil
                    cont.resume(throwing: error)
                }
            }
        } onCancel: {
            self.cancel()
        }
        let tail = lock.withLock { String(decoding: stderrTail, as: UTF8.self) }
        return Result(status: status, stderr: tail)
    }

    public func cancel() {
        lock.withLock { cancelled = true }
        if process.isRunning { process.terminate() }
    }

    private func consume(_ data: Data, from stream: Stream, _ onLine: (Stream, String) -> Void) {
        guard !data.isEmpty else { return }
        var lines: [String] = []
        lock.withLock {
            if stream == .stderr {
                stderrTail.append(data)
                if stderrTail.count > 16_384 { stderrTail = Data(stderrTail.suffix(16_384)) }
            }
            var buffer = buffers[stream]!
            buffer.append(data)
            while let nl = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                lines.append(String(decoding: buffer[buffer.startIndex..<nl], as: UTF8.self))
                buffer.removeSubrange(buffer.startIndex...nl)
            }
            buffers[stream] = buffer
        }
        for line in lines { onLine(stream, line) }
    }

    /// A last line with no trailing newline.
    private func flush(_ onLine: (Stream, String) -> Void) {
        for stream in [Stream.stdout, .stderr] {
            let rest: Data = lock.withLock {
                defer { buffers[stream] = Data() }
                return buffers[stream]!
            }
            if !rest.isEmpty { onLine(stream, String(decoding: rest, as: UTF8.self)) }
        }
    }
}
