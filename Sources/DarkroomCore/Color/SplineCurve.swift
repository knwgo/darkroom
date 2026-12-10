import Foundation
import simd

public enum SplineCurve {
    /// Evaluates a Fritsch-Carlson monotone cubic spline at `x` in `[0, 1]`.
    public static func evaluate(points: [CurvePoint], at x: Float) -> Float {
        let sorted = points.sorted { $0.x < $1.x }
        guard !sorted.isEmpty else { return max(0, min(1, x)) }
        if sorted.count == 1 {
            return max(0, min(1, sorted[0].y))
        }
        if x <= sorted.first!.x {
            return max(0, min(1, sorted.first!.y))
        }
        if x >= sorted.last!.x {
            return max(0, min(1, sorted.last!.y))
        }

        let n = sorted.count
        if n == 2 {
            let dx = sorted[1].x - sorted[0].x
            if dx <= 1e-6 { return sorted[0].y }
            let t = (x - sorted[0].x) / dx
            return max(0, min(1, sorted[0].y + t * (sorted[1].y - sorted[0].y)))
        }

        // Compute secant slopes
        var dx = [Float](repeating: 0, count: n - 1)
        var delta = [Float](repeating: 0, count: n - 1)
        for i in 0..<(n - 1) {
            dx[i] = max(1e-6, sorted[i + 1].x - sorted[i].x)
            delta[i] = (sorted[i + 1].y - sorted[i].y) / dx[i]
        }

        // Initial tangents
        var m = [Float](repeating: 0, count: n)
        m[0] = delta[0]
        m[n - 1] = delta[n - 2]
        for i in 1..<(n - 1) {
            if delta[i - 1] * delta[i] <= 0 {
                m[i] = 0
            } else {
                m[i] = 0.5 * (delta[i - 1] + delta[i])
            }
        }

        // Fritsch-Carlson monotonicity clamp
        for i in 0..<(n - 1) {
            if abs(delta[i]) < 1e-6 {
                m[i] = 0
                m[i + 1] = 0
            } else {
                let alpha = m[i] / delta[i]
                let beta = m[i + 1] / delta[i]
                let sq = alpha * alpha + beta * beta
                if sq > 9.0 {
                    let tau = 3.0 / sqrt(sq)
                    m[i] = tau * alpha * delta[i]
                    m[i + 1] = tau * beta * delta[i]
                }
            }
        }

        // Find segment
        var seg = 0
        for i in 0..<(n - 1) {
            if x >= sorted[i].x && x <= sorted[i + 1].x {
                seg = i
                break
            }
        }

        let h = dx[seg]
        let t = (x - sorted[seg].x) / h
        let t2 = t * t
        let t3 = t2 * t

        let h00 = 2 * t3 - 3 * t2 + 1
        let h10 = t3 - 2 * t2 + t
        let h01 = -2 * t3 + 3 * t2
        let h11 = t3 - t2

        let y = h00 * sorted[seg].y + h10 * h * m[seg] + h01 * sorted[seg + 1].y + h11 * h * m[seg + 1]
        return max(0, min(1, y))
    }

    /// Bakes ToneCurves into a 1D RGBA32F lookup table (`x=R, y=G, z=B, w=Master`).
    public static func bake(curves: ToneCurves, resolution: Int = 1024) -> [SIMD4<Float>] {
        let count = max(2, resolution)
        var table = [SIMD4<Float>]()
        table.reserveCapacity(count)
        let denom = Float(count - 1)
        for i in 0..<count {
            let x = Float(i) / denom
            let r = evaluate(points: curves.red, at: x)
            let g = evaluate(points: curves.green, at: x)
            let b = evaluate(points: curves.blue, at: x)
            let w = evaluate(points: curves.master, at: x)
            table.append(SIMD4<Float>(r, g, b, w))
        }
        return table
    }
}
