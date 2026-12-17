import CryptoKit
import Darwin
import Foundation

struct CaperUpdateError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct CaperRelease: Decodable {
    let schema: Int
    let bundleID: String
    let build: Int
    let version: String
    let arch: String
    let minimumSystemVersion: String
    let archive: String
    let sha256: String
    let notes: String

    private struct Envelope: Decodable {
        let payload: Data
        let signature: Data
    }

    static var localChannel: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("org.keycapcaper.desktop/Updates/channel/latest.json")
    }

    static func remoteURL(_ address: String) -> URL? {
        guard let parts = URLComponents(string: address), parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.fragment == nil, !parts.path.isEmpty, !parts.path.hasSuffix("/") else { return nil }
        return parts.url
    }

    static func verified(_ bytes: Data, key: Data, bundleID: String) throws -> CaperRelease {
        guard bytes.count <= 256 * 1024,
              let envelope = try? JSONDecoder().decode(Envelope.self, from: bytes),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key),
              publicKey.isValidSignature(envelope.signature, for: envelope.payload) else {
            throw CaperUpdateError("更新清单的发布签名无效。请检查更新来源，或稍后重试。")
        }
        let r = try JSONDecoder().decode(Self.self, from: envelope.payload)
        guard r.schema == 1, r.bundleID == bundleID, r.build > 0, !r.version.isEmpty,
              !r.version.contains(where: { $0.isNewline }), r.version.count <= 40,
              r.archive.range(of: #"^[A-Za-z0-9][A-Za-z0-9._-]{0,180}\.zip\z"#, options: .regularExpression) != nil,
              r.sha256.range(of: #"^[0-9a-f]{64}\z"#, options: .regularExpression) != nil else {
            throw CaperUpdateError("更新清单与应用不匹配。请检查发布的版本和文件。")
        }
        #if arch(arm64)
        let cpu = "arm64"
        #elseif arch(x86_64)
        let cpu = "x86_64"
        #else
        let cpu = "unsupported"
        #endif
        guard [cpu, "universal"].contains(r.arch) else { throw CaperUpdateError("此更新与当前处理器不兼容。") }
        let elements = r.minimumSystemVersion.split(separator: ".", omittingEmptySubsequences: false)
        let components = elements.compactMap { Int($0) }
        guard (1...3).contains(elements.count), components.count == elements.count,
              components.allSatisfy({ (0...999).contains($0) }) else { throw CaperUpdateError("更新清单的系统版本无效。") }
        let v = components + [0, 0]
        guard ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: v[0], minorVersion: v[1], patchVersion: v[2])) else {
            throw CaperUpdateError("此更新需要系统版本 " + r.minimumSystemVersion + " 或更高版本。")
        }
        return r
    }

    func verifyArchive(at url: URL) throws {
        let reader = try FileHandle(forReadingFrom: url)
        defer { try? reader.close() }
        var digest = SHA256()
        while let chunk = try reader.read(upToCount: 262144), !chunk.isEmpty { digest.update(data: chunk) }
        let hash = digest.finalize().map { String(format: "%02x", $0) }.joined()
        guard hash == sha256 else { throw CaperUpdateError("更新包未通过完整性校验，请重新下载。") }
    }
}

private final class CaperDownloadPolicy: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let limit: Int64
    let progress: @Sendable (Double) -> Void

    init(limit: Int64, progress: @escaping @Sendable (Double) -> Void) {
        self.limit = limit
        self.progress = progress
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(request.url.flatMap { CaperRelease.remoteURL($0.absoluteString) } == nil ? nil : request)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > limit || totalBytesExpectedToWrite > limit { downloadTask.cancel(); return }
        if totalBytesExpectedToWrite > 0 { progress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) }
    }
}

enum CaperUpdateFiles {
    private static let repository = "xiixiixixi/Keycap-Caper"
    static let official = URL(string: "https://github.com/\(repository)/releases/latest/download/latest.json")!

    typealias MetadataReader = (URL, Int64) async throws -> Data

    private static func readMetadata(_ url: URL, limit: Int64) async throws -> Data {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        try await fetch(url, to: temp, limit: limit)
        return try Data(contentsOf: temp)
    }

    // Only the official channel may switch to GitHub's release API. The public
    // asset ID is a route, never a substitute for the publisher's signature.
    private static func asset(named name: String, tag: String? = nil,
                              read: MetadataReader = readMetadata) async throws -> URL {
        struct Entry: Decodable {
            struct Asset: Decodable { let id: Int64; let name: String }
            let assets: [Asset]
        }
        let api = URL(string: "https://api.github.com/repos/\(repository)/releases/")!
        let path = tag.map { "tags/" + $0 } ?? "latest"
        let bytes = try await read(api.appendingPathComponent(path), 512 * 1024)
        let entry = try JSONDecoder().decode(Entry.self, from: bytes)
        guard let id = entry.assets.first(where: { $0.name == name })?.id, id > 0 else {
            throw CaperUpdateError("此版本暂无可用的备用下载地址。")
        }
        return api.appendingPathComponent("assets/\(id)")
    }

    private static func tag(for release: CaperRelease) -> String? {
        guard release.version.range(of: #"^[0-9]+\.[0-9]+(\.[0-9]+)?\z"#, options: .regularExpression) != nil else { return nil }
        return "v" + release.version + (release.version.split(separator: ".").count == 2 ? ".0" : "")
    }

    static func backupArchive(for release: CaperRelease, primary: URL) async -> URL? {
        guard let tag = tag(for: release), primary == pinnedArchive(for: release) else { return nil }
        return try? await asset(named: release.archive, tag: tag)
    }

    static func pinnedArchive(for release: CaperRelease) -> URL? {
        guard let tag = tag(for: release) else { return nil }
        return URL(string: "https://github.com/\(repository)/releases/download/\(tag)/")?.appendingPathComponent(release.archive)
    }

    static func fetch(_ url: URL, to dest: URL, limit: Int64, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let fileManager = FileManager.default
        func ensureSize(_ file: URL) throws {
            let info = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard info.isRegularFile == true, let size = info.fileSize, size > 0, size <= limit else {
                throw CaperUpdateError("更新文件大小无效。")
            }
        }
        if url.isFileURL {
            guard fileManager.fileExists(atPath: url.path) else { throw CaperUpdateError("本机发布目录里暂时找不到更新文件。") }
            try ensureSize(url)
            try fileManager.copyItem(at: url, to: dest)
        } else {
            guard CaperRelease.remoteURL(url.absoluteString) != nil else { throw CaperUpdateError("网络更新源必须使用安全连接。") }
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 15
            config.timeoutIntervalForResource = 45
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }
            let policy = CaperDownloadPolicy(limit: limit, progress: progress)
            var request = URLRequest(url: url)
            if (url.host == official.host && url.path == official.path) ||
               (url.host == "api.github.com" && url.path.hasPrefix("/repos/\(repository)/releases/")) {
                request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            }
            if url.host == "api.github.com", url.path.contains("/releases/assets/") {
                request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
            }
            let (file, response) = try await session.download(for: request, delegate: policy)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw CaperUpdateError("更新服务器没有返回文件，请检查地址或稍后重试。")
            }
            try ensureSize(file)
            try fileManager.moveItem(at: file, to: dest)
        }
        try ensureSize(dest)
    }

    static func check(channel: URL, bundle: Bundle = .main) async throws -> CaperRelease {
        guard let keyURL = bundle.url(forResource: "UpdatePublicKey", withExtension: "txt"),
              let text = try? String(contentsOf: keyURL, encoding: .utf8),
              let key = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)), let id = bundle.bundleIdentifier else {
            throw CaperUpdateError("此安装缺少发布验证密钥，请使用完整安装包。")
        }
        return try await checkManifest(channel: channel, key: key, bundleID: id, read: readMetadata)
    }

    static func checkManifest(channel: URL, key: Data, bundleID: String, read: MetadataReader) async throws -> CaperRelease {
        // A gateway can return its own page with HTTP 200. Accept a route
        // only once the downloaded bytes pass every publisher check.
        func verified(at url: URL) async throws -> CaperRelease {
            try Task.checkCancellation()
            let bytes = try await read(url, 256 * 1024)
            try Task.checkCancellation()
            return try CaperRelease.verified(bytes, key: key, bundleID: bundleID)
        }
        guard channel == official else { return try await verified(at: channel) }
        var request = URLComponents(url: official, resolvingAgainstBaseURL: false)!
        request.queryItems = [URLQueryItem(name: "check", value: String(Int(Date().timeIntervalSince1970)))]
        do {
            return try await verified(at: request.url!)
        } catch {
            try Task.checkCancellation()
        }
        do {
            let backup = try await asset(named: "latest.json", read: read)
            return try await verified(at: backup)
        } catch {
            try Task.checkCancellation()
        }
        return try await verified(at: official)
    }

    /// The installer takes ownership of this private sibling directory only after it launches.
    static func stage(_ release: CaperRelease, channel: URL, bundle: Bundle = .main,
                      progress: @escaping @Sendable (CaperDownloadProgress) -> Void) async throws -> URL {
        let fm = FileManager.default
        let destination = bundle.bundleURL
        let parent = destination.deletingLastPathComponent()
        let stage = parent.appendingPathComponent(".keycap-update-" + UUID().uuidString, isDirectory: true)
        let currentBuild = Int(bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
        guard release.build > currentBuild, fm.isWritableFile(atPath: parent.path) else {
            throw CaperUpdateError("请从可写的「应用程序」目录运行，再安装较新的版本。")
        }
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            let zip = stage.appendingPathComponent("update.zip")
            let package = channel.deletingLastPathComponent().appendingPathComponent(release.archive)
            if package.isFileURL {
                try await fetch(package, to: zip, limit: 256 * 1024 * 1024)
            } else {
                var sources = [package]
                if channel == official, let pinned = pinnedArchive(for: release) {
                    sources.insert(pinned, at: 0)
                }
                try await CaperArchiveDownload().fetch(release, from: sources, to: zip, progress: progress)
            }
            try Task.checkCancellation()
            try release.verifyArchive(at: zip)
            // bsdtar's default safe extraction rejects traversal through .. and symlinks.
            try command("/usr/bin/tar", ["-xf", zip.path, "-C", stage.path, "--no-same-owner"])
            try fm.removeItem(at: zip)
            let contents = try fm.contentsOfDirectory(atPath: stage.path)
            guard contents == ["Keycap Caper.app"] else { throw CaperUpdateError("更新包的目录结构无效。") }
            let app = stage.appendingPathComponent("Keycap Caper.app")
            let infoFile = app.appendingPathComponent("Contents/Info.plist")
            let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: infoFile), format: nil) as? [String: Any]
            guard info?["CFBundleIdentifier"] as? String == release.bundleID,
                  info?["CFBundleVersion"] as? String == String(release.build),
                  info?["CFBundleShortVersionString"] as? String == release.version else {
                throw CaperUpdateError("应用的实际版本与签名清单不符。")
            }
            #if arch(arm64)
            let cpu = CPU_TYPE_ARM64
            #elseif arch(x86_64)
            let cpu = CPU_TYPE_X86_64
            #endif
            guard let name = info?["CFBundleExecutable"] as? String, !name.isEmpty, !name.contains("/"),
                  Bundle(url: app)?.executableArchitectures?.contains(NSNumber(value: cpu)) == true else {
                throw CaperUpdateError("更新包缺少适合这台电脑的应用程序。")
            }
            try command("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path])
            try Task.checkCancellation()
            return stage
        } catch {
            try? fm.removeItem(at: stage)
            throw error
        }
    }

    private static func command(_ executable: String, _ args: [String]) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: executable)
        task.arguments = args
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw CaperUpdateError("更新包无法解开，或未通过应用验证。") }
    }
}
