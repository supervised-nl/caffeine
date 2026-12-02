// Updater: checks GitHub Releases for a newer Caffeine, then downloads,
// verifies (Ed25519) and installs it in place of the running app.
//
// A release must carry two assets (release.sh makes them):
//   Caffeine-<version>.zip       the zipped Caffeine.app
//   Caffeine-<version>.zip.sig   base64 Ed25519 signature of that zip
// Only zips signed with the private key that belongs to `publicKey` are installed.

import CryptoKit
import Foundation

struct Release {
    let version: String
    let zipURL: URL
    let signatureURL: URL
    let pageURL: URL
}

enum UpdateError: LocalizedError {
    case badResponse
    case badSignature
    case badPackage(String)
    case notWritable(String)

    var errorDescription: String? {
        switch self {
        case .badResponse: return "GitHub gaf een onverwacht antwoord."
        case .badSignature: return "De handtekening van de download klopt niet; de update is niet geïnstalleerd."
        case .badPackage(let why): return "De download is geen geldige Caffeine: \(why)."
        case .notWritable(let path): return "Caffeine kan zichzelf niet bijwerken in \(path). Sleep de app eerst naar Programma's."
        }
    }
}

final class Updater {
    static let repository = "supervised-nl/caffeine"
    static let publicKey = "P8YuYmxLcafLFXe8oSxhyJrXv3r9LTFAIyEGC+WTgH0="

    let currentVersion: String
    let bundleIdentifier: String
    private let session: URLSession

    init(currentVersion: String, bundleIdentifier: String) {
        self.currentVersion = currentVersion
        self.bundleIdentifier = bundleIdentifier
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 30
        config.httpAdditionalHeaders = ["User-Agent": "Caffeine-updater"]
        session = URLSession(configuration: config)
    }

    /// "2.10" > "2.9", "2.1" == "2.1.0".
    static func isVersion(_ a: String, newerThan b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: - Check

    /// The latest release if it is newer than this app (and has update assets), else nil.
    func newerRelease() async throws -> Release? {
        struct Payload: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL }
            let tag_name: String
            let html_url: URL
            let assets: [Asset]
        }
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let payload = try? JSONDecoder().decode(Payload.self, from: data)
        else { throw UpdateError.badResponse }

        let version = payload.tag_name.hasPrefix("v") ? String(payload.tag_name.dropFirst()) : payload.tag_name
        guard Self.isVersion(version, newerThan: currentVersion) else { return nil }

        let zipName = "Caffeine-\(version).zip"
        guard let zip = payload.assets.first(where: { $0.name == zipName }),
              let sig = payload.assets.first(where: { $0.name == zipName + ".sig" })
        else { return nil } // a release without update assets is ignored
        return Release(version: version, zipURL: zip.browser_download_url,
                       signatureURL: sig.browser_download_url, pageURL: payload.html_url)
    }

    // MARK: - Install

    /// Downloads, verifies and swaps in the new app at `appURL`. Relaunching is up to the caller.
    func install(_ release: Release, replacing appURL: URL) async throws {
        let fm = FileManager.default
        let parent = appURL.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path) else { throw UpdateError.notWritable(parent.path) }

        // 1. Download zip + signature, verify before touching anything on disk.
        let zipData = try await download(release.zipURL)
        let sigText = String(decoding: try await download(release.signatureURL), as: UTF8.self)
        guard let signature = Data(base64Encoded: sigText.trimmingCharacters(in: .whitespacesAndNewlines)),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: Self.publicKey)!),
              key.isValidSignature(signature, for: zipData)
        else { throw UpdateError.badSignature }

        // 2. Unpack next to the app (same volume, so the swap is atomic).
        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                              appropriateFor: appURL, create: true)
        defer { try? fm.removeItem(at: work) }
        let zipFile = work.appendingPathComponent("update.zip")
        try zipData.write(to: zipFile)
        let unpacked = work.appendingPathComponent("unpacked")
        try run("/usr/bin/ditto", "-x", "-k", zipFile.path, unpacked.path)

        // 3. Sanity-check the bundle: right app, right version (binds the signature to the version).
        let newApp = unpacked.appendingPathComponent("Caffeine.app")
        guard let info = Bundle(url: newApp)?.infoDictionary else { throw UpdateError.badPackage("geen Caffeine.app") }
        guard info["CFBundleIdentifier"] as? String == bundleIdentifier else { throw UpdateError.badPackage("andere app") }
        guard info["CFBundleShortVersionString"] as? String == release.version else {
            throw UpdateError.badPackage("versie komt niet overeen")
        }
        try? run("/usr/bin/xattr", "-dr", "com.apple.quarantine", newApp.path)

        // 4. Swap it in. The running process keeps its already-loaded code.
        _ = try fm.replaceItemAt(appURL, withItemAt: newApp)
    }

    private func download(_ url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.badResponse }
        return data
    }

    private func run(_ tool: String, _ args: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.badPackage("uitpakken mislukt") }
    }
}
