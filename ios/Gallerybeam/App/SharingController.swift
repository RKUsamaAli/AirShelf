import Foundation
import Combine
import Photos
import UIKit
import UserNotifications
import GallerybeamCore
import GallerybeamServer

/// Starts and stops the server, and publishes what the Share screens show.
/// Which photos each person sees is decided by the connections in
/// `ConnectionStore`; changes there reach the running server immediately.
@MainActor
final class SharingController: ObservableObject {
    enum State: Equatable {
        case idle
        case starting
        case sharing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    /// The best local address (hotspot first, then Wi-Fi).
    @Published private(set) var network: LocalAddress?
    /// "gb.local" (or "gb-2.local"…) once announced on the network.
    @Published private(set) var hostname: String?
    /// The port actually in use (80 normally; 8080 if 80 was unavailable).
    @Published private(set) var port: Int = 80
    @Published private(set) var devices: [ConnectedDevice] = []
    @Published private(set) var photoAccess: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    /// Set when sharing stopped by itself (idle timeout), shown once.
    @Published var notice: String?
    @Published private(set) var startedAt: Date?

    let settings: AppSettings
    let store: ConnectionStore
    private var server: GallerybeamHTTPServer?
    private var service: GallerybeamService?
    private var library: PhotoLibrary?
    private var filter = ClientFilter(networks: [])
    private var thumbCache: DiskCache?
    private var tempCache: DiskCache?
    private var ticker: Timer?
    private var storeWatch: AnyCancellable?
    private let advertiser = HostnameAdvertiser()
    /// When the app last left the screen while sharing.
    private var backgroundedAt: Date?
    /// Extra running time iOS grants after leaving the app (about 30 s).
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    init(settings: AppSettings, store: ConnectionStore) {
        self.settings = settings
        self.store = store
        advertiser.onNameChange = { [weak self] name in self?.hostname = name }
        // Connections edited while sharing apply at once (turning one off
        // signs its devices out immediately).
        storeWatch = store.$connections.sink { [weak self] list in
            self?.service?.auth.setShares(list.map(\.grant))
        }
    }

    var isSharing: Bool { state == .sharing }

    /// The IP address for links and QR codes (always works, even where
    /// "gb.local" doesn't, e.g. Android).
    var ip: String { network?.ip ?? NetworkInterfaces.defaultHotspotIP }

    /// What to type in a browser: "gb.local", or the IP while the name isn't announced.
    var address: String { NetworkInterfaces.hostPort(hostname ?? ip, port) }

    /// The full link for a connection, with its token (for the QR code).
    func link(for c: Connection) -> String {
        NetworkInterfaces.shareURL(ip: ip, port: port, token: c.token)
    }

    func devices(for c: Connection) -> [ConnectedDevice] {
        devices.filter { $0.shareID == c.id }
    }

    // MARK: Photo access

    func refreshPhotoAccess() {
        photoAccess = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    func requestPhotoAccess() async {
        let status = await withCheckedContinuation { cont in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { cont.resume(returning: $0) }
        }
        photoAccess = status
    }

    // MARK: Start / stop

    func start() async {
        guard state != .starting && state != .sharing else { return }
        refreshPhotoAccess()
        if photoAccess == .notDetermined { await requestPhotoAccess() }
        guard photoAccess == .authorized || photoAccess == .limited else {
            state = .failed("Gallerybeam needs access to your photos. Allow it in Settings › Gallerybeam › Photos.")
            return
        }
        state = .starting
        notice = nil

        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let thumbs = DiskCache(directory: caches.appendingPathComponent("thumbnails"), capacity: 150 * 1024 * 1024)
        let temp = DiskCache(directory: caches.appendingPathComponent("temporary"), capacity: 500 * 1024 * 1024)
        let library = PhotoLibrary(
            deviceName: UIDevice.current.name,
            options: LibraryOptions(includeHidden: settings.includeHidden, autoConvert: settings.autoConvert,
                                    thumbnailQuality: settings.thumbnailQuality.jpegQuality),
            thumbCache: thumbs, tempCache: temp)
        let webRoot = Bundle.main.url(forResource: "WebClient", withExtension: nil)
        filter = ClientFilter(networks: NetworkInterfaces.localAddresses())
        let service = GallerybeamService(
            library: library, auth: AuthManager(shares: store.grants),
            staticFiles: webRoot.map { StaticFiles(root: $0) },
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
            idleTimeoutMinutes: settings.idleTimeoutMinutes, clientFilter: filter)

        // Listen on all interfaces; ClientFilter refuses anything that isn't
        // the hotspot or Wi-Fi subnet (so never mobile data). The standard web
        // port means nobody has to type a port; 8080 is the fallback.
        guard let (server, boundPort) = await Self.startServer(service: service, preferred: settings.port) else {
            library.invalidate()
            thumbs.clear()
            temp.clear()
            state = .failed("Couldn't start sharing on port \(settings.port). Try another port in Settings.")
            return
        }
        self.server = server
        self.service = service
        self.library = library
        self.thumbCache = thumbs
        self.tempCache = temp
        port = boundPort
        requestNotificationPermission()
        startedAt = Date()
        state = .sharing
        UIApplication.shared.isIdleTimerDisabled = true
        refreshNetwork()
        startTicker()
    }

    /// Tries the preferred port, then 8080, then 8081.
    private static func startServer(service: GallerybeamService, preferred: Int) async -> (GallerybeamHTTPServer, Int)? {
        var ports = [preferred]
        for p in [8080, 8081] where !ports.contains(p) { ports.append(p) }
        for p in ports {
            let server = GallerybeamHTTPServer(service: service, bindIP: "0.0.0.0", port: UInt16(p))
            if (try? await server.start()) != nil { return (server, p) }
        }
        return nil
    }

    func stop(reason: String? = nil) async {
        ticker?.invalidate()
        ticker = nil
        endBackgroundTask()
        advertiser.stop()
        let running = server
        server = nil
        await running?.stop()
        library?.invalidate()
        thumbCache?.clear()
        tempCache?.clear()
        library = nil
        service = nil
        thumbCache = nil
        tempCache = nil
        devices = []
        startedAt = nil
        state = .idle
        notice = reason
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func kick(_ device: ConnectedDevice) {
        service?.auth.kick(deviceID: device.id)
        devices = service?.auth.devices ?? []
    }

    // MARK: App lifecycle

    /// iOS suspends apps soon after they leave the screen, which pauses the
    /// server. On leaving, ask iOS for the extra time it allows (about 30 s),
    /// so a quick switch to another app doesn't interrupt viewers. If that
    /// runs out, tell the owner with a notification.
    ///
    /// While a video or slideshow plays over AirPlay, iOS keeps the app
    /// running anyway (the "Audio, AirPlay, and Picture in Picture" mode), so
    /// sharing keeps working and no notification is needed.
    func didEnterBackground() {
        guard isSharing else { return }
        backgroundedAt = Date()
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Keep sharing") { [weak self] in
            // iOS calls this on the main thread and needs the task ended before
            // it returns, so do the work right here rather than later.
            MainActor.assumeIsolated { self?.backgroundTimeRanOut() }
        }
    }

    private func backgroundTimeRanOut() {
        if !Playback.isPlaying { Self.notifyPaused() }
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    func didBecomeActive() async {
        refreshPhotoAccess()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Self.pausedNotification])
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.pausedNotification])
        endBackgroundTask()
        let away = backgroundedAt.map { Date().timeIntervalSince($0) } ?? 0
        backgroundedAt = nil
        // Back within the grace period: the server never stopped. After
        // longer, iOS may have suspended us and reclaimed the listening
        // socket, so reopen it (same links, PINs and signed-in devices).
        guard away > 25, let service, let old = server else { return }
        await old.stop()
        let fresh = GallerybeamHTTPServer(service: service, bindIP: "0.0.0.0", port: UInt16(port))
        do {
            try await fresh.start()
            server = fresh
            refreshNetwork()
        } catch {
            server = nil
            await stop(reason: "Sharing stopped while Gallerybeam was in the background. Tap Start to share again.")
        }
    }

    // MARK: Notifications

    private static let pausedNotification = "sharing-paused"

    /// Asked once, when sharing starts for the first time.
    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private static func notifyPaused() {
        let content = UNMutableNotificationContent()
        content.title = "Sharing paused"
        content.body = "Open Gallerybeam to keep sharing. Connected devices reconnect by themselves."
        content.sound = .default
        let request = UNNotificationRequest(identifier: pausedNotification, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    #if DEBUG
    /// Fills in a realistic state for screenshots (`-demoScreen`). Debug builds only.
    func loadDemo(sharing: Bool) {
        photoAccess = .authorized
        store.loadDemo()
        guard sharing else { return }
        state = .sharing
        startedAt = Date().addingTimeInterval(-18 * 60)
        network = LocalAddress(interface: "bridge100", ip: "172.20.10.1", kind: .hotspot, netmask: "255.255.255.240")
        hostname = "gb.local"
        port = 80
        let now = Date()
        devices = [
            ConnectedDevice(id: "a", name: "Mac · Safari", ip: "172.20.10.2", shareID: "everyone",
                            connectedAt: now.addingTimeInterval(-900), lastSeen: now, bytesSent: 412_000_000, requests: 318),
            ConnectedDevice(id: "b", name: "TV · Chrome", ip: "172.20.10.3", shareID: "everyone",
                            connectedAt: now.addingTimeInterval(-600), lastSeen: now.addingTimeInterval(-40),
                            bytesSent: 1_870_000_000, requests: 96),
            ConnectedDevice(id: "c", name: "Android phone · Chrome", ip: "172.20.10.4", shareID: "ali",
                            connectedAt: now.addingTimeInterval(-120), lastSeen: now.addingTimeInterval(-5),
                            bytesSent: 23_500_000, requests: 140),
        ]
    }
    #endif

    // MARK: Periodic work

    private func startTicker() {
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        guard let service, isSharing else { return }
        refreshNetwork()
        devices = service.auth.devices
        if service.isIdle {
            let minutes = service.idleTimeoutMinutes
            Task { await self.stop(reason: "Sharing stopped after \(minutes) minutes without activity.") }
        }
    }

    /// Picks the address for links (hotspot first, then Wi-Fi), updates which
    /// client subnets are allowed, and keeps "gb.local" pointing at them.
    private func refreshNetwork() {
        let addresses = NetworkInterfaces.localAddresses()
        filter.update(addresses)
        network = addresses.first { $0.kind == .hotspot } ?? addresses.first { $0.kind == .wifi }
        advertiser.update(addresses: addresses)
    }
}
