import AppKit
import Combine
import SwiftUI
import simd

struct AnimatedLyricsBackground: View {
    let coverPath: String?
    let isPlaying: Bool
    let allowsAnimation: Bool

    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isWindowVisible = false
    @State private var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var clock = MeshMotionClock()
    @State private var palette: LyricsPalette?
    @State private var transition: LyricsPaletteTransition?

    private var canAnimate: Bool {
        allowsAnimation && isWindowVisible && !reducesMotion && !isLowPowerMode
    }

    var body: some View {
        let cacheKey = LyricsBackdropArtwork.cacheKey(for: coverPath)
        let displayedPalette = palette ?? LyricsPaletteCache.shared.cachedPalette(for: cacheKey) ?? .neutral

        LyricsMesh(
            clock: clock,
            colors: displayedPalette.colors,
            transition: canAnimate ? transition : nil,
            isMoving: canAnimate && isPlaying
        )
        .overlay { Color.black.opacity(0.30) }
        .overlay {
            if let grain = LyricsBackgroundGrain.image {
                Image(decorative: grain, scale: 1)
                    .resizable(resizingMode: .tile)
                    .blendMode(.overlay)
                    .opacity(0.035)
            }
        }
        .background {
            LyricsWindowVisibilityObserver(isVisible: $isWindowVisible)
                .frame(width: 0, height: 0)
        }
        .onChange(of: canAnimate && isPlaying, initial: true) { _, isMoving in
            clock.setMoving(isMoving, at: ProcessInfo.processInfo.systemUptime)
        }
        .onChange(of: canAnimate) {
            if !canAnimate { transition = nil }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: DispatchQueue.main)) { _ in
            isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task(id: cacheKey) {
            let loadedPalette = await LyricsPaletteCache.shared.palette(for: coverPath, cacheKey: cacheKey)
            guard !Task.isCancelled, cacheKey == LyricsBackdropArtwork.cacheKey(for: coverPath) else { return }
            updatePalette(loadedPalette)
        }
        .task(id: transition?.startedAt) {
            guard let startedAt = transition?.startedAt else { return }
            try? await Task.sleep(for: .seconds(LyricsPaletteTransition.duration))
            guard !Task.isCancelled, transition?.startedAt == startedAt else { return }
            transition = nil
        }
    }

    private func updatePalette(_ nextPalette: LyricsPalette) {
        guard palette != nextPalette else { return }
        if let palette, canAnimate {
            let now = ProcessInfo.processInfo.systemUptime
            let current = transition?.palette(at: now) ?? palette
            transition = LyricsPaletteTransition(from: current, to: nextPalette, startedAt: now)
        }
        palette = nextPalette
    }
}

private struct LyricsMesh: View {
    let clock: MeshMotionClock
    let colors: [Color]
    let transition: LyricsPaletteTransition?
    let isMoving: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !isMoving && transition == nil)) { _ in
            let now = ProcessInfo.processInfo.systemUptime
            MeshGradient(
                width: 3,
                height: 3,
                points: MeshMotionClock.points(at: clock.phase(at: now)),
                colors: transition?.palette(at: now).colors ?? colors
            )
        }
    }
}

private struct MeshMotionClock {
    private var elapsed: TimeInterval = 0
    private var startedAt: TimeInterval?

    mutating func setMoving(_ isMoving: Bool, at now: TimeInterval) {
        elapsed = phase(at: now)
        startedAt = isMoving ? now : nil
    }

    func phase(at now: TimeInterval) -> TimeInterval {
        elapsed + (startedAt.map { now - $0 } ?? 0)
    }

    static func points(at time: TimeInterval) -> [SIMD2<Float>] {
        func wave(_ firstPeriod: Double, _ secondPeriod: Double, offset: Double) -> Float {
            let angle = 2 * Double.pi
            return Float(
                0.65 * sin(angle * time / firstPeriod + offset)
                + 0.35 * sin(angle * time / secondPeriod - offset)
            )
        }

        return [
            SIMD2(0, 0), SIMD2(0.5 + 0.08 * wave(29, 37, offset: 0.5), 0), SIMD2(1, 0),
            SIMD2(0, 0.5 + 0.08 * wave(31, 41, offset: 2)),
            SIMD2(0.5 + 0.12 * wave(23, 41, offset: 0.9), 0.5 + 0.12 * wave(29, 31, offset: 2.6)),
            SIMD2(1, 0.5 + 0.08 * wave(37, 23, offset: 1.2)),
            SIMD2(0, 1), SIMD2(0.5 + 0.08 * wave(41, 31, offset: 2.3), 1), SIMD2(1, 1)
        ]
    }
}

private struct LyricsPaletteTransition {
    static let duration: TimeInterval = 0.8
    let from: LyricsPalette
    let to: LyricsPalette
    let startedAt: TimeInterval

    func palette(at now: TimeInterval) -> LyricsPalette {
        let fraction = min(max((now - startedAt) / Self.duration, 0), 1)
        let weight = Float(fraction * fraction * (3 - 2 * fraction))
        return LyricsPalette(nodes: zip(from.nodes, to.nodes).map { start, end in
            start + (end - start) * weight
        })
    }
}

private struct LyricsPalette: Equatable, Sendable {
    // Nodes store lightness and the two chromatic axes in OKLab.
    let nodes: [SIMD3<Float>]

    static let neutral = LyricsPalette(nodes: [0.28, 0.35, 0.25, 0.36, 0.42, 0.33, 0.23, 0.37, 0.27].map {
        SIMD3($0, 0, 0)
    })

    var colors: [Color] {
        nodes.map { lab in
            let l = lab.x + 0.39633778 * lab.y + 0.21580376 * lab.z
            let m = lab.x - 0.10556135 * lab.y - 0.06385417 * lab.z
            let s = lab.x - 0.08948418 * lab.y - 1.29148555 * lab.z
            let ll = l * l * l
            let mm = m * m * m
            let ss = s * s * s
            return Color(
                .sRGBLinear,
                red: Double(min(max(4.076742 * ll - 3.3077116 * mm + 0.23096994 * ss, 0), 1)),
                green: Double(min(max(-1.268438 * ll + 2.6097574 * mm - 0.34131938 * ss, 0), 1)),
                blue: Double(min(max(-0.0041960863 * ll - 0.7034186 * mm + 1.7076147 * ss, 0), 1))
            )
        }
    }
}

@MainActor
final class LyricsPaletteCache {
    static let shared = LyricsPaletteCache()

    private final class Entry {
        let palette: LyricsPalette

        init(_ palette: LyricsPalette) {
            self.palette = palette
        }
    }

    private let cache = NSCache<NSString, Entry>()
    private var inFlight: [String: Task<LyricsPalette, Never>] = [:]

    private init() {
        cache.countLimit = 64
    }

    fileprivate func cachedPalette(for cacheKey: String) -> LyricsPalette? {
        cache.object(forKey: cacheKey as NSString)?.palette
    }

    func prewarm(coverPath: String?) {
        guard let coverPath else { return }
        let key = LyricsBackdropArtwork.cacheKey(for: coverPath)
        guard cachedPalette(for: key) == nil, inFlight[key] == nil else { return }
        Task {
            _ = await palette(for: coverPath, cacheKey: key)
        }
    }

    fileprivate func palette(for coverPath: String?, cacheKey: String) async -> LyricsPalette {
        guard let coverPath else { return .neutral }
        if let cached = cachedPalette(for: cacheKey) { return cached }
        if let task = inFlight[cacheKey] { return await task.value }

        let task = Task {
            await ArtworkStore.shared.performImageWork { LyricsPaletteExtractor.extract(from: coverPath) }
        }
        inFlight[cacheKey] = task
        let palette = await task.value
        cache.setObject(Entry(palette), forKey: cacheKey as NSString)
        inFlight[cacheKey] = nil
        return palette
    }
}

private enum LyricsPaletteExtractor {
    private static let size = 32
    private static let clusterCount = 5

    static func extract(from path: String) -> LyricsPalette {
        guard let thumbnail = LyricsBackdropArtwork.thumbnail(for: path, maximumPixelSize: size) else {
            return .neutral
        }
        let samples = samples(from: thumbnail)
        guard !samples.isEmpty else { return .neutral }

        let ranked = clusters(for: samples, path: path)
        let isNeutral = ranked.allSatisfy { simd_length(SIMD2($0.y, $0.z)) < 0.04 }
        let colors = ranked.map { lab in
            let chroma = simd_length(SIMD2(lab.y, lab.z))
            let saturation: Float = isNeutral ? 0 : min(1, 0.20 / max(chroma, 0.001))
            return SIMD3(min(max(lab.x, 0.28), 0.62) * 0.85, lab.y * saturation, lab.z * saturation)
        }
        let dominant = colors[0]
        let accent = colors[min(1, colors.count - 1)]
        let second = colors[min(2, colors.count - 1)]
        let third = colors[min(3, colors.count - 1)]
        let fourth = colors[min(4, colors.count - 1)]
        return LyricsPalette(nodes: [
            dominant * 0.75, accent, second * 0.75,
            third, dominant, fourth,
            second * 0.75, accent, dominant * 0.75
        ])
    }

    private static func samples(from image: CGImage) -> [SIMD3<Float>] {
        let bytesPerRow = size * 4
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
              ), let data = context.data else { return [] }
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        context.clear(bounds)
        context.draw(image, in: bounds)
        let bytes = data.assumingMemoryBound(to: UInt8.self)

        return stride(from: 0, to: size * bytesPerRow, by: 4).compactMap { index in
            let alpha = Float(bytes[index + 3])
            guard alpha >= 32 else { return nil }
            return okLab(
                red: linearSRGB(Float(bytes[index]) / alpha),
                green: linearSRGB(Float(bytes[index + 1]) / alpha),
                blue: linearSRGB(Float(bytes[index + 2]) / alpha)
            )
        }
    }

    private static func linearSRGB(_ value: Float) -> Float {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    private static func okLab(red: Float, green: Float, blue: Float) -> SIMD3<Float> {
        let l = cbrtf(0.41222146 * red + 0.53633255 * green + 0.051445995 * blue)
        let m = cbrtf(0.2119035 * red + 0.6806995 * green + 0.10739696 * blue)
        let s = cbrtf(0.08830246 * red + 0.28171885 * green + 0.6299787 * blue)
        return SIMD3(
            0.21045426 * l + 0.7936178 * m - 0.004072047 * s,
            1.9779985 * l - 2.4285922 * m + 0.4505937 * s,
            0.025904037 * l + 0.78277177 * m - 0.80867577 * s
        )
    }

    private static func clusters(for samples: [SIMD3<Float>], path: String) -> [SIMD3<Float>] {
        let seed = path.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { hash, byte in
            (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        var random = LyricsBackgroundRandom(seed: seed)
        var centers = [samples[Int(random.next() % UInt64(samples.count))]]
        var weights = Array(repeating: Float.infinity, count: samples.count)

        // k-means++ favors samples far from all centers selected so far.
        while centers.count < clusterCount, let last = centers.last {
            for index in samples.indices {
                weights[index] = min(weights[index], simd_length_squared(samples[index] - last))
            }
            let totalWeight = weights.reduce(0, +)
            guard totalWeight > 0 else { break }
            var remaining = Float(random.next() >> 40) / 16_777_216 * totalWeight
            for index in samples.indices where weights[index] > 0 {
                remaining -= weights[index]
                if remaining <= 0 {
                    centers.append(samples[index])
                    break
                }
            }
            if centers.last == last { break }
        }

        var counts = Array(repeating: 0, count: centers.count)
        for _ in 0..<8 {
            counts = Array(repeating: 0, count: centers.count)
            var sums = Array(repeating: SIMD3<Float>.zero, count: centers.count)
            for sample in samples {
                var nearest = 0
                var nearestDistance = Float.infinity
                for index in centers.indices {
                    let distance = simd_length_squared(sample - centers[index])
                    if distance < nearestDistance {
                        nearest = index
                        nearestDistance = distance
                    }
                }
                counts[nearest] += 1
                sums[nearest] += sample
            }
            let next = centers.indices.map { counts[$0] > 0 ? sums[$0] / Float(counts[$0]) : centers[$0] }
            if next == centers { break }
            centers = next
        }
        return centers.indices.filter { counts[$0] > 0 }.sorted { counts[$0] > counts[$1] }.map { centers[$0] }
    }
}

private struct LyricsBackgroundRandom {
    var seed: UInt64

    mutating func next() -> UInt64 {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return seed
    }
}

private enum LyricsBackgroundGrain {
    static let image: CGImage? = {
        let size = 128
        var random = LyricsBackgroundRandom(seed: 527)
        let bytes = Data((0..<(size * size)).map { _ in UInt8(random.next() >> 56) })
        guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: size,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }()
}

private struct LyricsWindowVisibilityObserver: NSViewRepresentable {
    @Binding var isVisible: Bool

    func makeNSView(context: Context) -> HostView {
        let view = HostView()
        view.isVisible = $isVisible
        return view
    }

    func updateNSView(_ nsView: HostView, context: Context) {
        nsView.isVisible = $isVisible
    }

    static func dismantleNSView(_ nsView: HostView, coordinator: ()) {
        nsView.stopObserving()
        nsView.isVisible = nil
    }

    final class HostView: NSView {
        var isVisible: Binding<Bool>?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stopObserving()
            if let window {
                NotificationCenter.default.addObserver(
                    self,
                    selector: #selector(occlusionChanged(_:)),
                    name: NSWindow.didChangeOcclusionStateNotification,
                    object: window
                )
            }
            publishVisibility()
        }

        func stopObserving() {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        }

        @objc private func occlusionChanged(_ notification: Notification) {
            publishVisibility()
        }

        private func publishVisibility() {
            Task { @MainActor [weak self] in
                guard let self, let binding = self.isVisible else { return }
                let visible = self.window.map { !$0.isMiniaturized && $0.occlusionState.contains(.visible) } ?? false
                if binding.wrappedValue != visible { binding.wrappedValue = visible }
            }
        }
    }
}
