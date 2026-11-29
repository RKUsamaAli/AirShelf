import SwiftUI
import Photos
import AVKit
import UniformTypeIdentifiers

/// Make a slideshow from the selected photos, with optional music, and play
/// it on the phone or on a TV with AirPlay.
struct SlideshowView: View {
    let assets: [PHAsset]

    @Environment(\.dismiss) private var dismiss
    @State private var options = SlideshowMaker.Options()
    @State private var musicName: String?
    @State private var pickingMusic = false
    @State private var progress: Double?
    @State private var error: String?
    @State private var player: AVPlayer?
    @State private var job: Task<Void, Never>?

    private var photoCount: Int { assets.filter { $0.mediaType == .image }.count }
    private var skippedVideos: Int { assets.count - photoCount }

    var body: some View {
        NavigationView {
            Group {
                if let player {
                    playing(player)
                } else {
                    form
                }
            }
            .navigationTitle("Slideshow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(player == nil ? "Cancel" : "Done") {
                        job?.cancel()
                        Playback.stop(player)
                        dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $pickingMusic) {
            MusicPicker { url in
                pickingMusic = false
                guard let url else { return }
                options.music = url
                musicName = url.deletingPathExtension().lastPathComponent
            }
            .ignoresSafeArea()
        }
        .interactiveDismissDisabled(progress != nil)
    }

    private var form: some View {
        Form {
            Section(footer: Text(summary)) {
                Picker("Each photo", selection: $options.secondsPerPhoto) {
                    ForEach([3, 5, 8, 12], id: \.self) { Text("\($0) seconds").tag($0) }
                }
            }
            Section(header: Text("Music"),
                    footer: Text("Choose a song or audio file from Files. It repeats to fit and fades out at the end.")) {
                if let musicName {
                    HStack {
                        Label(musicName, systemImage: "music.note").lineLimit(1)
                        Spacer()
                        Button("Remove") {
                            options.music = nil
                            self.musicName = nil
                        }
                        .foregroundStyle(.red)
                    }
                }
                Button {
                    pickingMusic = true
                } label: {
                    Label(musicName == nil ? "Choose music…" : "Choose different music…", systemImage: "folder")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }
            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
            }
            Section {
                if let progress {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Making your slideshow… \(Int(progress * 100))%").font(.subheadline.weight(.medium))
                        ProgressView(value: progress)
                    }
                    .padding(.vertical, 4)
                } else {
                    Button {
                        make()
                    } label: {
                        Label("Make slideshow", systemImage: "play.rectangle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .disabled(photoCount == 0)
                }
            }
        }
    }

    private var summary: String {
        let seconds = photoCount * options.secondsPerPhoto
        var s = "\(photoCount) \(photoCount == 1 ? "photo" : "photos") · \(seconds / 60) min \(seconds % 60) s"
        if skippedVideos > 0 { s += ". Videos aren't included; play them on their own." }
        return s
    }

    private func playing(_ player: AVPlayer) -> some View {
        VStack(spacing: 0) {
            PlayerView(player: player)
                .aspectRatio(16 / 9, contentMode: .fit)
                .background(Color.black)
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    AirPlayButton(tint: UIColor(named: "BrandViolet") ?? .systemPurple)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Play it on your TV").font(.headline)
                        Text("Tap AirPlay and choose your TV. It keeps playing when you lock your iPhone.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                Text("No AirPlay on that screen? Open the gallery in its browser from the Share tab instead.")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(20)
            Spacer()
        }
    }

    private func make() {
        error = nil
        progress = 0
        let opts = options
        job = Task {
            do {
                let url = try await SlideshowMaker.make(assets, options: opts) { p in
                    Task { @MainActor in if progress != nil { progress = p } }
                }
                progress = nil
                let p = Playback.makePlayer(AVPlayerItem(url: url))
                player = p
                p.play()
            } catch is CancellationError {
                progress = nil
            } catch {
                progress = nil
                self.error = error.localizedDescription
            }
        }
    }
}

/// Files picker for an audio file, copied into the app so it stays readable.
private struct MusicPicker: UIViewControllerRepresentable {
    let onPick: (URL?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: true)
        vc.allowsMultipleSelection = false
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL?) -> Void
        init(onPick: @escaping (URL?) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onPick(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onPick(nil)
        }
    }
}
