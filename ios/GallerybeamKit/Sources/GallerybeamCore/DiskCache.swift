import Foundation

/// A size-capped file cache with least-recently-used eviction.
///
/// Used for thumbnails and for the temporary copies the spec allows
/// (iCloud-only originals, H.264 conversions). Everything is deleted by
/// `clear()` when sharing stops.
public final class DiskCache: @unchecked Sendable {
    public let directory: URL
    public let capacity: Int64

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private var tick: UInt64 = 0
    private var pinned: [String: Int] = [:]

    private struct Entry {
        var size: Int64
        var lastUse: UInt64
    }

    public init(directory: URL, capacity: Int64) {
        self.directory = directory
        self.capacity = capacity
        // Start empty: leftovers from an earlier run (or a crash) are not tracked.
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public var totalSize: Int64 {
        lock.lock(); defer { lock.unlock() }
        return entries.values.reduce(0) { $0 + $1.size }
    }

    /// File location for `key`. Keys are hashed into safe file names.
    public func url(for key: String) -> URL {
        directory.appendingPathComponent(Self.fileName(for: key))
    }

    /// Path of the cached file if present, marking it as recently used.
    public func lookup(_ key: String) -> URL? {
        lock.lock(); defer { lock.unlock() }
        let name = Self.fileName(for: key)
        guard entries[name] != nil else { return nil }
        tick += 1
        entries[name]?.lastUse = tick
        return directory.appendingPathComponent(name)
    }

    public func data(for key: String) -> Data? {
        guard let url = lookup(key) else { return nil }
        return try? Data(contentsOf: url)
    }

    /// Stores bytes under `key`, then evicts old entries to fit the cap.
    @discardableResult
    public func store(_ data: Data, for key: String) -> URL? {
        let url = url(for: key)
        do { try data.write(to: url, options: .atomic) } catch { return nil }
        register(key: key)
        return url
    }

    /// Records a file that was written directly at `url(for: key)` (e.g. by
    /// AVAssetExportSession), then evicts old entries to fit the cap.
    public func register(key: String) {
        let name = Self.fileName(for: key)
        let path = directory.appendingPathComponent(name).path
        let size = ((try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? NSNumber)?.int64Value ?? 0
        lock.lock()
        tick += 1
        entries[name] = Entry(size: size, lastUse: tick)
        let victims = evictionCandidatesLocked()
        lock.unlock()
        for v in victims { try? FileManager.default.removeItem(at: directory.appendingPathComponent(v)) }
    }

    /// Keeps `key` from being evicted while it is being streamed.
    public func pin(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        pinned[Self.fileName(for: key), default: 0] += 1
    }

    public func unpin(_ key: String) {
        lock.lock(); defer { lock.unlock() }
        let name = Self.fileName(for: key)
        let n = (pinned[name] ?? 1) - 1
        pinned[name] = n > 0 ? n : nil
    }

    public func remove(_ key: String) {
        let name = Self.fileName(for: key)
        lock.lock()
        entries[name] = nil
        lock.unlock()
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
    }

    /// Deletes every cached file.
    public func clear() {
        lock.lock()
        entries.removeAll()
        pinned.removeAll()
        lock.unlock()
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func evictionCandidatesLocked() -> [String] {
        var total = entries.values.reduce(0) { $0 + $1.size }
        guard total > capacity else { return [] }
        var victims: [String] = []
        for (name, e) in entries.sorted(by: { $0.value.lastUse < $1.value.lastUse }) {
            if total <= capacity { break }
            if pinned[name] != nil { continue }
            // Never evict the newest entry just to make room for itself.
            if e.lastUse == tick { continue }
            victims.append(name)
            total -= e.size
        }
        for v in victims { entries[v] = nil }
        return victims
    }

    static func fileName(for key: String) -> String {
        // FNV-1a 64-bit, twice with different seeds for a 128-bit name.
        func fnv(_ seed: UInt64) -> UInt64 {
            var h: UInt64 = seed
            for b in key.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
            return h
        }
        let ext = key.split(separator: ".").last.map { String($0) } ?? ""
        let safeExt = (ext.count <= 5 && ext.allSatisfy { $0.isLetter || $0.isNumber } && key.contains(".")) ? "." + ext : ""
        return String(format: "%016llx%016llx", fnv(0xcbf29ce484222325), fnv(0x84222325cbf29ce4)) + safeExt
    }
}
