import Foundation

/// A per-request serial delegate streams DMGs to disk and bounds API response memory.
final class ReleaseTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let configuration: URLSessionConfiguration
    private let maximumSize: Int64
    private let file: URL?
    private let api: Bool
    private let progress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var cancelled = false
    private var session: URLSession?
    private var continuation: CheckedContinuation<Data, Error>?
    private var handle: FileHandle?
    private var data = Data()
    private var received: Int64 = 0
    private var failure: Error?

    init(configuration: URLSessionConfiguration, maximumSize: Int64, file: URL?, api: Bool,
         progress: @escaping @Sendable (Double) -> Void) {
        self.configuration = configuration
        self.maximumSize = maximumSize
        self.file = file
        self.api = api
        self.progress = progress
    }

    func run(_ request: URLRequest) async throws -> Data {
        try Task.checkCancellation()
        if let file { handle = try FileHandle(forWritingTo: file) }
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                defer { lock.unlock() }
                guard !cancelled else {
                    try? handle?.close()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                self.continuation = continuation
                let queue = OperationQueue()
                queue.maxConcurrentOperationCount = 1
                let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
                self.session = session
                session.dataTask(with: request).resume()
            }
        }, onCancel: { self.cancel() })
    }

    private func cancel() {
        lock.lock()
        cancelled = true
        let session = session
        lock.unlock()
        session?.invalidateAndCancel()
    }

    private func active() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return !cancelled
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        guard active(), let url = request.url,
              api ? ReleaseURLPolicy.api(url) : ReleaseURLPolicy.redirect(url) else {
            failure = ReleaseUpdateError.unsafeURL
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard active() else { completionHandler(.cancel); return }
        guard let response = response as? HTTPURLResponse, let url = response.url,
              api ? ReleaseURLPolicy.api(url) : ReleaseURLPolicy.redirect(url) else {
            failure = ReleaseUpdateError.unsafeURL
            completionHandler(.cancel)
            return
        }
        guard response.statusCode == 200 else {
            failure = ReleaseUpdateError.httpStatus(response.statusCode)
            completionHandler(.cancel)
            return
        }
        guard response.expectedContentLength <= maximumSize else {
            failure = ReleaseUpdateError.sizeMismatch
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
        guard active(), failure == nil else { return }
        received += Int64(chunk.count)
        guard received <= maximumSize else {
            failure = ReleaseUpdateError.sizeMismatch
            dataTask.cancel()
            return
        }
        do {
            if let handle { try handle.write(contentsOf: chunk) } else { data.append(chunk) }
            if active() { progress(Double(received) / Double(maximumSize)) }
        } catch {
            failure = ReleaseUpdateError.fileOperation
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        do { try handle?.close() } catch { failure = ReleaseUpdateError.fileOperation }
        lock.lock()
        let continuation = continuation
        self.continuation = nil
        let cancelled = cancelled
        lock.unlock()
        if cancelled { continuation?.resume(throwing: CancellationError()) }
        else if let failure { continuation?.resume(throwing: failure) }
        else if error != nil { continuation?.resume(throwing: ReleaseUpdateError.network) }
        else { continuation?.resume(returning: data) }
        session.finishTasksAndInvalidate()
    }
}
