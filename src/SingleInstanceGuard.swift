import Darwin
import Foundation

/// Per-bundle-ID advisory file lock preventing duplicate MacKit instances
/// while allowing dev builds with distinct bundle identifiers to run alongside.
final class SingleInstanceGuard {
    enum Rejection: Equatable {
        case alreadyRunning
        case lockUnavailable(String)
    }

    enum Acquisition {
        case acquired(SingleInstanceGuard)
        case rejected(Rejection)
    }

    private let fd: Int32

    private init(fd: Int32) {
        self.fd = fd
    }

    deinit {
        if fd >= 0 {
            _ = flock(fd, LOCK_UN)
            close(fd)
        }
    }

    static var defaultLockPath: String {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/MacKit", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(lockFileName(for: Bundle.main.bundleIdentifier)).path
    }

    static func lockFileName(for bundleIdentifier: String?) -> String {
        let raw = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = (raw?.isEmpty == false ? raw! : "com.local.mackit")
        let sanitized = id.map { ch -> Character in
            (ch.isLetter || ch.isNumber || ch == "." || ch == "-") ? ch : "_"
        }
        return "\(String(sanitized)).lock"
    }

    static func acquire(lockPath: String = defaultLockPath) -> Acquisition {
        let fd = open(lockPath, O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR)
        guard fd >= 0 else {
            return .rejected(.lockUnavailable(String(cString: strerror(errno))))
        }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            let err = errno
            close(fd)
            if err == EWOULDBLOCK || err == EAGAIN {
                return .rejected(.alreadyRunning)
            }
            return .rejected(.lockUnavailable(String(cString: strerror(err))))
        }
        // Write current PID for diagnostics
        _ = ftruncate(fd, 0)
        _ = lseek(fd, 0, SEEK_SET)
        let pidStr = "\(getpid())\n"
        _ = pidStr.withCString { write(fd, $0, strlen($0)) }
        return .acquired(SingleInstanceGuard(fd: fd))
    }
}
