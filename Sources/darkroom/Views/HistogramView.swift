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

                // Quarter vertical guides
                var grid = Path()
                for i in 1...3 {
                    let x = w * CGFloat(i) / 4.0
                    grid.move(to: CGPoint(x: x, y: 0))
                    grid.addLine(to: CGPoint(x: x, y: h))
                }
                ctx.stroke(grid, with: .color(.white.opacity(0.04)), lineWidth: 0.75)

                drawChannel(hist.red, color: Color(red: 0.90, green: 0.30, blue: 0.28).opacity(0.28), in: ctx, size: size)
                drawChannel(hist.green, color: Color(red: 0.30, green: 0.78, blue: 0.45).opacity(0.26), in: ctx, size: size)
                drawChannel(hist.blue, color: Color(red: 0.32, green: 0.58, blue: 0.92).opacity(0.28), in: ctx, size: size)
                drawChannel(
                    hist.luma,
                    color: DarkroomTheme.paperIvory.opacity(0.18),
                    strokeColor: DarkroomTheme.paperIvory.opacity(0.62),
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
        .frame(height: 54)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.white.opacity(0.05), lineWidth: 0.75)
        )
    }

    private func drawChannel(
        _ values: [Float],
        color: Color,
        strokeColor: Color? = nil,
        in ctx: GraphicsContext,
        size: CGSize
    ) {
        guard values.count >= 2 else { return }
        let w = size.width
        let h = size.height
        let step = w / CGFloat(values.count - 1)

        var area = Path()
        area.move(to: CGPoint(x: 0, y: h))
        for (i, v) in values.enumerated() {
            let x = CGFloat(i) * step
            let y = h - CGFloat(max(0, min(1, v))) * (h - 5)
            area.addLine(to: CGPoint(x: x, y: y))
        }
        area.addLine(to: CGPoint(x: w, y: h))
        area.closeSubpath()
        ctx.fill(area, with: .color(color))

        if let strokeColor = strokeColor {
            var line = Path()
            for (i, v) in values.enumerated() {
                let x = CGFloat(i) * step
                let y = h - CGFloat(max(0, min(1, v))) * (h - 5)
                if i == 0 {
                    line.move(to: CGPoint(x: x, y: y))
                } else {
                    line.addLine(to: CGPoint(x: x, y: y))
                }
            }
            ctx.stroke(line, with: .color(strokeColor), lineWidth: 1)
        }
    }
}
