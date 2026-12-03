import Darwin
import Foundation

enum FileLock {
    static func withExistingSharedLock<T>(at url: URL, body: () throws -> T) throws -> T {
        let descriptor = url.path.withCString { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK) }
        if descriptor < 0, errno == ENOENT { return try body() }
        guard descriptor >= 0 else { throw InstallerError.lockFailed("cannot open library lock") }
        defer { Darwin.close(descriptor) }
        var information = stat()
        guard fstat(descriptor, &information) == 0, information.st_mode & S_IFMT == S_IFREG,
              flock(descriptor, LOCK_SH) == 0 else {
            throw InstallerError.lockFailed("cannot acquire library lock")
        }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
    }

    static func withExclusiveLock<T>(
        at url: URL,
        createParentDirectories: Bool = true,
        body: () throws -> T
    ) throws -> T {
        let fileManager = FileManager.default
        let lockURL = url.standardizedFileURL
        if createParentDirectories {
            do {
                try fileManager.createDirectory(
                    at: lockURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
            } catch {
                throw InstallerError.lockFailed(
                    "cannot create lock directory: \(error.localizedDescription)"
                )
            }
        }

        if try pathKind(at: lockURL) == .symbolicLink {
            throw InstallerError.lockFailed("lock file is a symbolic link: \(lockURL.path)")
        }

        let descriptor = lockURL.path.withCString {
            Darwin.open($0, O_CREAT | O_RDWR | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        }
        guard descriptor >= 0 else {
            throw InstallerError.lockFailed(
                "cannot open \(lockURL.path): \(String(cString: strerror(errno)))"
            )
        }
        defer { Darwin.close(descriptor) }

        guard flock(descriptor, LOCK_EX) == 0 else {
            throw InstallerError.lockFailed(
                "cannot acquire \(lockURL.path): \(String(cString: strerror(errno)))"
            )
        }
        defer { flock(descriptor, LOCK_UN) }
        return try body()
    }
}

enum FileSystemPathKind: Equatable {
    case missing
    case directory
    case regularFile
    case symbolicLink
    case other
}

func pathKind(at url: URL) throws -> FileSystemPathKind {
    var information = stat()
    let result = url.path.withCString { Darwin.lstat($0, &information) }
    if result != 0 {
        if errno == ENOENT || errno == ENOTDIR {
            return .missing
        }
        throw InstallerError.fileOperation(
            "cannot inspect \(url.path): \(String(cString: strerror(errno)))"
        )
    }

    switch information.st_mode & S_IFMT {
    case S_IFDIR:
        return .directory
    case S_IFREG:
        return .regularFile
    case S_IFLNK:
        return .symbolicLink
    default:
        return .other
    }
}
