import SwiftUI
import DarkroomCore

enum CurveChannel: String, CaseIterable, Identifiable {
    case master = "RGB"
    case red = "R"
    case green = "G"
    case blue = "B"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .master: return DarkroomTheme.safelightAmber
        case .red: return Color(red: 0.90, green: 0.34, blue: 0.30)
        case .green: return Color(red: 0.36, green: 0.78, blue: 0.48)
        case .blue: return Color(red: 0.34, green: 0.62, blue: 0.94)
        }
    }
}

struct CurveEditorView: View {
    @Binding var curves: ToneCurves
    @ObservedObject var settings: AppSettings
    @State private var selectedChannel: CurveChannel = .master
    @State private var activePointID: UUID?

    private let size: CGFloat = 240

    private var currentPoints: [CurvePoint] {
        switch selectedChannel {
        case .master: return curves.master
        case .red: return curves.red
        case .green: return curves.green
        case .blue: return curves.blue
        }
    }

    private func setPoints(_ newPoints: [CurvePoint]) {
        let sorted = newPoints.sorted { $0.x < $1.x }
        switch selectedChannel {
        case .master: curves.master = sorted
        case .red: curves.red = sorted
        case .green: curves.green = sorted
        case .blue: curves.blue = sorted
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Picker("Channel", selection: $selectedChannel) {
                    ForEach(CurveChannel.allCases) { ch in
                        Text(ch.rawValue).tag(ch)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Button(settings.t(.reset)) {
                    setPoints([CurvePoint(x: 0, y: 0), CurvePoint(x: 1, y: 1)])
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(DarkroomTheme.warmStone)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(DarkroomTheme.obsidianBg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(DarkroomTheme.hairline, lineWidth: 1)
                    )

                Canvas { ctx, canvasSize in
                    let w = canvasSize.width
                    let h = canvasSize.height

                    // 4x4 grid
                    var gridPath = Path()
                    for i in 1...3 {
                        let f = CGFloat(i) / 4.0
                        gridPath.move(to: CGPoint(x: w * f, y: 0))
                        gridPath.addLine(to: CGPoint(x: w * f, y: h))
                        gridPath.move(to: CGPoint(x: 0, y: h * f))
                        gridPath.addLine(to: CGPoint(x: w, y: h * f))
                    }
                    ctx.stroke(gridPath, with: .color(.white.opacity(0.06)), lineWidth: 1)

                    // Diagonal reference
                    var diag = Path()
                    diag.move(to: CGPoint(x: 0, y: h))
                    diag.addLine(to: CGPoint(x: w, y: 0))
                    ctx.stroke(diag, with: .color(.white.opacity(0.14)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    // Spline curve
                    let pts = currentPoints
                    var curvePath = Path()
                    let samples = 80
                    for i in 0...samples {
                        let x = Float(i) / Float(samples)
                        let y = SplineCurve.evaluate(points: pts, at: x)
                        let pt = CGPoint(x: CGFloat(x) * w, y: (1.0 - CGFloat(y)) * h)
                        if i == 0 {
                            curvePath.move(to: pt)
                        } else {
                            curvePath.addLine(to: pt)
                        }
                    }
                    ctx.stroke(curvePath, with: .color(selectedChannel.color), lineWidth: 2)

                    // Control points
                    for p in pts {
                        let cx = CGFloat(p.x) * w
                        let cy = (1.0 - CGFloat(p.y)) * h
                        let rect = CGRect(x: cx - 4.5, y: cy - 4.5, width: 9, height: 9)
                        ctx.fill(Path(ellipseIn: rect), with: .color(selectedChannel.color))
                        ctx.stroke(Path(ellipseIn: rect), with: .color(DarkroomTheme.obsidianBg), lineWidth: 1.5)
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let nx = Float(max(0, min(1, value.location.x / size)))
                            let ny = Float(max(0, min(1, 1.0 - value.location.y / size)))
                            var pts = currentPoints

                            if activePointID == nil {
                                if let nearest = pts.min(by: {
                                    hypot($0.x - nx, $0.y - ny) < hypot($1.x - nx, $1.y - ny)
                                }), hypot(nearest.x - nx, nearest.y - ny) < 0.06 {
                                    activePointID = nearest.id
                                } else {
                                    let newPt = CurvePoint(x: nx, y: ny)
                                    pts.append(newPt)
                                    activePointID = newPt.id
                                }
                            }

                            if let id = activePointID, let idx = pts.firstIndex(where: { $0.id == id }) {
                                let sorted = pts.sorted { $0.x < $1.x }
                                let isFirst = sorted.first?.id == id
                                let isLast = sorted.last?.id == id
                                if isFirst {
                                    pts[idx].x = min(0.95, nx)
                                } else if isLast {
                                    pts[idx].x = max(0.05, nx)
                                } else {
                                    pts[idx].x = nx
                                }
                                pts[idx].y = ny
                                setPoints(pts)
                            }
                        }
                        .onEnded { _ in
                            activePointID = nil
                        }
                )
                .onTapGesture(count: 2) { location in
                    let nx = Float(location.x / size)
                    let ny = Float(1.0 - location.y / size)
                    var pts = currentPoints.sorted { $0.x < $1.x }
                    guard pts.count > 2 else { return }
                    if let idx = pts.enumerated().dropFirst().dropLast().min(by: {
                        hypot($0.element.x - nx, $0.element.y - ny) < hypot($1.element.x - nx, $1.element.y - ny)
                    })?.offset, hypot(pts[idx].x - nx, pts[idx].y - ny) < 0.08 {
                        pts.remove(at: idx)
                        setPoints(pts)
                    }
                }
            }
            .frame(width: size, height: size)

            Text(settings.t(.curveHint))
                .font(.caption2)
                .foregroundStyle(DarkroomTheme.warmStone)
        }
    }
}
