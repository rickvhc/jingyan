import Foundation

public enum JingyanKind: String, CaseIterable, Codable, Hashable, Sendable {
    case solution
    case convention
    case failure
    case workflow
    case template
}

public enum FailureReasonConfidence: String, CaseIterable, Codable, Hashable, Sendable {
    case confirmed
    case probable
    case unknown
}

public enum JingyanSourceKind: String, Codable, Hashable, Sendable {
    case global
    case project
}

public struct JingyanSource: Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: JingyanSourceKind
    public let name: String
    public let root: URL
    public let available: Bool
    public let repositoryID: String?
    public var writable: Bool { kind == .project || repositoryID == "local" }

    init(
        id: String,
        kind: JingyanSourceKind,
        name: String,
        root: URL,
        available: Bool,
        repositoryID: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.root = root
        self.available = available
        self.repositoryID = repositoryID
    }
}

public enum JingyanResourceType: String, Codable, Hashable, Sendable {
    case jingyan
    case skill
}

public struct JingyanDocument: Identifiable, Hashable, Sendable {
    public let id: String
    public let packageName: String
    public let resourceType: JingyanResourceType
    public let title: String
    public let kind: String
    public let failureReason: String?
    public let failureReasonConfidence: FailureReasonConfidence?
    public let source: JingyanSource
    public let packageURL: URL
    public let manifestURL: URL
    public let markdownBody: String
    public let fingerprint: String
    public let sortDate: Date

}

public struct JingyanLibrarySnapshot: Equatable, Sendable {
    public let sources: [JingyanSource]
    public let documents: [JingyanDocument]

    public init(sources: [JingyanSource], documents: [JingyanDocument]) {
        self.sources = sources
        self.documents = documents
    }
}

public struct JingyanImportConflict: Equatable, Sendable {
    public let packageName: String
    public let targetURL: URL
    public let existingFingerprint: String
    public let incomingFingerprint: String
}

public enum JingyanLibraryError: Error, Equatable, LocalizedError, Sendable {
    case invalidRegistry(String)
    case invalidSource(String)
    case invalidDocument(String)
    case changedOnDisk(String)
    case alreadyExists(String)
    case importConflicts([JingyanImportConflict])
    case fileOperation(String)

    public var errorDescription: String? {
        switch self {
        case .invalidRegistry(let message):
            return "Cannot read the project registry: \(message)"
        case .invalidSource(let message):
            return "Cannot use the Jingyan source: \(message)"
        case .invalidDocument(let message):
            return "Cannot use the Jingyan document: \(message)"
        case .changedOnDisk(let message):
            return "The Jingyan entry changed on disk: \(message)"
        case .alreadyExists(let message):
            return "A resource with the same package name already exists: \(message)"
        case .importConflicts(let conflicts):
            return "Import requires replacement confirmation: "
                + conflicts.map(\.packageName).joined(separator: ", ")
        case .fileOperation(let message):
            return "Jingyan library operation failed: \(message)"
        }
    }
}
