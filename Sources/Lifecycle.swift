import Foundation
import Darwin

private let ownerName = "watchdog-owner.json"
private let pauseName = "paused-processes.json"

func exactAlive(_ saved: Identity) -> Bool { Identity(saved.pid) == saved }

func setRelayOwner(_ dir: URL, pid: pid_t) throws {
    guard let identity = Identity(pid), healthyDirectory(dir) else { throw CocoaError(.fileWriteUnknown) }
    try JSONEncoder().encode(identity).write(to: dir.appendingPathComponent(ownerName), options: .atomic)
}

func markPaused(_ identities: [Identity], in dir: URL) throws {
    try JSONEncoder().encode(identities).write(to: dir.appendingPathComponent(pauseName), options: .atomic)
}

func markedSession() -> URL? {
    let root = localRoot()
    guard healthyDirectory(root),
          let value = try? String(contentsOf: root.appendingPathComponent("active"), encoding: .utf8),
          UUID(uuidString: value) != nil else { return nil }
    let dir = root.appendingPathComponent(value, isDirectory: true)
    return healthyDirectory(dir) ? dir : nil
}

func savedRelayOwner(_ dir: URL) -> Identity? {
    let f = dir.appendingPathComponent(ownerName)
    guard let a = try? f.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
          a.isRegularFile == true, a.isSymbolicLink != true, (a.fileSize ?? 99999) <= 8192,
          let bytes = try? Data(contentsOf: f) else { return nil }
    return try? JSONDecoder().decode(Identity.self, from: bytes)
}

func withSessionLock<T>(_ body: () throws -> T) throws -> T {
    let root = localRoot()
    guard healthyDirectory(root) else { throw CocoaError(.fileWriteNoPermission) }
    let path = root.appendingPathComponent("lifecycle.lock").path
    let fd = open(path, O_CREAT | O_RDWR | O_NOFOLLOW, mode_t(0o600))
    guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
    defer { close(fd) }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFREG,
          info.st_mode & 0o077 == 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
        throw NSError(domain: "WorkRelay oturum bilgisi şu anda kullanılıyor. Yeniden dene.", code: 1)
    }
    defer { flock(fd, LOCK_UN) }
    return try body()
}

func removeMatchingMarker(_ dir: URL) throws {
    let marker = localRoot().appendingPathComponent("active")
    guard (try? String(contentsOf: marker, encoding: .utf8)) == dir.lastPathComponent else { return }
    try FileManager.default.removeItem(at: marker)
}

func removeRelayDirectory(_ dir: URL) throws {
    guard dir.deletingLastPathComponent().standardizedFileURL.path == localRoot().standardizedFileURL.path,
          UUID(uuidString: dir.lastPathComponent) != nil, healthyDirectory(dir) else {
        throw CocoaError(.fileWriteNoPermission)
    }
    try FileManager.default.removeItem(at: dir)
}

// Only call while holding the lifecycle lock. A legacy marker without a recorded
// identity is treated conservatively as active and never removed automatically.
func recoverRelaySession() throws {
    guard let stale = markedSession(), let owner = savedRelayOwner(stale), !exactAlive(owner) else { return }
    let journal = stale.appendingPathComponent(pauseName)
    if FileManager.default.fileExists(atPath: journal.path) {
        let a = try journal.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard a.isRegularFile == true, a.isSymbolicLink != true, (a.fileSize ?? 9999999) <= 2_000_000 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let saved = try JSONDecoder().decode([Identity].self, from: Data(contentsOf: journal))
        for item in saved where exactAlive(item) {
            guard item.signal(SIGCONT) || !exactAlive(item) else {
                throw NSError(domain: "WorkRelay önceki oturumun uygulamalarını henüz sürdüremedi. Yeniden dene.", code: 2)
            }
        }
    }
    try removeMatchingMarker(stale)
    try removeRelayDirectory(stale)
}

func reapedSessionDirectory(_ dir: URL) {
    guard markedSession()?.path != dir.path else { return }
    try? removeRelayDirectory(dir)
}
