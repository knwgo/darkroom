import SwiftUI
import DarkroomCore

struct HistogramView: View {
    let data: HistogramData?

    var body: some View {
        let hist = data ?? .empty
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 8)
                .fill(DarkroomTheme.recessBg)

            Canvas { ctx, size in
                let w = size.width
                let h = size.height

                // Quarter vertical guides + subtle mid-height horizontal guide
                var grid = Path()
                for i in 1...3 {
                    let x = w * CGFloat(i) / 4.0
                    grid.move(to: CGPoint(x: x, y: 0))
                    grid.addLine(to: CGPoint(x: x, y: h))
                }
                grid.move(to: CGPoint(x: 0, y: h * 0.5))
                grid.addLine(to: CGPoint(x: w, y: h * 0.5))
                ctx.stroke(grid, with: .color(.white.opacity(0.04)), lineWidth: 0.75)

                drawChannel(
                    hist.luma,
                    color: DarkroomTheme.paperIvory.opacity(0.11),
                    strokeColor: DarkroomTheme.paperIvory.opacity(0.42),
                    lineWidth: 0.85,
                    in: ctx,
                    size: size
                )
                drawChannel(
                    hist.blue,
                    color: Color(red: 0.34, green: 0.60, blue: 0.95).opacity(0.18),
                    strokeColor: Color(red: 0.40, green: 0.66, blue: 0.98).opacity(0.76),
                    lineWidth: 1.0,
                    in: ctx,
                    size: size
                )
                drawChannel(
                    hist.green,
                    color: Color(red: 0.30, green: 0.80, blue: 0.48).opacity(0.16),
                    strokeColor: Color(red: 0.34, green: 0.84, blue: 0.52).opacity(0.74),
                    lineWidth: 1.0,
                    in: ctx,
                    size: size
                )
                drawChannel(
                    hist.red,
                    color: Color(red: 0.92, green: 0.34, blue: 0.32).opacity(0.18),
                    strokeColor: Color(red: 0.94, green: 0.38, blue: 0.36).opacity(0.78),
                    lineWidth: 1.0,
                    in: ctx,
                    size: size
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // Shadow / Highlight Clipping Indicators
            HStack {
                Circle()
                    .fill(hist.shadowClipped ? DarkroomTheme.safelightAmber : Color.white.opacity(0.10))
                    .frame(width: 4.5, height: 4.5)
                    .shadow(color: hist.shadowClipped ? DarkroomTheme.safelightAmber.opacity(0.6) : .clear, radius: 3)
                Spacer()
                Circle()
                    .fill(hist.highlightClipped ? DarkroomTheme.safelightCrimson : Color.white.opacity(0.10))
                    .frame(width: 4.5, height: 4.5)
                    .shadow(color: hist.highlightClipped ? DarkroomTheme.safelightCrimson.opacity(0.6) : .clear, radius: 3)
            }
            .padding(7)
        }
        .frame(height: 64)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.white.opacity(0.05), lineWidth: 0.75)
        )
    }

    private func smoothInterior(_ values: [Float]) -> [Float] {
        let n = values.count
        guard n >= 4 else { return values }
        var out = values
        for i in 1..<(n - 1) {
            out[i] = values[i - 1] * 0.18 + values[i] * 0.64 + values[i + 1] * 0.18
        }
        return out
    }

    private func drawChannel(
        _ values: [Float],
        color: Color,
        strokeColor: Color? = nil,
        lineWidth: CGFloat = 1.0,
        in ctx: GraphicsContext,
        size: CGSize
    ) {
        guard values.count >= 2 else { return }
        let smoothed = smoothInterior(values)
        let w = size.width
        let h = size.height
        let step = w / CGFloat(smoothed.count - 1)

        var area = Path()
        area.move(to: CGPoint(x: 0, y: h))
        for (i, v) in smoothed.enumerated() {
            let x = CGFloat(i) * step
            let y = h - CGFloat(max(0, min(1, v))) * (h - 6)
            area.addLine(to: CGPoint(x: x, y: y))
        }
        area.addLine(to: CGPoint(x: w, y: h))
        area.closeSubpath()
        ctx.fill(area, with: .color(color))

        if let strokeColor = strokeColor {
            var line = Path()
            for (i, v) in smoothed.enumerated() {
                let x = CGFloat(i) * step
                let y = h - CGFloat(max(0, min(1, v))) * (h - 6)
                if i == 0 {
                    line.move(to: CGPoint(x: x, y: y))
                } else {
                    line.addLine(to: CGPoint(x: x, y: y))
                }
            }
            ctx.stroke(line, with: .color(strokeColor), lineWidth: lineWidth)
        }
    }
}
