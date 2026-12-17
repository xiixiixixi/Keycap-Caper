import CryptoKit
import Foundation

// Compile with AppUpdaterRelease.swift and UpdateDownload.swift. No requests
// leave this process. The test signs fixtures with a fresh, in-memory key.
@main
struct UpdateManifestTests {
    private static let id = "org.example.manifest-tests"
    private static let official = CaperUpdateFiles.official
    private static let api = URL(string: "https://api.github.com/repos/xiixiixixi/Keycap-Caper/releases/")!
    private static let listing = Data(#"{"assets":[{"name":"latest.json","id":47}]}"#.utf8)
    private static let gateway = Data("<html>Please sign in</html>".utf8)
    private enum Route { case primary, listing, asset, direct, custom }
    private enum Response { case bytes(Data), offline, cancel }

    private static func signed(by key: Curve25519.Signing.PrivateKey) throws -> Data {
        let payload = try JSONSerialization.data(withJSONObject: [
            "schema": 1, "bundleID": id, "build": 50, "version": "5.0.0",
            "arch": "universal", "minimumSystemVersion": "13.0", "archive": "a.zip",
            "sha256": String(repeating: "a", count: 64), "notes": "Test"
        ])
        return try JSONEncoder().encode(["payload": payload, "signature": key.signature(for: payload)])
    }

    private static func run(_ name: String, key: Data, channel: URL = official,
                            steps: [(Route, Response)], succeeds: Bool) async {
        var index = 0
        do {
            let release = try await CaperUpdateFiles.checkManifest(channel: channel, key: key, bundleID: id) { url, limit in
                precondition(index < steps.count, "\(name): unexpected extra request")
                let (route, response) = steps[index]
                index += 1
                precondition(limit == (route == .listing ? 512 : 256) * 1024)
                switch route {
                case .primary:
                    precondition(url.absoluteString.hasPrefix(official.absoluteString + "?check="))
                case .listing: precondition(url == api.appendingPathComponent("latest"))
                case .asset: precondition(url == api.appendingPathComponent("assets/47"))
                case .direct: precondition(url == official)
                case .custom: precondition(url == channel && url != official)
                }
                switch response {
                case .bytes(let data): return data
                case .offline: throw URLError(.networkConnectionLost)
                case .cancel:
                    withUnsafeCurrentTask { $0?.cancel() }
                    throw URLError(.cancelled)
                }
            }
            precondition(succeeds && release.build == 50 && release.bundleID == id, name)
        } catch {
            precondition(!succeeds, "\(name): \(error)")
            if Task.isCancelled { precondition(error is CancellationError) }
        }
        precondition(index == steps.count, "\(name): missing requests")
        print("PASS", name)
    }

    static func main() async throws {
        let signer = Curve25519.Signing.PrivateKey()
        let key = signer.publicKey.rawRepresentation
        let valid = Response.bytes(try signed(by: signer))
        let untrusted = Response.bytes(try signed(by: .init()))
        let lookup: (Route, Response) = (.listing, .bytes(listing))
        await run("one request on success", key: key, steps: [(.primary, valid)], succeeds: true)
        await run("recover from a 200 HTML gateway", key: key,
                  steps: [(.primary, .bytes(gateway)), lookup, (.asset, valid)], succeeds: true)
        await run("try both alternatives after rejected signatures", key: key,
                  steps: [(.primary, untrusted), lookup, (.asset, untrusted), (.direct, valid)], succeeds: true)
        await run("no trusted response", key: key,
                  steps: [(.primary, .offline), lookup, (.asset, untrusted), (.direct, untrusted)], succeeds: false)
        await run("unreadable release listing", key: key,
                  steps: [(.primary, .offline), (.listing, .bytes(gateway)), (.direct, valid)], succeeds: true)
        await run("custom URL unchanged and isolated", key: key, channel: URL(string: "https://example.invalid/update?source=test")!,
                  steps: [(.custom, untrusted)], succeeds: false)
        await run("local file isolated", key: key, channel: URL(fileURLWithPath: "/fixture/update.json"),
                  steps: [(.custom, .bytes(gateway))], succeeds: false)
        await Task {
            await run("cancel before fallback", key: key, steps: [(.primary, .cancel)], succeeds: false)
        }.value
        await Task {
            await run("cancel during listing", key: key,
                      steps: [(.primary, .offline), (.listing, .cancel)], succeeds: false)
        }.value
    }
}
