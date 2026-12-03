public enum RepositoryError: Error, Equatable, Sendable {
    case readOnly(String)
    case unsafePath(String)
}

public enum RepositoryAction: String, Sendable {
    case capture, edit, deletion, migration
    case `import`
}
