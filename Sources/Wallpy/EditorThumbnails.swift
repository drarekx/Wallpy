import AVKit
import SwiftUI

// MARK: - Thumbnails

/// Filmstrip frames, generated on demand for whatever part of the timeline is visible.
@MainActor
final class ThumbnailCache: ObservableObject {
    @Published private(set) var images: [Int: CGImage] = [:]
    private(set) var sortedKeys: [Int] = []
    let quantum: Double

    private let generator: AVAssetImageGenerator
    private let duration: Double
    private var pending: [Int] = []
    private var worker: Task<Void, Never>?

    init(url: URL, duration: Double) {
        self.duration = duration
        // Long clips get a coarser grid so the cache stays small.
        quantum = max(0.25, duration / 2000)
        generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 320)
        generator.requestedTimeToleranceBefore = CMTime(seconds: quantum / 2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: quantum / 2, preferredTimescale: 600)
    }

    func requestOverview() { request(from: 0, to: duration, count: 60) }

    func request(from start: Double, to end: Double, count: Int = 40) {
        guard end > start else { return }
        let step = (end - start) / Double(count)
        let keys = (0..<count).map { key(for: start + step * (Double($0) + 0.5)) }
        // Visible range first, replacing whatever was queued for an older view.
        pending = Array(NSOrderedSet(array: keys.filter { images[$0] == nil })) as? [Int] ?? []
        startWorker()
    }

    func key(for time: Double) -> Int { Int((min(max(0, time), duration) / quantum).rounded()) }

    /// Closest generated frame to `time`.
    func image(near time: Double) -> CGImage? {
        let target = key(for: time)
        if let exact = images[target] { return exact }
        guard !sortedKeys.isEmpty else { return nil }
        var low = 0, high = sortedKeys.count - 1
        while low < high {
            let mid = (low + high) / 2
            if sortedKeys[mid] < target { low = mid + 1 } else { high = mid }
        }
        let candidates = [sortedKeys[low], sortedKeys[max(0, low - 1)]]
        let best = candidates.min { abs($0 - target) < abs($1 - target) }!
        return images[best]
    }

    private func startWorker() {
        guard worker == nil else { return }
        worker = Task { [weak self] in
            while let self, !Task.isCancelled, !self.pending.isEmpty {
                let key = self.pending.removeFirst()
                if self.images[key] != nil { continue }
                let time = CMTime(seconds: Double(key) * self.quantum, preferredTimescale: 600)
                if let (image, _) = try? await self.generator.image(at: time) {
                    self.images[key] = image
                    let index = self.sortedKeys.firstIndex { $0 > key } ?? self.sortedKeys.count
                    self.sortedKeys.insert(key, at: index)
                }
            }
            self?.worker = nil
        }
    }
}
