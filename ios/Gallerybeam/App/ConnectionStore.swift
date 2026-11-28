import Foundation
import Photos
import GallerybeamCore

/// One connection: who it's for, what it shares, and its own link and PIN.
/// Saved on the phone, so a friend's link and PIN keep working next time.
struct Connection: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    /// True: the whole library. False: only `assetIDs`.
    var everything: Bool
    /// PhotoKit local identifiers of the shared items.
    var assetIDs: [String]
    var token: String
    var pin: String
    var enabled: Bool
    var createdAt: Date

    var itemCount: Int { assetIDs.count }

    /// What the server needs to enforce this connection.
    var grant: ShareGrant {
        ShareGrant(id: id, name: name, token: token, pin: pin,
                   scope: everything ? .all : .items(Set(assetIDs.map(MediaID.encode))),
                   enabled: enabled)
    }

    var summary: String {
        if everything { return "All photos & videos" }
        return itemCount == 1 ? "1 item" : "\(itemCount) items"
    }
}

/// The saved connections. Changes are written to disk at once and pushed to
/// the running server, so turning a connection off takes effect immediately.
@MainActor
final class ConnectionStore: ObservableObject {
    @Published private(set) var connections: [Connection] = []

    private let fileURL: URL?

    /// `persist: false` keeps everything in memory (screenshots, previews).
    init(persist: Bool = true) {
        if persist {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Gallerybeam", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            fileURL = dir.appendingPathComponent("connections.json")
        } else {
            fileURL = nil
        }
        load()
        if connections.isEmpty {
            // First launch: one connection for the whole library, like before.
            connections = [makeConnection(name: "Everyone", everything: true, assetIDs: [])]
            save()
        }
    }

    // MARK: Changes

    @discardableResult
    func add(name: String, assetIDs: [String], everything: Bool = false) -> Connection {
        let c = makeConnection(name: name, everything: everything, assetIDs: assetIDs)
        connections.append(c)
        save()
        return c
    }

    func setEnabled(_ id: String, _ enabled: Bool) {
        modify(id) { $0.enabled = enabled }
    }

    func rename(_ id: String, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        modify(id) { $0.name = trimmed }
    }

    func setItems(_ id: String, _ assetIDs: [String]) {
        modify(id) { $0.assetIDs = assetIDs; $0.everything = false }
    }

    /// New link and PIN; anyone using the old ones is signed out.
    func resetLink(_ id: String) {
        let used = Set(connections.filter { $0.id != id }.map(\.pin))
        modify(id) {
            $0.token = RandomToken.hex()
            $0.pin = AuthManager.uniquePIN(avoiding: used)
        }
    }

    func delete(_ id: String) {
        connections.removeAll { $0.id == id }
        save()
    }

    func connection(_ id: String) -> Connection? {
        connections.first { $0.id == id }
    }

    var grants: [ShareGrant] { connections.map(\.grant) }

    // MARK: Private

    private func modify(_ id: String, _ change: (inout Connection) -> Void) {
        guard let i = connections.firstIndex(where: { $0.id == id }) else { return }
        change(&connections[i])
        save()
    }

    private func makeConnection(name: String, everything: Bool, assetIDs: [String]) -> Connection {
        Connection(id: UUID().uuidString, name: name, everything: everything, assetIDs: assetIDs,
                   token: RandomToken.hex(), pin: AuthManager.uniquePIN(avoiding: Set(connections.map(\.pin))),
                   enabled: true, createdAt: Date())
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let list = try? JSONDecoder().decode([Connection].self, from: data) else { return }
        connections = list
    }

    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(connections) else { return }
        // Links and PINs are secrets: keep the file out of iCloud backups' plain view.
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtection])
    }

    #if DEBUG
    /// Realistic connections for screenshots, using items from the library.
    func loadDemo() {
        let fetch = PHAsset.fetchAssets(with: nil)
        var ids: [String] = []
        fetch.enumerateObjects { a, _, _ in ids.append(a.localIdentifier) }
        connections = [
            Connection(id: "everyone", name: "Everyone", everything: true, assetIDs: [], token: RandomToken.hex(),
                       pin: "4821", enabled: true, createdAt: Date()),
            Connection(id: "ali", name: "Ali", everything: false, assetIDs: Array(ids.prefix(5)), token: RandomToken.hex(),
                       pin: "7305", enabled: true, createdAt: Date()),
            Connection(id: "sara", name: "Sara", everything: false, assetIDs: Array(ids.suffix(3)), token: RandomToken.hex(),
                       pin: "1962", enabled: false, createdAt: Date()),
        ]
    }
    #endif
}
