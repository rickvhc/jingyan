import Foundation

public struct ReleaseVersion: Comparable, Equatable, Sendable, CustomStringConvertible {
    private let components: [Int]
    public let description: String

    public init?(_ value: String) {
        let value = value.hasPrefix("v") ? String(value.dropFirst()) : value
        let versionParts = value.split(separator: "+", omittingEmptySubsequences: false)
        guard versionParts.count <= 2 else { return nil }
        if versionParts.count == 2 {
            let identifiers = versionParts[1].split(separator: ".", omittingEmptySubsequences: false)
            guard identifiers.allSatisfy({ !$0.isEmpty && $0.allSatisfy {
                $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-")
            } }) else { return nil }
        }
        let parts = versionParts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ part in
            !part.isEmpty && part.allSatisfy { $0 >= "0" && $0 <= "9" }
                && (part.count == 1 || part.first != "0") && Int(part) != nil
        }) else { return nil }
        components = parts.compactMap { Int($0) }
        description = value
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.components == rhs.components }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.components.lexicographicallyPrecedes(rhs.components)
    }
}

public enum ReleaseUpdateError: Error, Equatable, Sendable {
    case invalidRelease
    case missingAsset
    case unsafeURL
    case httpStatus(Int)
    case network
    case sizeMismatch
    case digestMismatch
    case fileOperation
}

public struct ReleaseAsset: Equatable, Sendable {
    public let name: String
    public let url: URL
    public let size: Int64
    public let digest: String?
}

public struct ReleaseUpdate: Equatable, Sendable {
    public let version: ReleaseVersion
    public let notes: String
    public let asset: ReleaseAsset

    public static func available(data: Data, currentVersion: String) throws -> Self? {
        guard let current = ReleaseVersion(currentVersion),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              !payload.draft, !payload.prerelease, let version = ReleaseVersion(payload.tag_name)
        else { throw ReleaseUpdateError.invalidRelease }
        guard version > current else { return nil }
        let name = "Jingyan-\(version)-macOS-universal.dmg"
        guard let selected = payload.assets.first(where: { $0.name == name && $0.state == "uploaded" }),
              selected.size > 0 else { throw ReleaseUpdateError.missingAsset }
        guard let url = URL(string: selected.browser_download_url), ReleaseURLPolicy.asset(url),
              url.lastPathComponent == name,
              url.path == "/rickvhc/jingyan/releases/download/\(payload.tag_name)/\(name)"
        else { throw ReleaseUpdateError.unsafeURL }
        if let digest = selected.digest {
            guard digest.hasPrefix("sha256:"), digest.count == 71,
                  digest.dropFirst(7).allSatisfy({ $0.isHexDigit && $0.isASCII })
            else { throw ReleaseUpdateError.invalidRelease }
        }
        return Self(version: version, notes: payload.body ?? "",
                    asset: ReleaseAsset(name: name, url: url, size: selected.size, digest: selected.digest))
    }

    private struct Payload: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let body: String?
        let assets: [AssetPayload]
    }
    private struct AssetPayload: Decodable {
        let name: String
        let state: String
        let size: Int64
        let digest: String?
        let browser_download_url: String
    }
}

public enum ReleaseURLPolicy {
    private static func secure(_ url: URL) -> Bool {
        url.scheme == "https" && url.user == nil && url.password == nil && url.fragment == nil
            && (url.port == nil || url.port == 443)
    }

    public static func asset(_ url: URL) -> Bool {
        secure(url) && url.host == "github.com" && url.query == nil
            && url.path.hasPrefix("/rickvhc/jingyan/releases/download/")
            && !url.pathComponents.contains("..")
    }

    public static func redirect(_ url: URL) -> Bool {
        secure(url) && (asset(url) || url.host == "release-assets.githubusercontent.com")
    }

    static func api(_ url: URL) -> Bool {
        secure(url) && url.host == "api.github.com" && url.query == nil
            && url.path == "/repos/rickvhc/jingyan/releases/latest"
    }
}
