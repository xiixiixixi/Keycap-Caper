import Darwin
import Foundation

struct CaperDownloadProgress: Sendable {
    let bytes: Int64
    let total: Int64?
    let bytesPerSecond: Double
    let attempt: Int
}

/// Keep only untrusted archive bytes in the cache. The signed digest identifies
/// a release across redirects, interrupted installs and application launches.
struct CaperArchiveDownload {
    let directory: URL
    let configuration: URLSessionConfiguration
    let retryDelay: UInt64
    let maxBytes: Int64

    init(directory: URL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("org.keycapcaper.desktop/Updates", isDirectory: true),
         configuration: URLSessionConfiguration = .ephemeral, retryDelay: UInt64 = 1_000_000_000,
         maxBytes: Int64 = 256 * 1024 * 1024) {
        self.directory = directory
        self.configuration = configuration
        self.retryDelay = retryDelay
        self.maxBytes = maxBytes
    }

    func fetch(_ release: CaperRelease, from urls: [URL], to destination: URL,
               progress: @escaping @Sendable (CaperDownloadProgress) -> Void) async throws {
        guard !urls.isEmpty, urls.allSatisfy({ CaperRelease.remoteURL($0.absoluteString) != nil }),
              release.sha256.range(of: #"^[0-9a-f]{64}\z"#, options: .regularExpression) != nil else {
            throw CaperUpdateError("下载地址或更新包标识无效。")
        }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let part = directory.appendingPathComponent(release.sha256 + ".part")
        let fd = open(part.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        guard fd >= 0 else { throw CaperUpdateError("无法保存更新进度，请检查磁盘空间及文件夹权限。") }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_uid == getuid(), flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            throw CaperUpdateError("更新缓存不可用或已有其他下载正在进行。")
        }
        if info.st_size > maxBytes { try file.truncate(atOffset: 0) }

        // A crash may have left a complete, already downloaded archive.
        let complete = info.st_size > 0 && (try? release.verifyArchive(at: part)) != nil
        var routes = urls
        for attempt in 0..<4 {
            try Task.checkCancellation()
            if !complete {
                let offset = Int64(try file.seekToEnd())
                progress(.init(bytes: offset, total: nil, bytesPerSecond: 0, attempt: attempt))
                if attempt > 0 { try await Task.sleep(nanoseconds: retryDelay << (attempt - 1)) }
                if attempt == 2, urls.count > 1,
                   let alternate = await CaperUpdateFiles.backupArchive(for: release, primary: urls[0]) {
                    routes.append(alternate)
                }
                try Task.checkCancellation()
                let source = routes[attempt % routes.count]
                do {
                    let stream = ArchiveStream(file: file, offset: offset, limit: maxBytes, attempt: attempt, progress: progress)
                    try await stream.receive(from: source, configuration: configuration)
                    try Task.checkCancellation()
                    do { try release.verifyArchive(at: part) }
                    catch { try file.truncate(atOffset: 0); throw error }
                } catch {
                    try Task.checkCancellation()
                    if attempt == 3 || (error as NSError).domain == NSCocoaErrorDomain { throw error }
                    continue
                }
            }
            try Task.checkCancellation()
            try fm.copyItem(at: part, to: destination)
            try? fm.removeItem(at: part)
            return
        }
    }
}

/// One request. URLSession serializes response, data and completion callbacks
/// on its delegate queue. A dropped connection leaves the last written byte on disk.
private final class ArchiveStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let file: FileHandle
    private let limit: Int64
    private let attempt: Int
    private let progress: @Sendable (CaperDownloadProgress) -> Void
    private var count: Int64
    private var expected: Int64?
    private var failure: Error?
    private var completion: CheckedContinuation<Void, Error>?
    private var lastUpdate: TimeInterval = 0
    private var lastCount: Int64 = 0
    private var rate: Double = 0

    init(file: FileHandle, offset: Int64, limit: Int64, attempt: Int,
         progress: @escaping @Sendable (CaperDownloadProgress) -> Void) {
        self.file = file
        self.count = offset
        self.limit = limit
        self.attempt = attempt
        self.progress = progress
    }

    private func prepare(_ request: inout URLRequest) {
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        if count > 0 { request.setValue("bytes=\(count)-", forHTTPHeaderField: "Range") }
    }

    func receive(from url: URL, configuration: URLSessionConfiguration) async throws {
        let config = configuration.copy() as! URLSessionConfiguration
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 3600
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        prepare(&request)
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                session.delegateQueue.addOperation {
                    self.completion = continuation
                    if let error = self.failure {
                        self.finish(error)
                    } else {
                        task.resume()
                    }
                }
            }
        } onCancel: { task.cancel() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, CaperRelease.remoteURL(url.absoluteString) != nil else {
            completionHandler(nil)
            return
        }
        var redirect = request
        prepare(&redirect)
        completionHandler(redirect)
    }

    private func accept(_ response: HTTPURLResponse) throws {
        let length = response.expectedContentLength
        if response.statusCode == 200 || response.statusCode == 206 {
            guard length <= limit, length != 0 else { throw CaperUpdateError("更新包大小异常。") }
            if let type = response.value(forHTTPHeaderField: "Content-Type")?.lowercased(),
               type.hasPrefix("text/") || type.hasPrefix("application/json") {
                throw CaperUpdateError("下载地址返回了网页，已保留下载进度。")
            }
        }
        switch response.statusCode {
        case 200:
            // Some servers ignore Range. Only append a confirmed 206 reply.
            expected = length > 0 ? length : nil
            try file.truncate(atOffset: 0)
            try file.seek(toOffset: 0)
            count = 0
        case 206:
            let range = response.value(forHTTPHeaderField: "Content-Range") ?? ""
            let fields = range.dropFirst(6).split(omittingEmptySubsequences: false, whereSeparator: { $0 == "-" || $0 == "/" })
            guard range.lowercased().hasPrefix("bytes "), fields.count == 3,
                  Int64(fields[0]) == count, let end = Int64(fields[1]), let size = Int64(fields[2]),
                  size > count, size <= limit, end == size - 1, length < 0 || length == size - count else {
                throw CaperUpdateError("服务器返回的续传位置不正确，请重试。")
            }
            expected = size
        case 416:
            try file.truncate(atOffset: 0)
            throw CaperUpdateError("下载位置已失效，需要重新下载。")
        default:
            throw CaperUpdateError("下载地址暂时不可用（\(response.statusCode)），请稍后重试。")
        }
        lastUpdate = ProcessInfo.processInfo.systemUptime
        lastCount = count
        report()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        do {
            guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            try accept(response)
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    private func report() {
        progress(.init(bytes: count, total: expected, bytesPerSecond: rate, attempt: attempt))
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil else { return }
        do {
            guard data.count <= (expected ?? limit) - count else { throw CaperUpdateError("下载的数据超过更新包大小。") }
            try file.write(contentsOf: data)
            count += Int64(data.count)
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastUpdate >= 0.35 || count == expected {
                rate = Double(count - lastCount) / max(0.01, now - lastUpdate)
                lastCount = count
                lastUpdate = now
                report()
            }
        } catch {
            failure = error
            dataTask.cancel()
        }
    }

    private func finish(_ error: Error?) {
        if let error { failure = error; completion?.resume(throwing: error) }
        else { completion?.resume() }
        completion = nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let short = count == 0 || expected.map { count != $0 } == true
        finish(failure ?? error ?? (short ? URLError(.networkConnectionLost) : nil))
    }
}
