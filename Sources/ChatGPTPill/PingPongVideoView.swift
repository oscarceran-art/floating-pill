import AVFoundation
import AppKit
import QuartzCore
import SwiftUI

/// Predecode the original loading clip once. The shared cache survives rapid sends.
@MainActor
final class OrbClip: ObservableObject {
    static let shared = OrbClip()
    @Published private(set) var frames: [CGImage] = []
    private var load: Task<Void, Never>?

    func prepare() async {
        if let load {
            await load.value
            return
        }
        guard frames.isEmpty, let url = PillAssets.url("Frame 12.mp4") else { return }
        let task = Task {
            frames = await Self.decodeFrames(from: url)
        }
        load = task
        await task.value
        load = nil
    }

    static func index(frame: Int, count: Int) -> Int {
        guard count > 1 else { return 0 }
        let period = 2 * count - 2
        let position = frame % period
        return position < count ? position : period - position
    }

    // Map the monochrome highlights to premultiplied white. This gives the
    // same screen blend even when SwiftUI puts the video in its own layer.
    private nonisolated static func highlights(_ source: CGImage) -> CGImage? {
        let w = source.width, h = source.height
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        context.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            let value = pixels[i + 1]
            pixels[i] = value
            pixels[i + 2] = value
            pixels[i + 3] = value
        }
        return context.makeImage()
    }

    @MainActor
    private static func decodeFrames(from url: URL) async -> [CGImage] {
        let asset = AVURLAsset(url: url)
        guard let durationTime = try? await asset.load(.duration) else { return [] }
        let duration = durationTime.seconds
        guard duration.isFinite, duration > 0 else { return [] }

        let decoded: [CGImage] = await Task.detached(priority: .userInitiated) {
            let frameRate = 30.0
            let frameCount = max(2, Int(ceil(duration * frameRate)))
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 96, height: 96)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero

            var result: [CGImage] = []
            result.reserveCapacity(frameCount)
            for index in 0..<frameCount {
                let time = CMTime(seconds: Double(index) / frameRate, preferredTimescale: 600)
                if let image = try? generator.copyCGImage(at: time, actualTime: nil),
                   let frame = highlights(image) {
                    result.append(frame)
                }
            }
            return result
        }.value

        return decoded
    }
}

struct PingPongVideoView: View {
    @ObservedObject private var clip = OrbClip.shared
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.metalSampleTime) private var sampleTime
    var body: some View {
        Group {
            if !clip.frames.isEmpty {
                if reduced || sampleTime != nil {
                    let frame = Int((sampleTime ?? 0) * 30)
                    Image(decorative: clip.frames[OrbClip.index(frame: frame, count: clip.frames.count)], scale: 1)
                        .resizable()
                        .scaledToFit()
                } else {
                    DisplaySyncedOrb(frames: clip.frames)
                }
            }
        }
        .clipShape(Circle())
        .blendMode(.screen)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DisplaySyncedOrb: NSViewRepresentable {
    let frames: [CGImage]

    func makeNSView(context: Context) -> OrbPlaybackView {
        OrbPlaybackView(frames: frames)
    }

    func updateNSView(_ view: OrbPlaybackView, context: Context) {}

    static func dismantleNSView(_ view: OrbPlaybackView, coordinator: ()) { view.stop() }
}

private final class OrbPlaybackView: NSView {
    private let frames: [CGImage]
    private var clock: CADisplayLink?
    private var start: CFTimeInterval?
    private var displayed = 0

    init(frames: [CGImage]) {
        self.frames = frames
        super.init(frame: .zero)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspect
        layer?.contents = frames.first
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        let link = displayLink(target: self, selector: #selector(drawFrame(_:)))
        link.add(to: .main, forMode: .common)
        clock = link
    }

    func stop() {
        clock?.invalidate()
        clock = nil
        start = nil
    }

    @objc private func drawFrame(_ link: CADisplayLink) {
        let start = start ?? link.targetTimestamp
        self.start = start
        let elapsed = max(0, link.targetTimestamp - start)
        let index = OrbClip.index(frame: Int(elapsed * 30), count: frames.count)
        guard index != displayed else { return }
        displayed = index
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer?.contents = frames[index]
        CATransaction.commit()
    }
}
