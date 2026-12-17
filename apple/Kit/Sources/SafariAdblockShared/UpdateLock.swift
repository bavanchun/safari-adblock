import Darwin
import Foundation

public enum UpdateLockError: Error, Equatable, CustomStringConvertible {
    /// Another process (or another update in this one) holds the lock.
    case busy
    case unavailable(String)

    public var description: String {
        switch self {
        case .busy: return "another update is already running"
        case .unavailable(let reason): return "cannot take the update lock: \(reason)"
        }
    }
}

/// Exclusive `flock` on `work/update.lock` in the group container. Whoever rewrites `base/` or
/// `active/` (the updater now, the allowlist assembler later) holds it for the whole write, so
/// two processes never interleave. Acquiring does not wait: a second taker gets `.busy` at once.
/// The kernel drops the lock when the process dies, so a crash never leaves it stuck.
public final class UpdateLock {
    private var descriptor: Int32

    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    public static func acquire(in group: AppGroup) throws -> UpdateLock {
        do {
            try FileManager.default.createDirectory(at: group.workDirectory, withIntermediateDirectories: true)
        } catch {
            throw UpdateLockError.unavailable(error.localizedDescription)
        }
        let path = group.workDirectory.appendingPathComponent("update.lock").path
        let fd = open(path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard fd >= 0 else { throw UpdateLockError.unavailable(String(cString: strerror(errno))) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let code = errno
            close(fd)
            throw code == EWOULDBLOCK ? UpdateLockError.busy : .unavailable(String(cString: strerror(code)))
        }
        return UpdateLock(descriptor: fd)
    }

    public func release() {
        guard descriptor >= 0 else { return }
        flock(descriptor, LOCK_UN)
        close(descriptor)
        descriptor = -1
    }

    deinit { release() }
}
