import SwiftUI
import Photos
import AVKit

/// Full-screen viewer for the Library tab, with AirPlay.
///
/// - Photos: swipe between them, pinch or double-tap to zoom. With a TV
///   connected by Screen Mirroring or a cable, the photo shows full screen
///   on the TV.
/// - Videos: the system player, with its AirPlay button. Over AirPlay the
///   video keeps playing on the TV when the phone is locked.
struct MediaViewer: View {
    let fetch: PHFetchResult<PHAsset>
    @State var index: Int
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var display = ExternalDisplay.shared

    var body: some View {
        let asset = fetch.object(at: index)
        ZStack {
            Color.black.ignoresSafeArea()
            Group {
                if asset.mediaType == .video {
                    VideoPage(asset: asset)
                } else {
                    PhotoPage(asset: asset, onSwipe: go, onDismiss: { dismiss() })
                }
            }
            .id(asset.localIdentifier)
        }
        .overlay(alignment: .top) { topBar }
        .overlay(alignment: .bottom) { bottomBar(asset) }
        .statusBarHidden()
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            CircleButton(symbol: "xmark", label: "Close") { dismiss() }
            Spacer()
            Text("\(index + 1) of \(fetch.count)")
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundColor(.white)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(.ultraThinMaterial, in: Capsule())
            Spacer()
            AirPlayButton()
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())
                .accessibilityLabel("AirPlay")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    @ViewBuilder private func bottomBar(_ asset: PHAsset) -> some View {
        VStack(spacing: 10) {
            if display.isConnected && asset.mediaType == .image {
                Label("Showing on your TV", systemImage: "tv")
                    .font(.footnote.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Color("BrandViolet"), in: Capsule())
            }
            if asset.mediaType == .image {
                HStack {
                    CircleButton(symbol: "chevron.left", label: "Previous") { go(-1) }
                        .opacity(index > 0 ? 1 : 0.3).disabled(index == 0)
                    Spacer()
                    CircleButton(symbol: "chevron.right", label: "Next") { go(1) }
                        .opacity(index < fetch.count - 1 ? 1 : 0.3).disabled(index >= fetch.count - 1)
                }
                .padding(.horizontal, 16)
            } else {
                HStack(spacing: 12) {
                    CircleButton(symbol: "chevron.left", label: "Previous") { go(-1) }
                        .opacity(index > 0 ? 1 : 0.3).disabled(index == 0)
                    Text("Tap  \(Image(systemName: "airplayvideo"))  to play on a TV")
                        .font(.footnote)
                        .foregroundColor(.white.opacity(0.8))
                        .frame(maxWidth: .infinity)
                    CircleButton(symbol: "chevron.right", label: "Next") { go(1) }
                        .opacity(index < fetch.count - 1 ? 1 : 0.3).disabled(index >= fetch.count - 1)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 64) // clear of the player's own controls
            }
        }
        .padding(.bottom, 8)
    }

    private func go(_ dir: Int) {
        let next = index + dir
        guard next >= 0, next < fetch.count else { return }
        index = next
    }
}

// MARK: Photo

private struct PhotoPage: View {
    let asset: PHAsset
    let onSwipe: (Int) -> Void
    let onDismiss: () -> Void

    @State private var image: UIImage?
    @State private var failed = false
    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var drag: CGSize = .zero

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(scale)
                        .offset(x: offset.width + (scale == 1 ? drag.width : 0),
                                y: offset.height + (scale == 1 ? max(0, drag.height) : 0))
                } else if failed {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.icloud").font(.largeTitle)
                        Text("Couldn't load this photo.").font(.subheadline)
                    }
                    .foregroundColor(.white.opacity(0.8))
                } else {
                    ProgressView().tint(.white)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(dragGesture(geo.size))
            .simultaneousGesture(magnify)
            .onTapGesture(count: 2) {
                withAnimation(.easeOut(duration: 0.2)) {
                    if scale > 1 { reset() } else { scale = 2.5; lastScale = 2.5 }
                }
            }
            .task { await load(geo.size) }
        }
        .ignoresSafeArea()
        .accessibilityLabel("Photo")
        .accessibilityAction(named: "Next") { onSwipe(1) }
        .accessibilityAction(named: "Previous") { onSwipe(-1) }
    }

    private var magnify: some Gesture {
        MagnificationGesture()
            .onChanged { v in scale = min(5, max(1, lastScale * v)) }
            .onEnded { _ in
                lastScale = scale
                if scale <= 1.01 { withAnimation(.easeOut(duration: 0.2)) { reset() } }
            }
    }

    private func dragGesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in
                if scale > 1 {
                    offset = CGSize(width: lastOffset.width + v.translation.width,
                                    height: lastOffset.height + v.translation.height)
                } else {
                    drag = v.translation
                }
            }
            .onEnded { v in
                if scale > 1 {
                    lastOffset = offset
                    return
                }
                let dx = v.translation.width, dy = v.translation.height
                withAnimation(.easeOut(duration: 0.2)) { drag = .zero }
                if abs(dx) > 60 && abs(dx) > abs(dy) * 1.5 { onSwipe(dx < 0 ? 1 : -1) }
                else if dy > 110 && dy > abs(dx) * 1.5 { onDismiss() }
            }
    }

    private func reset() {
        scale = 1; lastScale = 1; offset = .zero; lastOffset = .zero
    }

    /// Screen-sized for the phone; large enough for a 4K TV when one is connected.
    private func load(_ size: CGSize) async {
        let screen = UIScreen.main.scale
        let tv = ExternalDisplay.shared.isConnected
        let side = tv ? 3840 : max(size.width, size.height) * screen * 1.5
        let img = await Self.request(asset, side: side)
        guard !Task.isCancelled else { return }
        if let img {
            image = img
            ExternalDisplay.shared.image = img
        } else {
            failed = true
        }
    }

    static func request(_ asset: PHAsset, side: CGFloat) async -> UIImage? {
        let o = PHImageRequestOptions()
        o.deliveryMode = .highQualityFormat
        o.isNetworkAccessAllowed = true
        o.resizeMode = .fast
        return await withCheckedContinuation { cont in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side),
                                                  contentMode: .aspectFit, options: o) { img, _ in
                cont.resume(returning: img)
            }
        }
    }
}

// MARK: Video

private struct VideoPage: View {
    let asset: PHAsset
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let player {
                PlayerView(player: player)
            } else if failed {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.icloud").font(.largeTitle)
                    Text("Couldn't load this video.").font(.subheadline)
                }
                .foregroundColor(.white.opacity(0.8))
            } else {
                ProgressView().tint(.white)
            }
        }
        .task { await load() }
        .onDisappear { Playback.stop(player) }
    }

    private func load() async {
        ExternalDisplay.shared.image = nil
        let o = PHVideoRequestOptions()
        o.isNetworkAccessAllowed = true
        o.deliveryMode = .automatic
        let item: AVPlayerItem? = await withCheckedContinuation { cont in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: o) { item, _ in
                cont.resume(returning: item)
            }
        }
        guard !Task.isCancelled else { return }
        guard let item else { failed = true; return }
        let p = Playback.makePlayer(item)
        player = p
        p.play()
    }
}

/// The system video player: play controls, AirPlay button, lock-screen controls.
struct PlayerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let vc = AVPlayerViewController()
        vc.player = player
        vc.allowsPictureInPicturePlayback = true
        vc.updatesNowPlayingInfoCenter = true
        vc.view.backgroundColor = .black
        return vc
    }

    func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {
        if vc.player !== player { vc.player = player }
    }
}

/// The system AirPlay button: lists TVs and speakers on the same network.
struct AirPlayButton: UIViewRepresentable {
    var tint: UIColor = .white

    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.prioritizesVideoDevices = true
        v.tintColor = tint
        v.activeTintColor = UIColor(named: "BrandViolet") ?? .systemPurple
        v.backgroundColor = .clear
        return v
    }

    func updateUIView(_ v: AVRoutePickerView, context: Context) {
        v.tintColor = tint
    }
}

private struct CircleButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 40, height: 40)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(label)
    }
}
