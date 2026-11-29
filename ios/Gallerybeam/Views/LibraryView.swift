import SwiftUI
import Photos

/// The Library tab: view photos and videos (and play them on a TV with
/// AirPlay), or select some to share as a new connection or make a slideshow.
struct LibraryView: View {
    @EnvironmentObject private var store: ConnectionStore
    @EnvironmentObject private var sharing: SharingController
    @State private var selecting = false
    @State private var selection: Set<String> = []
    @State private var created: Connection?
    @State private var viewing: ViewerTarget?
    @State private var slideshow: SlideshowTarget?

    struct ViewerTarget: Identifiable {
        let id = UUID()
        let fetch: PHFetchResult<PHAsset>
        let index: Int
    }

    struct SlideshowTarget: Identifiable {
        let id = UUID()
        let assets: [PHAsset]
    }

    var body: some View {
        NavigationView {
            AssetGrid(selection: $selection, selecting: selecting) { fetch, index in
                viewing = ViewerTarget(fetch: fetch, index: index)
            }
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    AirPlayButton(tint: UIColor(named: "AccentColor") ?? .systemPurple)
                        .frame(width: 30, height: 30)
                        .accessibilityLabel("AirPlay")
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(selecting ? "Cancel" : "Select") {
                        selecting.toggle()
                        if !selecting { selection.removeAll() }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if selecting && !selection.isEmpty { actions }
            }
            .sheet(item: $created) { c in
                NavigationView { ConnectionDetailView(connectionID: c.id, isNew: true) }
            }
            .background(EmptyView().sheet(item: $slideshow) { t in SlideshowView(assets: t.assets) })
            .fullScreenCover(item: $viewing) { t in MediaViewer(fetch: t.fetch, index: t.index) }
        }
        .navigationViewStyle(.stack)
    }

    private var actions: some View {
        BottomAction {
            HStack(spacing: 10) {
                Button {
                    slideshow = SlideshowTarget(assets: selectedAssets())
                } label: {
                    Label("Slideshow", systemImage: "play.rectangle")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                Button {
                    created = store.add(name: HomeView.suggestedName(store), assetIDs: Array(selection))
                    selection.removeAll()
                    selecting = false
                } label: {
                    Label("Share \(selection.count)", systemImage: "square.and.arrow.up")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
    }

    /// The selection, oldest first, so a slideshow tells the story in order.
    private func selectedAssets() -> [PHAsset] {
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let r = PHAsset.fetchAssets(withLocalIdentifiers: Array(selection), options: o)
        return r.objects(at: IndexSet(integersIn: 0..<r.count))
    }
}

/// The picker as a sheet, for "New connection" and "Edit items".
struct AssetPickerSheet: View {
    let title: String
    let actionTitle: String
    var initial: Set<String> = []
    let onDone: (Set<String>) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selection: Set<String> = []

    var body: some View {
        NavigationView {
            AssetGrid(selection: $selection)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(selection.isEmpty ? actionTitle : "\(actionTitle) (\(selection.count))") { onDone(selection) }
                            .disabled(selection.isEmpty)
                    }
                }
        }
        .onAppear { selection = initial }
    }
}

/// A grid of the library with tap-to-select. Uses PhotoKit's lazy fetch
/// results, so thousands of items cost nothing until they scroll into view.
struct AssetGrid: View {
    @Binding var selection: Set<String>
    /// When false, tapping opens the item (`onOpen`) instead of selecting it.
    var selecting = true
    var onOpen: ((PHFetchResult<PHAsset>, Int) -> Void)?
    @EnvironmentObject private var sharing: SharingController
    @State private var filter: Filter = .all
    @State private var fetch: PHFetchResult<PHAsset>?

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", photos = "Photos", videos = "Videos"
        var id: String { rawValue }
    }

    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 150), spacing: 2)]

    var body: some View {
        Group {
            if sharing.photoAccess == .denied || sharing.photoAccess == .restricted {
                VStack(spacing: 12) {
                    Image(systemName: "photo.on.rectangle.angled").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Gallerybeam can't read your photos.").font(.headline)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    Picker("Show", selection: $filter) {
                        ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                    if let fetch {
                        Text(hint)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(0..<fetch.count, id: \.self) { i in
                                let asset = fetch.object(at: i)
                                AssetCell(asset: asset, selected: selection.contains(asset.localIdentifier), selecting: selecting)
                                    .onTapGesture {
                                        if selecting { toggle(asset.localIdentifier) } else { onOpen?(fetch, i) }
                                    }
                            }
                        }
                        .padding(.bottom, 12)
                    } else {
                        // Shapes of the grid while the library list loads.
                        LazyVGrid(columns: columns, spacing: 2) {
                            ForEach(0..<18, id: \.self) { _ in
                                SkeletonBlock().aspectRatio(1, contentMode: .fit)
                            }
                        }
                        .padding(.top, 22)
                        .accessibilityLabel("Loading your library")
                    }
                }
            }
        }
        .task(id: filter) { await load() }
    }

    private var hint: String {
        if !selecting { return "Tap to view, or play on a TV with AirPlay. Select to share or make a slideshow." }
        return selection.isEmpty ? "Tap photos and videos to select them" : "\(selection.count) selected"
    }

    private func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    private func load() async {
        if sharing.photoAccess == .notDetermined { await sharing.requestPhotoAccess() }
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        switch filter {
        case .all:
            o.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d",
                                      PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        case .photos:
            o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        case .videos:
            o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        }
        fetch = PHAsset.fetchAssets(with: o)
    }
}

private struct AssetCell: View {
    let asset: PHAsset
    let selected: Bool
    var selecting = true

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topTrailing) {
                AssetThumbnail(asset: asset, side: geo.size.width)
                    .frame(width: geo.size.width, height: geo.size.width)
                    .clipped()
                    .scaleEffect(selected ? 0.88 : 1)
                    .animation(.easeOut(duration: 0.12), value: selected)
                if asset.mediaType == .video {
                    Text(Self.duration(asset.duration))
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .padding(5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
                if selecting {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .symbolRenderingMode(.palette)
                        .font(.title3)
                        .foregroundStyle(selected ? Color.white : Color.white.opacity(0.9), selected ? Color("BrandViolet") : .clear)
                        .shadow(color: .black.opacity(0.35), radius: 2)
                        .padding(6)
                }
            }
            .background(selected ? Color("BrandViolet").opacity(0.15) : Color(.secondarySystemBackground))
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(asset.mediaType == .video ? "Video" : "Photo")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(selecting ? "" : "Opens it")
    }

    static func duration(_ s: TimeInterval) -> String {
        let t = Int(s.rounded())
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// A square thumbnail of a PhotoKit asset, loaded when it appears.
struct AssetThumbnail: View {
    let asset: PHAsset
    let side: CGFloat
    @State private var image: UIImage?
    @State private var request: PHImageRequestID?

    private static let manager = PHCachingImageManager()

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                SkeletonBlock()
            }
        }
        .onAppear(perform: load)
        .onDisappear {
            if let request { Self.manager.cancelImageRequest(request) }
        }
    }

    private func load() {
        guard image == nil else { return }
        let o = PHImageRequestOptions()
        o.deliveryMode = .opportunistic
        o.resizeMode = .fast
        o.isNetworkAccessAllowed = true
        let px = side * UIScreen.main.scale
        request = Self.manager.requestImage(for: asset, targetSize: CGSize(width: px, height: px),
                                            contentMode: .aspectFill, options: o) { img, _ in
            if let img { image = img }
        }
    }
}
