import SwiftUI
import MetalKit
import AppKit
import DarkroomCore

final class InteractiveMTKView: MTKView {
    var onMagnify: ((CGFloat) -> Void)?
    var onScrollZoom: ((CGFloat) -> Void)?
    var onPanDelta: ((CGSize) -> Void)?
    var onDoubleClick: (() -> Void)?
    var isInteractive: Bool = true
    var currentZoomScale: CGFloat = 1.0

    private var lastDragPoint: NSPoint?

    override var acceptsFirstResponder: Bool { true }

    override func magnify(with event: NSEvent) {
        guard isInteractive else { return }
        onMagnify?(1.0 + event.magnification)
    }

    override func scrollWheel(with event: NSEvent) {
        guard isInteractive else { return }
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
        guard isInteractive, currentZoomScale > 1.01, let prev = lastDragPoint else {
            super.mouseDragged(with: event)
            return
        }
        let curr = convert(event.locationInWindow, from: nil)
        let dx = curr.x - prev.x
        // AppKit NSView y increases upward; screen-space panOffset.height increases downward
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
    let renderVersion: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(renderEngine: renderEngine)
    }

    func makeNSView(context: Context) -> InteractiveMTKView {
        let mtkView = InteractiveMTKView()
        mtkView.device = renderEngine?.device
        mtkView.colorPixelFormat = .bgra8Unorm
        mtkView.framebufferOnly = false
        mtkView.enableSetNeedsDisplay = true
        mtkView.isPaused = true
        mtkView.clearColor = MTLClearColor(red: 0.051, green: 0.047, blue: 0.043, alpha: 1.0)
        mtkView.delegate = context.coordinator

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
        nsView.isInteractive = isInteractive
        nsView.currentZoomScale = zoomScale

        context.coordinator.texture = texture
        context.coordinator.isLinearSource = isLinearSource
        context.coordinator.zoomScale = zoomScale
        context.coordinator.panOffset = panOffset
        nsView.setNeedsDisplay(nsView.bounds)
    }

    final class Coordinator: NSObject, MTKViewDelegate {
        let renderEngine: RenderEngine?
        var texture: MTLTexture?
        var isLinearSource: Bool = false
        var zoomScale: CGFloat = 1.0
        var panOffset: CGSize = .zero

        init(renderEngine: RenderEngine?) {
            self.renderEngine = renderEngine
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

                var dispUniforms = DisplayUniforms(
                    viewTransform: SIMD4<Float>(scaleX, scaleY, clampedNdcX, clampedNdcY)
                )
                var flags = SIMD4<Float>(isLinearSource ? 1.0 : 0.0, 0, 0, 0)

                encoder.setRenderPipelineState(engine.displayPipeline)
                encoder.setVertexBytes(&dispUniforms, length: MemoryLayout<DisplayUniforms>.stride, index: 0)
                encoder.setFragmentTexture(tex, index: 0)
                encoder.setFragmentBytes(&flags, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }

            encoder.endEncoding()
            cmdBuf.present(drawable)
            cmdBuf.commit()
        }
    }
}
