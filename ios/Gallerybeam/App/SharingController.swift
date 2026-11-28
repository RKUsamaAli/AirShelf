import Foundation
import Photos
import UIKit
import GallerybeamCore
import GallerybeamServer

/// Starts and stops sharing, and publishes what the Home screen shows.
@MainActor
final class SharingController: ObservableObject {
    enum State: Equatable {
        case idle
        case starting
        case sharing
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var link: String?
    @Published private(set) var pin: String?
    /// What the link points at: hotspot, Wi-Fi, or a guess when neither is up yet.
    @Published private(set) var network: LocalAddress?
    @Published private(set) var devices: [ConnectedDevice] = []
    @Published private(set) var photoAccess: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    /// Set when sharing stopped by itself (idle timeout), shown once on Home.
    @Published var notice: String?
    @Published private(set) var startedAt: Date?

    let settings: AppSettings
    private var server: GallerybeamHTTPServer?
    private var service: GallerybeamService?
    private var library: PhotoLibrary?
    private var filter = ClientFilter(networks: [])
    private var thumbCache: DiskCache?
    private var tempCache: DiskCache?
    private var ticker: Timer?
    /// True while the app is in the background with sharing on (iOS suspends us).
    private var suspended = false

    init(settings: AppSettings) {
        self.settings = settings
    }

    var isSharing: Bool { state == .sharing }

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
            library: library, auth: AuthManager(), staticFiles: webRoot.map { StaticFiles(root: $0) },
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0",
            idleTimeoutMinutes: settings.idleTimeoutMinutes, clientFilter: filter)
        // Listen on all interfaces; ClientFilter refuses anything that isn't
        // the hotspot or Wi-Fi subnet (so never mobile data). Binding to the
        // hotspot IP directly fails when no device has joined it yet.
        let server = GallerybeamHTTPServer(service: service, bindIP: "0.0.0.0", port: UInt16(settings.port))
        do {
            try await server.start()
        } catch {
            library.invalidate()
            thumbs.clear()
            temp.clear()
            state = .failed("Couldn't start sharing on port \(settings.port). Try another port in Settings. (\(error.localizedDescription))")
            return
        }
        self.server = server
        self.service = service
        self.library = library
        self.thumbCache = thumbs
        self.tempCache = temp
        pin = service.auth.pin
        startedAt = Date()
        state = .sharing
        UIApplication.shared.isIdleTimerDisabled = true
        refreshNetwork()
        startTicker()
    }

    func stop(reason: String? = nil) async {
        ticker?.invalidate()
        ticker = nil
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
        link = nil
        pin = nil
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

    /// iOS suspends the app in the background, which freezes the server.
    /// When we come back, re-open the listening socket (same link, PIN and
    /// signed-in devices) because the old one may have been reclaimed.
    func didEnterBackground() {
        if isSharing { suspended = true }
    }

    func didBecomeActive() async {
        refreshPhotoAccess()
        guard suspended, let service, let old = server else { return }
        suspended = false
        await old.stop()
        let fresh = GallerybeamHTTPServer(service: service, bindIP: "0.0.0.0", port: UInt16(settings.port))
        do {
            try await fresh.start()
            server = fresh
            refreshNetwork()
        } catch {
            server = nil
            await stop(reason: "Sharing stopped while Gallerybeam was in the background. Tap Start to share again.")
        }
    }

    #if DEBUG
    /// Fills in a realistic sharing state for screenshots (`-demoScreen`). Debug builds only.
    func loadDemo(sharing: Bool) {
        photoAccess = .authorized
        guard sharing else { return }
        state = .sharing
        startedAt = Date().addingTimeInterval(-18 * 60)
        network = LocalAddress(interface: "bridge100", ip: "172.20.10.1", kind: .hotspot, netmask: "255.255.255.240")
        link = "http://172.20.10.1:8080/?t=6f1c2a9e44d07b3185c2e90af3d5b7c1"
        pin = "4821"
        let now = Date()
        devices = [
            ConnectedDevice(id: "a", name: "Mac · Safari", ip: "172.20.10.2", connectedAt: now.addingTimeInterval(-900),
                            lastSeen: now, bytesSent: 412_000_000, requests: 318),
            ConnectedDevice(id: "b", name: "TV · Chrome", ip: "172.20.10.3", connectedAt: now.addingTimeInterval(-600),
                            lastSeen: now.addingTimeInterval(-40), bytesSent: 1_870_000_000, requests: 96),
            ConnectedDevice(id: "c", name: "Android phone · Chrome", ip: "172.20.10.4", connectedAt: now.addingTimeInterval(-120),
                            lastSeen: now.addingTimeInterval(-5), bytesSent: 23_500_000, requests: 140),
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

    /// Picks the address for the link (hotspot first, then Wi-Fi) and
    /// updates which client subnets are allowed.
    private func refreshNetwork() {
        let addresses = NetworkInterfaces.localAddresses()
        filter.update(addresses)
        let best = addresses.first { $0.kind == .hotspot } ?? addresses.first { $0.kind == .wifi }
        network = best
        let ip = best?.ip ?? NetworkInterfaces.defaultHotspotIP
        if let token = service?.auth.token {
            link = NetworkInterfaces.shareURL(ip: ip, port: settings.port, token: token)
        }
    }
}
