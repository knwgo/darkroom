import SwiftUI
import AppKit
import DarkroomCore

struct CropOverlayView: View {
    @Binding var cropRect: CGRect
    let aspectRatio: CropAspectRatio
    let rotationSteps90: Int
    let sourceWidth: Int
    let sourceHeight: Int
    let isStraightening: Bool
    let straightenDegrees: Float
    let onCommit: () -> Void
    let onCancel: () -> Void

    @State private var dragStartCrop: CGRect?
    @State private var activeHandle: Handle?

    private enum Handle: Equatable {
        case move
        case topLeft, topRight, bottomLeft, bottomRight
        case top, bottom, left, right
    }

    private var rotatedSourceSize: (w: Int, h: Int) {
        let swapped = (rotationSteps90 % 2) != 0
        return swapped ? (max(1, sourceHeight), max(1, sourceWidth)) : (max(1, sourceWidth), max(1, sourceHeight))
    }

    private var rotatedAspect: CGFloat {
        let sz = rotatedSourceSize
        return max(0.01, CGFloat(sz.w) / CGFloat(sz.h))
    }

    private func imageRect(in container: CGSize) -> CGRect {
        let containerAspect = container.width / max(1, container.height)
        if rotatedAspect > containerAspect {
            let w = container.width
            let h = w / rotatedAspect
            return CGRect(x: 0, y: (container.height - h) / 2, width: w, height: h)
        } else {
            let h = container.height
            let w = h * rotatedAspect
            return CGRect(x: (container.width - w) / 2, y: 0, width: w, height: h)
        }
    }

    private var pixelDimensionsText: String {
        let sz = rotatedSourceSize
        let pw = max(1, Int((CGFloat(sz.w) * cropRect.width).rounded()))
        let ph = max(1, Int((CGFloat(sz.h) * cropRect.height).rounded()))
        return "\(pw) × \(ph) px"
    }

    var body: some View {
        GeometryReader { geo in
            let imgRect = imageRect(in: geo.size)
            let box = CGRect(
                x: imgRect.minX + cropRect.origin.x * imgRect.width,
                y: imgRect.minY + cropRect.origin.y * imgRect.height,
                width: cropRect.width * imgRect.width,
                height: cropRect.height * imgRect.height
            )

            ZStack {
                // Dimmed area outside crop
                Path { path in
                    path.addRect(imgRect)
                    path.addRect(box)
                }
                .fill(Color.black.opacity(0.58), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)

                // Crop interior: move gesture + rule-of-thirds / straighten sub-grid
                ZStack {
                    Color.clear
                        .contentShape(Rectangle())

                    // 6x6 fine alignment sub-grid while straightening
                    if isStraightening {
                        Path { p in
                            for i in 1...5 where i != 2 && i != 4 {
                                let fx = box.width * CGFloat(i) / 6.0
                                let fy = box.height * CGFloat(i) / 6.0
                                p.move(to: CGPoint(x: fx, y: 0))
                                p.addLine(to: CGPoint(x: fx, y: box.height))
                                p.move(to: CGPoint(x: 0, y: fy))
                                p.addLine(to: CGPoint(x: box.width, y: fy))
                            }
                        }
                        .stroke(Color.white.opacity(0.22), lineWidth: 0.5)
                    }

                    // 3x3 Rule-of-thirds nine-grid
                    Path { p in
                        for i in 1...2 {
                            let fx = box.width * CGFloat(i) / 3.0
                            let fy = box.height * CGFloat(i) / 3.0
                            p.move(to: CGPoint(x: fx, y: 0))
                            p.addLine(to: CGPoint(x: fx, y: box.height))
                            p.move(to: CGPoint(x: 0, y: fy))
                            p.addLine(to: CGPoint(x: box.width, y: fy))
                        }
                    }
                    .stroke(Color.white.opacity(isStraightening ? 0.65 : 0.45), lineWidth: isStraightening ? 1.0 : 0.75)

                    Rectangle()
                        .stroke(Color.white.opacity(0.92), lineWidth: 1.25)
                }
                .frame(width: max(1, box.width), height: max(1, box.height))
                .position(x: box.midX, y: box.midY)
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            if dragStartCrop == nil {
                                dragStartCrop = cropRect
                                activeHandle = .move
                            }
                            guard let start = dragStartCrop else { return }
                            let dx = value.translation.width / max(1, imgRect.width)
                            let dy = value.translation.height / max(1, imgRect.height)
                            let nx = max(0, min(1 - start.width, start.origin.x + dx))
                            let ny = max(0, min(1 - start.height, start.origin.y + dy))
                            cropRect = CGRect(x: nx, y: ny, width: start.width, height: start.height)
                        }
                        .onEnded { _ in
                            dragStartCrop = nil
                            activeHandle = nil
                        }
                )

                // 4 Edge Handles
                edgeHandle(at: CGPoint(x: box.midX, y: box.minY), horizontal: true, handle: .top, imgRect: imgRect)
                edgeHandle(at: CGPoint(x: box.midX, y: box.maxY), horizontal: true, handle: .bottom, imgRect: imgRect)
                edgeHandle(at: CGPoint(x: box.minX, y: box.midY), horizontal: false, handle: .left, imgRect: imgRect)
                edgeHandle(at: CGPoint(x: box.maxX, y: box.midY), horizontal: false, handle: .right, imgRect: imgRect)

                // 4 Corner L-Bracket Handles
                cornerHandle(at: CGPoint(x: box.minX, y: box.minY), handle: .topLeft, imgRect: imgRect)
                cornerHandle(at: CGPoint(x: box.maxX, y: box.minY), handle: .topRight, imgRect: imgRect)
                cornerHandle(at: CGPoint(x: box.minX, y: box.maxY), handle: .bottomLeft, imgRect: imgRect)
                cornerHandle(at: CGPoint(x: box.maxX, y: box.maxY), handle: .bottomRight, imgRect: imgRect)

                // Live pixel dimensions pill while dragging
                if activeHandle != nil {
                    Text(pixelDimensionsText)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(DarkroomTheme.paperIvory)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(DarkroomTheme.obsidianBg.opacity(0.84), in: Capsule())
                        .overlay(Capsule().stroke(DarkroomTheme.hairline, lineWidth: 1))
                        .position(x: box.midX, y: min(imgRect.maxY - 18, box.maxY + 20))
                        .allowsHitTesting(false)
                }

                // Angle badge if straightening inside crop mode
                if isStraightening {
                    Text(String(format: "%+.1f°", straightenDegrees))
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(DarkroomTheme.safelightAmber)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(DarkroomTheme.obsidianBg.opacity(0.86), in: Capsule())
                        .overlay(Capsule().stroke(DarkroomTheme.safelightAmber.opacity(0.45), lineWidth: 1))
                        .position(x: imgRect.midX, y: imgRect.minY + 24)
                        .allowsHitTesting(false)
                }
            }
            .background(
                CropKeyboardMonitorView(
                    onCommit: onCommit,
                    onCancel: onCancel
                )
            )
        }
    }

    // MARK: - Handles

    @ViewBuilder
    private func cornerHandle(at point: CGPoint, handle: Handle, imgRect: CGRect) -> some View {
        let arm: CGFloat = 15
        let isLeft = (handle == .topLeft || handle == .bottomLeft)
        let isTop = (handle == .topLeft || handle == .topRight)
        let sx: CGFloat = isLeft ? 1 : -1
        let sy: CGFloat = isTop ? 1 : -1

        ZStack {
            Path { p in
                p.move(to: CGPoint(x: 14 + sx * arm, y: 14))
                p.addLine(to: CGPoint(x: 14, y: 14))
                p.addLine(to: CGPoint(x: 14, y: 14 + sy * arm))
            }
            .stroke(Color.white, style: StrokeStyle(lineWidth: 2.75, lineCap: .square, lineJoin: .miter))
            .shadow(color: .black.opacity(0.75), radius: 1.5)
        }
        .frame(width: 28, height: 28)
        .contentShape(Rectangle())
        .position(point)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if dragStartCrop == nil {
                        dragStartCrop = cropRect
                        activeHandle = handle
                    }
                    guard let start = dragStartCrop else { return }
                    applyCornerDrag(handle: handle, start: start, translation: value.translation, imgRect: imgRect)
                }
                .onEnded { _ in
                    dragStartCrop = nil
                    activeHandle = nil
                }
        )
    }

    @ViewBuilder
    private func edgeHandle(at point: CGPoint, horizontal: Bool, handle: Handle, imgRect: CGRect) -> some View {
        ZStack {
            Capsule()
                .fill(Color.white)
                .frame(width: horizontal ? 22 : 3.5, height: horizontal ? 3.5 : 22)
                .shadow(color: .black.opacity(0.75), radius: 1.5)
        }
        .frame(width: 28, height: 28)
        .contentShape(Rectangle())
        .position(point)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    if dragStartCrop == nil {
                        dragStartCrop = cropRect
                        activeHandle = handle
                    }
                    guard let start = dragStartCrop else { return }
                    applyEdgeDrag(handle: handle, start: start, translation: value.translation, imgRect: imgRect)
                }
                .onEnded { _ in
                    dragStartCrop = nil
                    activeHandle = nil
                }
        )
    }

    // MARK: - Resize Math

    private func targetAspectRatio() -> Double? {
        switch aspectRatio {
        case .free: return nil
        case .original: return Double(rotatedAspect)
        default: return aspectRatio.fixedRatio
        }
    }

    private func lockedMinWidth(normRatio: CGFloat, maxFitW: CGFloat, minSize: CGFloat) -> CGFloat {
        let desiredMinW: CGFloat
        if normRatio >= 1.0 {
            desiredMinW = max(minSize, min(0.5, minSize * normRatio))
        } else {
            desiredMinW = min(minSize, 0.5 * normRatio)
        }
        return min(maxFitW, max(0.01, desiredMinW))
    }

    private func applyCornerDrag(handle: Handle, start: CGRect, translation: CGSize, imgRect: CGRect) {
        let dx = translation.width / max(1, imgRect.width)
        let dy = translation.height / max(1, imgRect.height)
        let minSize: CGFloat = 0.08

        let isLeft = (handle == .topLeft || handle == .bottomLeft)
        let isTop = (handle == .topLeft || handle == .topRight)

        // Anchor is the opposite corner
        let anchorX = isLeft ? start.maxX : start.minX
        let anchorY = isTop ? start.maxY : start.minY
        let availW = isLeft ? anchorX : (1.0 - anchorX)
        let availH = isTop ? anchorY : (1.0 - anchorY)

        var w = isLeft ? (start.width - dx) : (start.width + dx)
        var h = isTop ? (start.height - dy) : (start.height + dy)

        if let ratio = targetAspectRatio() {
            let normRatio = CGFloat(ratio / Double(rotatedAspect))
            let maxFitW = min(availW, availH * normRatio)
            let effMinW = lockedMinWidth(normRatio: normRatio, maxFitW: maxFitW, minSize: minSize)

            // Drive size by whichever axis moved further proportionally
            if abs(dx) >= abs(dy) * normRatio {
                w = max(effMinW, min(maxFitW, w))
            } else {
                let targetH = max(effMinW / normRatio, min(maxFitW / normRatio, h))
                w = max(effMinW, min(maxFitW, targetH * normRatio))
            }
            h = w / normRatio
        } else {
            w = max(minSize, min(availW, w))
            h = max(minSize, min(availH, h))
        }

        let x = isLeft ? (anchorX - w) : anchorX
        let y = isTop ? (anchorY - h) : anchorY
        cropRect = CGRect(x: max(0, x), y: max(0, y), width: w, height: h)
    }

    private func applyEdgeDrag(handle: Handle, start: CGRect, translation: CGSize, imgRect: CGRect) {
        let dx = translation.width / max(1, imgRect.width)
        let dy = translation.height / max(1, imgRect.height)
        let minSize: CGFloat = 0.08

        if let ratio = targetAspectRatio() {
            let normRatio = CGFloat(ratio / Double(rotatedAspect))

            switch handle {
            case .left, .right:
                let isLeft = (handle == .left)
                let anchorX = isLeft ? start.maxX : start.minX
                let availW = isLeft ? anchorX : (1.0 - anchorX)
                let midY = start.midY
                let maxHalfH = min(midY, 1.0 - midY)
                let maxFitW = min(availW, maxHalfH * 2.0 * normRatio)
                let effMinW = lockedMinWidth(normRatio: normRatio, maxFitW: maxFitW, minSize: minSize)
                var w = isLeft ? (start.width - dx) : (start.width + dx)
                w = max(effMinW, min(maxFitW, w))
                let h = w / normRatio
                let x = isLeft ? (anchorX - w) : anchorX
                let y = midY - h * 0.5
                cropRect = CGRect(x: max(0, x), y: max(0, y), width: w, height: h)

            case .top, .bottom:
                let isTop = (handle == .top)
                let anchorY = isTop ? start.maxY : start.minY
                let availH = isTop ? anchorY : (1.0 - anchorY)
                let midX = start.midX
                let maxHalfW = min(midX, 1.0 - midX)
                let maxFitH = min(availH, (maxHalfW * 2.0) / normRatio)
                let maxFitW = maxFitH * normRatio
                let effMinH = lockedMinWidth(normRatio: normRatio, maxFitW: maxFitW, minSize: minSize) / normRatio
                var h = isTop ? (start.height - dy) : (start.height + dy)
                h = max(effMinH, min(maxFitH, h))
                let w = h * normRatio
                let x = midX - w * 0.5
                let y = isTop ? (anchorY - h) : anchorY
                cropRect = CGRect(x: max(0, x), y: max(0, y), width: w, height: h)

            default:
                break
            }
            return
        }

        var x = start.origin.x
        var y = start.origin.y
        var w = start.width
        var h = start.height

        switch handle {
        case .left:
            let newX = max(0, min(start.maxX - minSize, start.origin.x + dx))
            w = start.maxX - newX
            x = newX
        case .right:
            w = max(minSize, min(1.0 - start.origin.x, start.width + dx))
        case .top:
            let newY = max(0, min(start.maxY - minSize, start.origin.y + dy))
            h = start.maxY - newY
            y = newY
        case .bottom:
            h = max(minSize, min(1.0 - start.origin.y, start.height + dy))
        default:
            break
        }
        cropRect = CGRect(x: x, y: y, width: w, height: h)
    }
}

// MARK: - Straighten Calibration Grid Overlay (3×3 + 6×6)

struct StraightenGridOverlay: View {
    let textureWidth: Int
    let textureHeight: Int
    let degrees: Float

    private func imageRect(in container: CGSize) -> CGRect {
        let texAspect = max(0.01, CGFloat(textureWidth) / max(1, CGFloat(textureHeight)))
        let containerAspect = container.width / max(1, container.height)
        if texAspect > containerAspect {
            let w = container.width
            let h = w / texAspect
            return CGRect(x: 0, y: (container.height - h) / 2, width: w, height: h)
        } else {
            let h = container.height
            let w = h * texAspect
            return CGRect(x: (container.width - w) / 2, y: 0, width: w, height: h)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let rect = imageRect(in: geo.size)
            ZStack {
                // 6x6 subtle calibration sub-grid
                Path { p in
                    for i in 1...5 where i != 2 && i != 4 {
                        let fx = rect.minX + rect.width * CGFloat(i) / 6.0
                        let fy = rect.minY + rect.height * CGFloat(i) / 6.0
                        p.move(to: CGPoint(x: fx, y: rect.minY))
                        p.addLine(to: CGPoint(x: fx, y: rect.maxY))
                        p.move(to: CGPoint(x: rect.minX, y: fy))
                        p.addLine(to: CGPoint(x: rect.maxX, y: fy))
                    }
                }
                .stroke(Color.white.opacity(0.22), lineWidth: 0.5)

                // 3x3 primary nine-grid lines
                Path { p in
                    for i in 1...2 {
                        let fx = rect.minX + rect.width * CGFloat(i) / 3.0
                        let fy = rect.minY + rect.height * CGFloat(i) / 3.0
                        p.move(to: CGPoint(x: fx, y: rect.minY))
                        p.addLine(to: CGPoint(x: fx, y: rect.maxY))
                        p.move(to: CGPoint(x: rect.minX, y: fy))
                        p.addLine(to: CGPoint(x: rect.maxX, y: fy))
                    }
                }
                .stroke(Color.white.opacity(0.68), lineWidth: 1.0)
                .shadow(color: .black.opacity(0.65), radius: 1.5)

                // Center crosshair
                Path { p in
                    let cx = rect.midX
                    let cy = rect.midY
                    p.move(to: CGPoint(x: cx - 12, y: cy))
                    p.addLine(to: CGPoint(x: cx + 12, y: cy))
                    p.move(to: CGPoint(x: cx, y: cy - 12))
                    p.addLine(to: CGPoint(x: cx, y: cy + 12))
                }
                .stroke(DarkroomTheme.safelightAmber.opacity(0.88), lineWidth: 1.2)
                .shadow(color: .black.opacity(0.6), radius: 1)

                // Angle pill
                Text(String(format: "%+.1f°", degrees))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundStyle(DarkroomTheme.safelightAmber)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(DarkroomTheme.obsidianBg.opacity(0.86), in: Capsule())
                    .overlay(Capsule().stroke(DarkroomTheme.safelightAmber.opacity(0.45), lineWidth: 1))
                    .position(x: rect.midX, y: rect.minY + 24)
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Window-Scoped Return / Escape Keyboard Monitor for Active Crop Session

private struct CropKeyboardMonitorView: NSViewRepresentable {
    let onCommit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCommit: onCommit, onCancel: onCancel)
    }

    func makeNSView(context: Context) -> PassThroughNSView {
        let view = PassThroughNSView()
        context.coordinator.hostView = view
        context.coordinator.installIfNeeded()
        return view
    }

    func updateNSView(_ nsView: PassThroughNSView, context: Context) {
        context.coordinator.hostView = nsView
        context.coordinator.onCommit = onCommit
        context.coordinator.onCancel = onCancel
        context.coordinator.installIfNeeded()
    }

    static func dismantleNSView(_ nsView: PassThroughNSView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    final class PassThroughNSView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    @MainActor
    final class Coordinator {
        weak var hostView: NSView?
        var onCommit: () -> Void
        var onCancel: () -> Void
        private var monitor: Any?

        init(onCommit: @escaping () -> Void, onCancel: @escaping () -> Void) {
            self.onCommit = onCommit
            self.onCancel = onCancel
        }

        func installIfNeeded() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self,
                      let view = self.hostView,
                      let win = view.window,
                      event.window === win,
                      win.isKeyWindow,
                      win.attachedSheet == nil,
                      NSApp.modalWindow == nil else {
                    return event
                }
                if win.firstResponder is NSText {
                    return event
                }
                let modifiers = event.modifierFlags.intersection([.command, .control, .option])
                guard modifiers.isEmpty else { return event }

                switch event.keyCode {
                case 36, 76: // Return or Numpad Enter
                    self.onCommit()
                    return nil
                case 53: // Escape
                    self.onCancel()
                    return nil
                default:
                    return event
                }
            }
        }

        func teardown() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}
