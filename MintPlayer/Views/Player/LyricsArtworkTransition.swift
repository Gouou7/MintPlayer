import AppKit
import QuartzCore
import SwiftUI

/// The two covers live in separate SwiftUI hosts. Their window geometry is shared only
/// for the duration of the Core Animation transition.
@MainActor
final class LyricsArtworkTransition {
    weak var playerCover: NSView?
    weak var lyricsCover: NSView?
    var playerArtwork: ArtworkImage?
    var lyricsArtwork: ArtworkImage?

    private weak var hiddenCover: NSView?
    private var flightLayer: CALayer?

    func animate(
        in viewport: NSView,
        presenting: Bool,
        destinationOffset: CGFloat,
        duration: TimeInterval,
        timing: CAMediaTimingFunction
    ) {
        guard let window = viewport.window, let parentLayer = viewport.layer,
              let playerCover, let lyricsCover, playerCover.window === window, lyricsCover.window === window,
              let playerArtwork, let lyricsArtwork, let path = playerArtwork.path,
              lyricsArtwork.path == path else {
            finish()
            return
        }

        let playerFrame = viewport.convert(playerCover.convert(playerCover.bounds, to: nil), from: nil)
        let lyricsFrame = viewport.convert(lyricsCover.convert(lyricsCover.bounds, to: nil), from: nil)
            .offsetBy(dx: 0, dy: destinationOffset)
        let startFrame = presenting ? playerFrame : lyricsFrame
        let endFrame = presenting ? lyricsFrame : playerFrame
        guard !startFrame.isEmpty, !endFrame.isEmpty else {
            finish()
            return
        }

        let scale = window.backingScaleFactor
        let cachedImage = ArtworkCache.shared.cachedImage(path: path, pointSize: lyricsArtwork.targetSize, scale: scale)
            ?? ArtworkCache.shared.cachedImage(path: path, pointSize: playerArtwork.targetSize, scale: scale)
        guard let image = cachedImage?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            finish()
            return
        }

        let previous = flightLayer?.presentation()
        let initialPosition = previous?.position ?? CGPoint(x: startFrame.midX, y: startFrame.midY)
        let initialBounds = previous?.bounds ?? CGRect(origin: .zero, size: startFrame.size)
        let initialRadius = previous?.cornerRadius ?? (presenting ? playerArtwork.cornerRadius : lyricsArtwork.cornerRadius)
        let layer = flightLayer ?? CALayer()
        if layer.superlayer !== parentLayer { parentLayer.addSublayer(layer) }
        flightLayer = layer
        lyricsCover.alphaValue = 0
        hiddenCover = lyricsCover

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        layer.contentsGravity = .resizeAspectFill
        layer.zPosition = 1
        layer.masksToBounds = true
        layer.frame = endFrame
        layer.cornerRadius = presenting ? lyricsArtwork.cornerRadius : playerArtwork.cornerRadius
        CATransaction.commit()

        let position = CABasicAnimation(keyPath: "position")
        position.fromValue = initialPosition
        position.toValue = layer.position
        let bounds = CABasicAnimation(keyPath: "bounds")
        bounds.fromValue = initialBounds
        bounds.toValue = layer.bounds
        let radius = CABasicAnimation(keyPath: "cornerRadius")
        radius.fromValue = initialRadius
        radius.toValue = layer.cornerRadius

        let move = CAAnimationGroup()
        let animations = [position, bounds, radius]
        animations.forEach { $0.duration = duration }
        move.animations = animations
        move.duration = duration
        move.timingFunction = timing
        layer.add(move, forKey: "lyricsArtwork")
    }

    func finish() {
        hiddenCover?.alphaValue = 1
        hiddenCover = nil
        flightLayer?.removeFromSuperlayer()
        flightLayer = nil
    }
}

struct PlayerArtworkAnchor: NSViewRepresentable {
    let transition: LyricsArtworkTransition
    let artwork: ArtworkImage

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context: Context) {
        transition.playerCover = view
        transition.playerArtwork = artwork
    }
}

struct LyricsArtworkSurface: NSViewRepresentable {
    let transition: LyricsArtworkTransition
    let artwork: ArtworkImage

    func makeNSView(context: Context) -> NSHostingView<ArtworkImage> {
        let view = NSHostingView(rootView: artwork)
        view.appearance = NSAppearance(named: .darkAqua)
        view.safeAreaRegions = []
        view.sizingOptions = []
        return view
    }

    func updateNSView(_ view: NSHostingView<ArtworkImage>, context: Context) {
        view.rootView = artwork
        transition.lyricsCover = view
        transition.lyricsArtwork = artwork
    }
}
