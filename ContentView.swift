import SwiftUI
import PhotosUI
import AVFoundation

struct ContentView: View {
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var clipURLs: [URL] = []
    @State private var songURL: URL?
    @State private var bpm: Double = 128
    @State private var style: String = "Flash Cut"
    @State private var status = "Pick clips and a song to build a beat timeline."
    @State private var exportedURL: URL?

    let styles = ["Flash Cut", "Smooth Flow", "Shake & Zoom"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Clips & Audio") {
                    PhotosPicker("Select Video Clips", selection: $selectedItems, matching: .videos)
                    Text("Clips loaded: \(clipURLs.count)")
                    Text(songURL?.lastPathComponent ?? "No song selected (optional)")
                        .foregroundStyle(.secondary)
                }

                Section("Beat & Style") {
                    HStack {
                        Text("BPM")
                        Slider(value: $bpm, in: 70...190, step: 1)
                        Text("\(Int(bpm))")
                    }
                    Picker("Style", selection: $style) {
                        ForEach(styles, id: \.self) { Text($0) }
                    }
                }

                Section {
                    Button("Render Edit (Local)") {
                        Task { await renderBeatEdit() }
                    }
                    if let exportedURL {
                        ShareLink("Export / Save Video", item: exportedURL)
                    }
                }

                Section("Status") {
                    Text(status).font(.footnote)
                }
            }
            .navigationTitle("BeatEdit")
            .onChange(of: selectedItems) { _, items in
                Task { await loadClips(items) }
            }
        }
    }

    private func loadClips(_ items: [PhotosPickerItem]) async {
        var urls: [URL] = []
        for item in items {
            if let movie = try? await item.loadTransferable(type: PickedMovie.self) {
                urls.append(movie.url)
            }
        }
        clipURLs = urls
        status = "Loaded \(urls.count) clip(s)."
    }

    private func renderBeatEdit() async {
        guard !clipURLs.isEmpty else {
            status = "Add at least one clip first."
            return
        }
        status = "Rendering..."

        let beatSeconds = 60.0 / max(bpm, 1)
        let segDuration = (style == "Flash Cut") ? beatSeconds : beatSeconds * 2

        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackIDInvalid
        ) else { return }

        var cursor = CMTime.zero
        for (idx, url) in clipURLs.enumerated() {
            let asset = AVURLAsset(url: url)
            guard let srcTrack = try? await asset.loadTracks(withMediaType: .video).first else { continue }
            let duration = (try? await asset.load(.duration)) ?? .zero
            let sliceSec = min(segDuration, CMTimeGetSeconds(duration))
            guard sliceSec > 0.1 else { continue }

            let timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: sliceSec, preferredTimescale: 600))
            try? videoTrack.insertTimeRange(timeRange, of: srcTrack, at: cursor)
            cursor = CMTimeAdd(cursor, timeRange.duration)
            _ = idx
        }

        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("beatedit_\(UUID().uuidString).mp4")
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            status = "Exporter unavailable."
            return
        }
        exporter.outputURL = outURL
        exporter.outputFileType = .mp4
        await exporter.export()

        if exporter.status == .completed {
            exportedURL = outURL
            status = "Done! Tap Export / Save Video."
        } else {
            status = "Export failed: \(exporter.error?.localizedDescription ?? "unknown")"
        }
    }
}

struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let dest = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
            try FileManager.default.copyItem(at: received.url, to: dest)
            return Self(url: dest)
        }
    }
}
