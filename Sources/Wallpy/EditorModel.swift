import AVKit
import SwiftUI

// MARK: - Model

/// One loop to cut from the source.
struct LoopClip: Identifiable, Equatable {
    enum Status: Equatable { case pending, queued, exporting(Double), done, failed(String) }

    let id = UUID()
    var name: String
    var inPoint: Double
    var outPoint: Double
    var status: Status = .pending

    var length: Double { max(0, outPoint - inPoint) }
}

@MainActor
final class EditorModel: ObservableObject {
    let url: URL
    let info: SourceInfo
    let player: AVPlayer
    let thumbnails: ThumbnailCache
    let canKeepOriginal: Bool
    let baseName: String
    private let workDir: URL

    @Published var currentTime: Double = 0
    @Published var isPlaying = false
    /// In/Out of the selected clip.
    @Published var inPoint: Double { didSet { syncSelectedClip() } }
    @Published var outPoint: Double { didSet { syncSelectedClip() } }
    /// Play only between In and Out, looping (preview of the wallpaper).
    @Published var loopRange = true
    /// Visible part of the timeline, in seconds.
    @Published var viewStart: Double = 0
    @Published var viewLength: Double

    @Published var clips: [LoopClip]
    @Published private(set) var selectedClipID: UUID
    @Published var options: ExportOptions
    @Published var setAsWallpaper = true
    @Published var keepOriginal: Bool
    /// True while the export queue runs.
    @Published private(set) var isExporting = false
    private var exportTask: Task<Void, Never>?

    private var timeObserver: Any?
    private var seekTarget: Double?
    private var seeking = false

    var duration: Double { info.duration }
    var frameDuration: Double { 1 / max(info.fps, 1) }
    var rangeLength: Double { max(0, outPoint - inPoint) }
    var minViewLength: Double { min(duration, 2) }
    var selectedIndex: Int? { clips.firstIndex { $0.id == selectedClipID } }
    var pendingClips: [LoopClip] { clips.filter { $0.status != .done && $0.length >= 1 } }
    var originalSizeLabel: String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    init(url: URL, info: SourceInfo, name: String, workDir: URL, canKeepOriginal: Bool) {
        self.url = url
        self.info = info
        self.workDir = workDir
        self.canKeepOriginal = canKeepOriginal
        baseName = name
        // Long downloads are worth keeping by default to cut more loops later.
        keepOriginal = canKeepOriginal && info.duration > 120
        player = AVPlayer(url: url)
        player.isMuted = true
        thumbnails = ThumbnailCache(url: url, duration: info.duration)
        let first = LoopClip(name: name, inPoint: 0, outPoint: min(info.duration, 15))
        clips = [first]
        selectedClipID = first.id
        inPoint = first.inPoint
        outPoint = first.outPoint
        viewLength = info.duration
        options = ExportOptions(start: 0, end: first.outPoint,
                                maxShortSide: min(info.width, info.height) > 2160 ? 2160 : nil)

        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        thumbnails.requestOverview()
    }

    func teardown() {
        exportTask?.cancel()
        player.pause()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
    }

    private func tick(_ time: Double) {
        guard !seeking else { return }
        currentTime = time
        if isPlaying, loopRange, rangeLength > 0, time >= outPoint || time < inPoint - 0.5 {
            seek(to: inPoint)
        }
        // Keep the playhead on screen while playing (page-follow, like an NLE).
        if isPlaying, time > viewStart + viewLength || time < viewStart {
            setView(start: time - viewLength * 0.1)
        }
    }

    // MARK: Transport

    func togglePlay() { isPlaying ? pause() : play() }

    func play() {
        if loopRange, currentTime >= outPoint - 0.05 || currentTime < inPoint { seek(to: inPoint) }
        player.play()
        isPlaying = true
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func step(frames: Int) {
        pause()
        seek(to: currentTime + Double(frames) * frameDuration)
    }

    func nudge(seconds: Double) { seek(to: currentTime + seconds) }
    func goToIn() { seek(to: inPoint) }
    func goToOut() { seek(to: max(inPoint, outPoint - frameDuration)) }

    /// Frame-accurate seek that coalesces requests while scrubbing.
    func seek(to time: Double) {
        let clamped = min(max(0, time), duration)
        currentTime = clamped
        seekTarget = clamped
        guard !seeking else { return }
        performPendingSeek()
    }

    private func performPendingSeek() {
        guard let target = seekTarget else { seeking = false; return }
        seekTarget = nil
        seeking = true
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.seeking = false
                if self.seekTarget != nil { self.performPendingSeek() }
            }
        }
    }

    // MARK: In / Out

    func markIn() { setIn(currentTime) }
    func markOut() { setOut(currentTime) }

    func setIn(_ time: Double) {
        inPoint = min(max(0, time), max(0, outPoint - 0.5))
    }

    func setOut(_ time: Double) {
        outPoint = max(min(duration, time), min(duration, inPoint + 0.5))
    }

    // MARK: Clips

    /// Slides the selected clip, keeping its length.
    func moveClip(by seconds: Double) {
        let length = rangeLength
        let newIn = min(max(0, inPoint + seconds), max(0, duration - length))
        outPoint = newIn + length
        inPoint = newIn
        seek(to: inPoint)
    }

    private func syncSelectedClip() {
        guard let index = selectedIndex else { return }
        guard clips[index].inPoint != inPoint || clips[index].outPoint != outPoint else { return }
        clips[index].inPoint = inPoint
        clips[index].outPoint = outPoint
        // Changing a finished clip means it should be exported again.
        if clips[index].status == .done { clips[index].status = .pending }
        if case .failed = clips[index].status { clips[index].status = .pending }
    }

    func selectClip(_ id: UUID) {
        guard let clip = clips.first(where: { $0.id == id }) else { return }
        selectedClipID = id
        // Assign without clamping against the previous clip's points.
        inPoint = clip.inPoint
        outPoint = clip.outPoint
        seek(to: clip.inPoint)
        if clip.inPoint < viewStart || clip.outPoint > viewStart + viewLength { zoomToRange() }
    }

    /// New clip starting at the playhead, as long as the current one.
    func addClip() {
        let length = max(1, rangeLength > 0 ? rangeLength : 15)
        var start = currentTime
        if start + length > duration { start = max(0, duration - length) }
        let clip = LoopClip(name: "\(baseName) \(clips.count + 1)", inPoint: start,
                            outPoint: min(duration, start + length))
        clips.append(clip)
        selectClip(clip.id)
    }

    func removeClip(_ id: UUID) {
        guard clips.count > 1, let index = clips.firstIndex(where: { $0.id == id }) else { return }
        clips.remove(at: index)
        if id == selectedClipID { selectClip(clips[min(index, clips.count - 1)].id) }
    }

    func renameSelected(_ name: String) {
        guard let index = selectedIndex else { return }
        clips[index].name = name
    }

    // MARK: Timeline view

    func setView(start: Double, length: Double? = nil) {
        let len = min(duration, max(minViewLength, length ?? viewLength))
        viewLength = len
        viewStart = min(max(0, start), max(0, duration - len))
        thumbnails.request(from: viewStart, to: viewStart + viewLength)
    }

    /// Zooms around the playhead.
    func zoom(by factor: Double) {
        let newLength = min(duration, max(minViewLength, viewLength / factor))
        let anchor = (currentTime >= viewStart && currentTime <= viewStart + viewLength) ? currentTime : viewStart + viewLength / 2
        let ratio = viewLength > 0 ? (anchor - viewStart) / viewLength : 0.5
        setView(start: anchor - newLength * ratio, length: newLength)
    }

    /// 0 = whole clip, 1 = maximum zoom (log scale).
    var zoomLevel: Double {
        get {
            guard duration > minViewLength else { return 0 }
            return log(viewLength / duration) / log(minViewLength / duration)
        }
        set {
            guard duration > minViewLength else { return }
            let length = duration * pow(minViewLength / duration, newValue)
            zoom(by: viewLength / length)
        }
    }

    func zoomToRange() {
        let pad = rangeLength * 0.15
        setView(start: inPoint - pad, length: rangeLength + pad * 2)
    }

    // MARK: Export

    func exportSelected() {
        guard let index = selectedIndex else { return }
        export([clips[index].id])
    }

    func exportAll() { export(pendingClips.map(\.id)) }

    /// Exports the given clips one after another; the editor stays open.
    private func export(_ ids: [UUID]) {
        guard !isExporting, !ids.isEmpty else { return }
        pause()
        isExporting = true
        for id in ids { updateStatus(id, .queued) }
        let url = self.url, info = self.info, workDir = self.workDir

        exportTask = Task {
            try? FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
            for id in ids {
                // Read the clip when its turn comes, so late edits to queued clips are used.
                guard !Task.isCancelled, let clip = clips.first(where: { $0.id == id }) else { break }
                var options = self.options
                options.start = clip.inPoint
                options.end = clip.outPoint
                let output = workDir.appendingPathComponent("\(UUID().uuidString).mp4")
                updateStatus(id, .exporting(0))
                do {
                    try await LoopExporter.export(source: url, info: info, options: options, to: output) { value in
                        Task { @MainActor [weak self] in
                            if case .exporting = self?.clips.first(where: { $0.id == id })?.status {
                                self?.updateStatus(id, .exporting(value))
                            }
                        }
                    }
                    let library = VideoLibrary.shared
                    let errors = await library.importVideos([output])
                    try? FileManager.default.removeItem(at: output)
                    if let error = errors.first { throw ToolError.failed(error) }
                    if let video = library.videos.first {
                        let name = clip.name.trimmingCharacters(in: .whitespaces)
                        library.rename(video, to: name.isEmpty ? video.name : name)
                        if setAsWallpaper, let renamed = library.videos.first {
                            WallpaperManager.shared.setVideoOnAllScreens(renamed)
                        }
                    }
                    updateStatus(id, .done)
                } catch {
                    let cancelled = error is CancellationError || {
                        if let toolError = error as? ToolError, case .cancelled = toolError { return true }
                        return false
                    }()
                    updateStatus(id, cancelled ? .pending : .failed(error.localizedDescription))
                    if cancelled { break }
                }
            }
            for clip in clips where clip.status == .queued { updateStatus(clip.id, .pending) }
            isExporting = false
        }
    }

    private func updateStatus(_ id: UUID, _ status: LoopClip.Status) {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return }
        clips[index].status = status
    }

    func cancelExport() { exportTask?.cancel() }

    // MARK: Formatting

    /// HH:MM:SS:FF, like Premiere.
    func timecode(_ seconds: Double) -> String {
        let fps = Int(info.fps.rounded())
        let totalFrames = Int((max(0, seconds) * info.fps).rounded())
        let frames = fps > 0 ? totalFrames % fps : 0
        let totalSeconds = fps > 0 ? totalFrames / fps : Int(seconds)
        return String(format: "%02d:%02d:%02d:%02d", totalSeconds / 3600, totalSeconds / 60 % 60, totalSeconds % 60, frames)
    }
}
