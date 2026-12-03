import Foundation

public struct PersonalLibrarySnapshot: Decodable, Equatable, Sendable {
    public struct Policies: Decodable, Equatable, Sendable {
        public let checkOnStartup: Bool
        public let autoUpdate: Bool
        public let autoPush: Bool
    }

    public struct Remote: Decodable, Equatable, Sendable {
        public let fetchUrls: [String]
        public let pushUrls: [String]
        public let fingerprint: String?
        public let approved: Bool
    }

    public struct Status: Decodable, Equatable, Sendable {
        public let branch: String?
        public let head: String?
        public let dirty: Bool
        public let ahead: Int
        public let behind: Int
        public let pendingCommits: [String]
        public let remoteHead: String?
        public let token: String?
    }

    public let setupNeeded: Bool
    public let gitAvailable: Bool
    public let checkout: String
    public let legacyAvailable: Bool
    public let policies: Policies
    public let remote: Remote
    public let status: Status
}

public struct PersonalLibraryStartup: Decodable, Sendable {
    public enum Outcome: String, Decodable, Sendable {
        case skipped, updated
        case upToDate = "up_to_date"
        case updateAvailable = "update_available"
        case updateBlocked = "update_blocked"
    }

    public let outcome: Outcome
    public let snapshot: PersonalLibrarySnapshot
}

public struct PersonalLibraryReceipt: Decodable, Sendable {
    public let committed: Bool?
    public let pushed: Bool
    public let snapshot: PersonalLibrarySnapshot?
    public let warning: String?
    public let backup: String?
}

public struct PersonalLibraryPushPreview: Decodable, Sendable {
    public let fetchUrls: [String]
    public let pushUrls: [String]
    public let branch: String
    public let head: String
    public let remoteHead: String?
    public let pendingCommits: [String]
    public let token: String
}

public struct PersonalLibraryMigration: Decodable, Sendable {
    public struct Package: Decodable, Identifiable, Sendable {
        public var id: String { name }
        public let name: String
        public let type: String
        public let hash: String
        public let conflict: Bool
    }
    public let packages: [Package]
}

public struct PersonalLibraryBrowse: Decodable, Sendable {
    public let url: String
    public let revision: String
    public let packages: [PersonalLibraryEntry]
}

public struct PersonalLibraryEntry: Decodable, Identifiable, Sendable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let type: String
    public let title: String
    public let summary: String
    public let license: String
    public let author: String
    public let revision: String
    public let destinationHash: String?
    public let manifest: String
    public let text: String?
}

public enum PersonalLibraryArgument: Encodable, Sendable {
    case string(String), bool(Bool), strings([String]), map([String: String]), null

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .string(let text): try value.encode(text)
        case .bool(let flag): try value.encode(flag)
        case .strings(let names): try value.encode(names)
        case .map(let entries): try value.encode(entries)
        case .null: try value.encodeNil()
        }
    }
}

public struct PersonalLibraryFailure: Decodable, Error, Equatable, Sendable {
    public let code: String

    public init(_ code: String) { self.code = code }
}
