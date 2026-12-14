import CryptoKit
import Foundation

// Compile with Sources/AppUpdaterRelease.swift and Sources/UpdateDownload.swift.
// Every URLSession request is handled here. No real release, account or app is needed.
private struct Reply {
    enum End { case finish, disconnect, wait }
    let status: Int
    let data: Data
    let headers: [String: String]
    let end: End

    init(_ data: Data, status: Int = 200, range: String? = nil, length: Int? = nil,
         type: String = "application/octet-stream",
         end: End = .finish) {
        self.status = status
        self.data = data
        self.end = end
        var fields = ["Content-Length": String(length ?? data.count), "Accept-Ranges": "bytes"]
        if let range { fields["Content-Range"] = range }
        fields["Content-Type"] = type
        headers = fields
    }
}

private final class ArchiveProtocol: URLProtocol, @unchecked Sendable {
    final class Script: @unchecked Sendable {
        private let lock = NSLock()
        private var replies: [Reply] = []
        private var history: [URLRequest] = []

        func plan(_ steps: Reply...) {
            lock.withLock { replies = steps; history = [] }
        }

        func next(_ request: URLRequest) -> Reply {
            lock.withLock {
                history.append(request)
                return replies.count == 1 ? replies[0] : replies.removeFirst()
            }
        }

        var requests: [URLRequest] { lock.withLock { history } }
    }

    static let script = Script()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let reply = Self.script.next(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status,
                                       httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if !reply.data.isEmpty { client?.urlProtocol(self, didLoad: reply.data) }
        switch reply.end {
        case .finish: client?.urlProtocolDidFinishLoading(self)
        case .disconnect:
            // Allow URLSession to process the response disposition and deliver
            // the prefix before it receives the simulated network failure.
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self else { return }
                self.client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            }
        case .wait: break // Stay open until the caller cancels.
        }
    }
}

@main
struct UpdateDownloadTests {
    private static let payload = Data((0..<4096).map { UInt8(truncatingIfNeeded: $0) })
    private static let prefix = payload.prefix(1024)
    private static let suffix = Data(payload.dropFirst(prefix.count))
    private static let partial = Reply(prefix, length: payload.count, end: .disconnect)
    private static let remainder = Reply(suffix, status: 206, range: "bytes 1024-4095/4096")
    private static let unavailable = Reply(Data(), status: 503)
    private static let sources = [URL(string: "https://primary.invalid/a.zip")!,
                                  URL(string: "https://fallback.invalid/a.zip")!]
    private static let network = ArchiveProtocol.script

    private static func download(_ folder: URL, expecting data: Data = payload) async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ArchiveProtocol.self]
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let release = CaperRelease(schema: 1, bundleID: "org.keycapcaper.desktop", build: 27,
            version: "2.9.2", arch: "universal", minimumSystemVersion: "13.0",
            archive: "a.zip", sha256: hash, notes: "")
        let downloader = CaperArchiveDownload(directory: folder.appendingPathComponent("cache"),
            configuration: config, retryDelay: 0, maxBytes: 8192)
        let dest = folder.appendingPathComponent("a.zip")
        try await downloader.fetch(release, from: sources, to: dest, progress: { _ in })
        let received = try? Data(contentsOf: dest)
        precondition(received == data, "Published bytes differ from the signed archive")
    }

    private static func expectFailure(_ folder: URL, expecting data: Data = payload) async {
        do {
            try await download(folder, expecting: data)
            fatalError("Archive should have been rejected")
        } catch {
            precondition(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("a.zip").path))
        }
    }

    private static func test(_ name: String, _ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
        print("PASS", name)
        fflush(stdout)
    }

    private static func expectResume(at index: Int) {
        let requests = network.requests
        precondition(requests.indices.contains(index))
        precondition(requests[index].value(forHTTPHeaderField: "Range") == "bytes=1024-")
    }

    static func main() async throws {
        try await test("retry interrupted download at the next byte") { folder in
            network.plan(partial, remainder)
            try await download(folder)
            expectResume(at: 1)
        }
        try await test("switch source after service failure") { folder in
            network.plan(unavailable, Reply(payload))
            try await download(folder)
            precondition(network.requests.map(\.url) == sources)
        }
        try await test("resume after exhausted retries with a new downloader") { folder in
            network.plan(partial, unavailable)
            await expectFailure(folder)
            network.plan(remainder)
            try await download(folder)
            expectResume(at: 0)
        }
        try await test("replace partial file when server ignores Range") { folder in
            network.plan(partial, Reply(payload))
            try await download(folder)
            expectResume(at: 1)
        }
        try await test("empty 416 clears a stale offset before retrying") { folder in
            network.plan(partial, Reply(Data(), status: 416), Reply(payload))
            try await download(folder)
            expectResume(at: 1)
            precondition(network.requests.count == 3)
            precondition(network.requests[2].value(forHTTPHeaderField: "Range") == nil)
        }
        for type in ["text/html; charset=utf-8", "application/json"] {
            try await test("preserve partial file across a 200 \(type) error page") { folder in
                network.plan(partial, Reply(Data("error".utf8), type: type), remainder)
                try await download(folder)
                expectResume(at: 1)
                expectResume(at: 2)
            }
        }
        for range in ["bytes 0-3071/4096", "bytes 1024-4095/4097", "bytes 1024-4095/99999", "bad"] {
            try await test("reject invalid partial response \(range)") { folder in
                network.plan(partial, Reply(suffix, status: 206, range: range))
                await expectFailure(folder)
                expectResume(at: 1)
            }
        }
        try await test("reject corrupt content, then recover") { folder in
            network.plan(Reply(Data(repeating: 0, count: payload.count)))
            await expectFailure(folder)
            network.plan(Reply(payload))
            try await download(folder)
            precondition(network.requests.first?.value(forHTTPHeaderField: "Range") == nil)
        }
        try await test("reject oversized signed archive") { folder in
            let oversized = Data(repeating: 42, count: 8193)
            network.plan(Reply(oversized))
            await expectFailure(folder, expecting: oversized)
        }
        try await test("reject bytes beyond the declared content length") { folder in
            network.plan(Reply(payload, length: 4095))
            await expectFailure(folder)
        }
        try await test("same filename with a new digest does not reuse old bytes") { folder in
            network.plan(partial, unavailable)
            await expectFailure(folder)
            let other = Data(payload.reversed())
            network.plan(Reply(other))
            try await download(folder, expecting: other)
            precondition(network.requests.first?.value(forHTTPHeaderField: "Range") == nil)
        }
        try await test("cancel in flight and resume later") { folder in
            network.plan(Reply(prefix, length: payload.count, end: .wait))
            let task = Task { try await download(folder) }
            // Wait until the prefix has actually reached disk before cancelling the request.
            let cache = folder.appendingPathComponent("cache")
            for _ in 0..<200 {
                let files = FileManager.default.enumerator(at: cache, includingPropertiesForKeys: [.fileSizeKey])
                if files?.contains(where: { item in
                    guard let file = item as? URL else { return false }
                    return (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) == prefix.count
                }) == true { break }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            task.cancel()
            if case .success = await task.result { fatalError("Cancelled request succeeded") }
            network.plan(remainder)
            try await download(folder)
            expectResume(at: 0)
        }
    }
}
