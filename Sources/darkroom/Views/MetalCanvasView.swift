import SwiftUI
import MetalKit
import AppKit
import QuartzCore
import DarkroomCore

final class InteractiveMTKView: MTKView {
    var onMagnify: ((CGFloat) -> Void)?
    var onScrollZoom: ((CGFloat) -> Void)?
    var onPanDelta: ((CGSize) -> Void)?
    var onDoubleClick: (() -> Void)?
    var onLoupeMove: ((CGPoint?) -> Void)?
    var onLoupeMagnificationStep: ((Bool) -> Void)?
    var onNavigatePhoto: ((Bool) -> Void)?
    var onNavigateStock: ((Bool) -> Void)?
    var isInteractive: Bool = true
    var currentZoomScale: CGFloat = 1.0
    var isLoupeActive: Bool = false

    private var lastDragPoint: NSPoint?
    private var trackingArea: NSTrackingArea?
    private var scrollAccum: CGFloat = 0
    private var magnifyAccum: CGFloat = 0

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        guard isInteractive else {
            super.keyDown(with: event)
            return
        }
        switch event.keyCode {
        case 123: // Left arrow
            onNavigatePhoto?(false)
        case 124: // Right arrow
            onNavigatePhoto?(true)
        case 125: // Down arrow
            onNavigateStock?(true)
        case 126: // Up arrow
            onNavigateStock?(false)
        default:
            super.keyDown(with: event)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard isInteractive, isLoupeActive else { return }
        let pt = convert(event.locationInWindow, from: nil)
        onLoupeMove?(pt)
    }

    override func mouseMoved(with event: NSEvent) {
        guard isInteractive, isLoupeActive else { return }
        let pt = convert(event.locationInWindow, from: nil)
        onLoupeMove?(pt)
    }

    override func mouseExited(with event: NSEvent) {
        onLoupeMove?(nil)
    }

    override func magnify(with event: NSEvent) {
        guard isInteractive else { return }
        if isLoupeActive {
            if event.phase == .began {
                magnifyAccum = 0
            }
            magnifyAccum += event.magnification
            let threshold: CGFloat = 0.14
            if magnifyAccum >= threshold {
                magnifyAccum = 0
                onLoupeMagnificationStep?(true)
            } else if magnifyAccum <= -threshold {
                magnifyAccum = 0
                onLoupeMagnificationStep?(false)
            }
            if event.phase == .ended || event.phase == .cancelled {
                magnifyAccum = 0
            }
            return
        }
        onMagnify?(1.0 + event.magnification)
    }

    override func scrollWheel(with event: NSEvent) {
        guard isInteractive else { return }
        if isLoupeActive {
            if !event.hasPreciseScrollingDeltas {
                let delta = event.scrollingDeltaY
                if delta > 0.1 {
                    onLoupeMagnificationStep?(true)
                } else if delta < -0.1 {
                    onLoupeMagnificationStep?(false)
                }
            } else {
                guard event.momentumPhase.isEmpty else { return }
                if event.phase == .began || event.phase == .ended || event.phase == .cancelled {
                    scrollAccum = 0
                }
                if abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) {
                    scrollAccum += event.scrollingDeltaY
                    let threshold: CGFloat = 18.0
                    if scrollAccum >= threshold {
                        scrollAccum = 0
                        onLoupeMagnificationStep?(true)
                    } else if scrollAccum <= -threshold {
                        scrollAccum = 0
                        onLoupeMagnificationStep?(false)
                    }
                }
            }
            return
        }
        let mods = event.modifierFlags
        if mods.contains(.command) || mods.contains(.option) {
            let delta = event.scrollingDeltaY
            if abs(delta) > 0.01 {
                let factor = 1.0 + (delta * 0.015)
                onScrollZoom?(max(0.5, min(1.5, factor)))
            }
        } else if currentZoomScale > 1.01 {
            onPanDelta?(CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
        } else {
            super.scrollWheel(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard isInteractive else {
            super.mouseDown(with: event)
            return
        }
        if event.clickCount == 2 {
            onDoubleClick?()
            lastDragPoint = nil
        } else if currentZoomScale > 1.01 {
            lastDragPoint = convert(event.locationInWindow, from: nil)
        } else {
            lastDragPoint = nil
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isInteractive else {
            super.mouseDragged(with: event)
            return
        }
        if isLoupeActive {
            let pt = convert(event.locationInWindow, from: nil)
            onLoupeMove?(pt)
        }
        guard currentZoomScale > 1.01, let prev = lastDragPoint else {
            if !isLoupeActive {
                super.mouseDragged(with: event)
            }
            return
        }
        let curr = convert(event.locationInWindow, from: nil)
        let dx = curr.x - prev.x
        let dy = prev.y - curr.y
        lastDragPoint = curr
        onPanDelta?(CGSize(width: dx, height: dy))
    }

    override func mouseUp(with event: NSEvent) {
        lastDragPoint = nil
    }
}

struct MetalCanvasView: NSViewRepresentable {
    let texture: MTLTexture?
    let renderEngine: RenderEngine?
    let isLinearSource: Bool
    @Binding var zoomScale: CGFloat
    @Binding var panOffset: CGSize
    let isInteractive: Bool
    let isLoupeActive: Bool
    let loupeMagnification: LoupeMagnification
    let onLoupeMagnificationStep: (Bool) -> Void
    var onNavigatePhoto: ((Bool) -> Void)? = nil
    var onNavigateStock: ((Bool) -> Void)? = nil
    let renderVersion: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(renderEngine: renderEngine)
    }

    func makeNSView(context: Context) -> InteractiveMTKView {
        let mtkView = InteractiveMTKView()
        mtkView.device = renderEngine?.device
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        mtkView.framebufferOnly = false
        mtkView.enableSetNeedsDisplay = true
        mtkView.isPaused = true
        mtkView.clearColor = MTLClearColor(red: 0.043, green: 0.043, blue: 0.047, alpha: 1.0)
        mtkView.wantsLayer = true
        mtkView.delegate = context.coordinator

        context.coordinator.attachBadgeLayer(to: mtkView)

        mtkView.onLoupeMove = { [weak mtkView] pt in
            context.coordinator.loupePointInView = pt
            if let v = mtkView {
                context.coordinator.updateBadgeLayer(in: v)
                v.setNeedsDisplay(v.bounds)
            }
        }

        mtkView.onLoupeMagnificationStep = { up in
            onLoupeMagnificationStep(up)
        }

        mtkView.onNavigatePhoto = { next in
            onNavigatePhoto?(next)
        }

        mtkView.onNavigateStock = { next in
            onNavigateStock?(next)
        }

        mtkView.onMagnify = { [weak mtkView] factor in
            guard mtkView != nil else { return }
            let next = max(1.0, min(12.0, zoomScale * factor))
            if next <= 1.01 {
                zoomScale = 1.0
                panOffset = .zero
            } else {
                zoomScale = next
            }
        }

        mtkView.onScrollZoom = { factor in
            let next = max(1.0, min(12.0, zoomScale * factor))
            if next <= 1.01 {
                zoomScale = 1.0
                panOffset = .zero
            } else {
                zoomScale = next
            }
        }

        mtkView.onPanDelta = { delta in
            panOffset = CGSize(
                width: panOffset.width + delta.width,
                height: panOffset.height + delta.height
            )
        }

        mtkView.onDoubleClick = {
            if zoomScale > 1.05 {
                zoomScale = 1.0
                panOffset = .zero
            } else {
                zoomScale = 3.0
                panOffset = .zero
            }
        }

        return mtkView
    }

    func updateNSView(_ nsView: InteractiveMTKView, context: Context) {
        let effectiveLoupeActive = isLoupeActive && isInteractive
        let coord = context.coordinator
        let textureID = texture.map(ObjectIdentifier.init)
        let displayChanged = coord.lastRenderVersion != renderVersion
            || coord.lastTextureID != textureID
            || coord.lastIsLinearSource != isLinearSource
            || coord.lastZoomScale != zoomScale
            || coord.lastPanOffset != panOffset
            || coord.lastIsLoupeActive != effectiveLoupeActive
            || coord.lastLoupeMagnification != loupeMagnification

        nsView.isInteractive = isInteractive
        nsView.currentZoomScale = zoomScale
        nsView.isLoupeActive = effectiveLoupeActive

        coord.texture = texture
        coord.isLinearSource = isLinearSource
        coord.zoomScale = zoomScale
        coord.panOffset = panOffset
        coord.isLoupeActive = effectiveLoupeActive
        coord.loupeMagnification = loupeMagnification

        if !effectiveLoupeActive {
            coord.loupePointInView = nil
        } else if coord.loupePointInView == nil,
                  let win = nsView.window {
            let winPt = win.mouseLocationOutsideOfEventStream
            let viewPt = nsView.convert(winPt, from: nil)
            if nsView.bounds.contains(viewPt) {
                coord.loupePointInView = viewPt
            }
        }

        if displayChanged {
            coord.lastRenderVersion = renderVersion
            coord.lastTextureID = textureID
            coord.lastIsLinearSource = isLinearSource
            coord.lastZoomScale = zoomScale
            coord.lastPanOffset = panOffset
            coord.lastIsLoupeActive = effectiveLoupeActive
            coord.lastLoupeMagnification = loupeMagnification
            coord.updateBadgeLayer(in: nsView)
            nsView.setNeedsDisplay(nsView.bounds)
        }
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        let renderEngine: RenderEngine?
        var texture: MTLTexture?
        var isLinearSource: Bool = false
        var zoomScale: CGFloat = 1.0
        var panOffset: CGSize = .zero
        var isLoupeActive: Bool = false
        var loupeMagnification: LoupeMagnification = .x4
        var loupePointInView: CGPoint?

        var lastRenderVersion: Int = -1
        var lastTextureID: ObjectIdentifier?
        var lastIsLinearSource: Bool = false
        var lastZoomScale: CGFloat = 1.0
        var lastPanOffset: CGSize = .zero
        var lastIsLoupeActive: Bool = false
        var lastLoupeMagnification: LoupeMagnification = .x4

        private let loupeRadiusPt: CGFloat = 118.0
        private var badgeLayer: CATextLayer?

        init(renderEngine: RenderEngine?) {
            self.renderEngine = renderEngine
        }

        func attachBadgeLayer(to view: NSView) {
            let textLayer = CATextLayer()
            textLayer.alignmentMode = .center
            textLayer.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold)
            textLayer.fontSize = 10
            textLayer.foregroundColor = NSColor(red: 0.878, green: 0.588, blue: 0.259, alpha: 0.95).cgColor
            textLayer.backgroundColor = NSColor(red: 0.078, green: 0.078, blue: 0.090, alpha: 0.92).cgColor
            textLayer.cornerRadius = 7
            textLayer.borderWidth = 0.75
            textLayer.borderColor = NSColor.white.withAlphaComponent(0.10).cgColor
            textLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2.0
            textLayer.isHidden = true
            view.layer?.addSublayer(textLayer)
            self.badgeLayer = textLayer
        }

        func updateBadgeLayer(in view: NSView) {
            guard let badge = badgeLayer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }

            guard isLoupeActive, let pt = loupePointInView else {
                badge.isHidden = true
                return
            }

            let scale = view.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
            badge.contentsScale = scale
            badge.string = loupeMagnification.label
            let w: CGFloat = 30
            let h: CGFloat = 15
            // Position centered along the bottom barrel rim (NSView y is bottom-up)
            badge.frame = CGRect(
                x: pt.x - w * 0.5,
                y: pt.y - loupeRadiusPt - h * 0.35,
                width: w,
                height: h
            )
            badge.isHidden = false
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            view.setNeedsDisplay(view.bounds)
        }

        func draw(in view: MTKView) {
            guard let engine = renderEngine,
                  let drawable = view.currentDrawable,
                  let passDesc = view.currentRenderPassDescriptor else {
                return
            }

            guard let cmdBuf = engine.commandQueue.makeCommandBuffer(),
                  let encoder = cmdBuf.makeRenderCommandEncoder(descriptor: passDesc) else {
                return
            }

            if let tex = texture {
                let viewW = max(1.0, Float(view.drawableSize.width))
                let viewH = max(1.0, Float(view.drawableSize.height))
                let texW = Float(tex.width)
                let texH = Float(tex.height)

                let viewAspect = viewW / viewH
                let texAspect = texW / texH

                var scaleX: Float = 1.0
                var scaleY: Float = 1.0
                if texAspect > viewAspect {
                    scaleY = viewAspect / texAspect
                } else {
                    scaleX = texAspect / viewAspect
                }
                scaleX *= Float(zoomScale)
                scaleY *= Float(zoomScale)

                let boundsW = max(1.0, Float(view.bounds.width))
                let boundsH = max(1.0, Float(view.bounds.height))
                let rawNdcX = Float(panOffset.width * 2.0) / boundsW
                let rawNdcY = Float(-panOffset.height * 2.0) / boundsH

                let maxOffX = max(0.0, scaleX - 1.0)
                let maxOffY = max(0.0, scaleY - 1.0)
                let clampedNdcX = max(-maxOffX, min(maxOffX, rawNdcX))
                let clampedNdcY = max(-maxOffY, min(maxOffY, rawNdcY))

                let vt = SIMD4<Float>(scaleX, scaleY, clampedNdcX, clampedNdcY)
                var dispUniforms = DisplayUniforms(viewTransform: vt)

                let backingX = viewW / boundsW
                let backingY = viewH / boundsH
                let loupeActiveNow = isLoupeActive && loupePointInView != nil
                let pt = loupePointInView ?? .zero
                // NSView y is bottom-up; Metal fragment in.position.y is top-down
                let centerPxX = Float(pt.x) * backingX
                let centerPxY = (boundsH - Float(pt.y)) * backingY
                let radiusPx = Float(loupeRadiusPt) * backingX

                var fragUniforms = DisplayFragmentUniforms(
                    flags: SIMD4<Float>(isLinearSource ? 1.0 : 0.0, 0, 0, 0),
                    viewTransform: vt,
                    loupe0: SIMD4<Float>(centerPxX, centerPxY, radiusPx, Float(loupeMagnification.factor)),
                    loupe1: SIMD4<Float>(loupeActiveNow ? 1.0 : 0.0, viewW, viewH, 0)
                )

                encoder.setRenderPipelineState(engine.displayPipeline)
                encoder.setVertexBytes(&dispUniforms, length: MemoryLayout<DisplayUniforms>.stride, index: 0)
                encoder.setFragmentTexture(tex, index: 0)
                encoder.setFragmentBytes(&fragUniforms, length: MemoryLayout<DisplayFragmentUniforms>.stride, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }

            encoder.endEncoding()
            cmdBuf.present(drawable)
            cmdBuf.commit()
        }
    }
}
