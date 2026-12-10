#!/usr/bin/env swift
import Foundation
import CoreGraphics
import ImageIO
import simd

struct StockSpec {
    let id: String
    let relPath: String
    let isBW: Bool
}

let stocks: [StockSpec] = [
    StockSpec(id: "portra400", relPath: "Color/Kodak/Kodak Portra 400 2.png", isBW: false),
    StockSpec(id: "portra160", relPath: "Color/Kodak/Kodak Portra 160 2.png", isBW: false),
    StockSpec(id: "portra800", relPath: "Color/Kodak/Kodak Portra 800 2.png", isBW: false),
    StockSpec(id: "portra400NC", relPath: "Color/Kodak/Kodak Portra 400 NC 2.png", isBW: false),
    StockSpec(id: "portra400VC", relPath: "Color/Kodak/Kodak Portra 400 VC 2.png", isBW: false),
    StockSpec(id: "ektar100", relPath: "Color/Kodak/Kodak Ektar 100.png", isBW: false),
    StockSpec(id: "ektachrome100", relPath: "Color/Kodak/Kodak Ektachrome 100 VS.png", isBW: false),
    StockSpec(id: "elitechrome200", relPath: "Color/Kodak/Kodak Elite Chrome 200.png", isBW: false),
    StockSpec(id: "kodachrome64", relPath: "Color/Kodak/Kodak Kodachrome 64.png", isBW: false),
    StockSpec(id: "kodachrome25", relPath: "Color/Kodak/Kodak Kodachrome 25.png", isBW: false),
    StockSpec(id: "trix400", relPath: "Black-and-White/Kodak/Kodak TRI-X 400 2.png", isBW: true),
    StockSpec(id: "tmax400", relPath: "Black-and-White/Kodak/Kodak T-Max 400.png", isBW: true),
    StockSpec(id: "tmax100", relPath: "Black-and-White/Kodak/Kodak T-Max 100.png", isBW: true),
    StockSpec(id: "tmax3200", relPath: "Black-and-White/Kodak/Kodak TMAX 3200 2.png", isBW: true),

    StockSpec(id: "pro400h", relPath: "Color/Fuji/Fuji 400H 2.png", isBW: false),
    StockSpec(id: "fuji160c", relPath: "Color/Fuji/Fuji 160C 2.png", isBW: false),
    StockSpec(id: "fuji800z", relPath: "Color/Fuji/Fuji 800Z 2.png", isBW: false),
    StockSpec(id: "superiaReala100", relPath: "Color/Fuji/Fuji Superia Reala 100.png", isBW: false),
    StockSpec(id: "superia400", relPath: "Color/Fuji/Fuji Superia 400 2.png", isBW: false),
    StockSpec(id: "superia1600", relPath: "Color/Fuji/Fuji Superia 1600 2.png", isBW: false),
    StockSpec(id: "velvia50", relPath: "Color/Fuji/Fuji Velvia 50.png", isBW: false),
    StockSpec(id: "provia100f", relPath: "Color/Fuji/Fuji Provia 100F.png", isBW: false),
    StockSpec(id: "provia400x", relPath: "Color/Fuji/Fuji Provia 400X.png", isBW: false),
    StockSpec(id: "astia100f", relPath: "Color/Fuji/Fuji Astia 100F.png", isBW: false),
    StockSpec(id: "sensia100", relPath: "Color/Fuji/Fuji Sensia 100.png", isBW: false),
    StockSpec(id: "fp100c", relPath: "Color/Fuji/Fuji FP-100c 3.png", isBW: false),
    StockSpec(id: "acros100", relPath: "Black-and-White/Fuji/Fuji Neopan Acros 100.png", isBW: true),
    StockSpec(id: "neopan1600", relPath: "Black-and-White/Fuji/Fuji Neopan 1600 2.png", isBW: true),
    StockSpec(id: "fp3000b", relPath: "Black-and-White/Fuji/Fuji FP-3000b 3.png", isBW: true),

    StockSpec(id: "ilfordHP5", relPath: "Black-and-White/Ilford/Ilford HP5 Plus 400.png", isBW: true),
    StockSpec(id: "ilfordFP4", relPath: "Black-and-White/Ilford/Ilford FP4 Plus 125.png", isBW: true),
    StockSpec(id: "ilfordDelta400", relPath: "Black-and-White/Ilford/Ilford Delta 400.png", isBW: true),
    StockSpec(id: "ilfordDelta100", relPath: "Black-and-White/Ilford/Ilford Delta 100.png", isBW: true),
    StockSpec(id: "ilfordDelta3200", relPath: "Black-and-White/Ilford/Ilford Delta 3200 2.png", isBW: true),
    StockSpec(id: "ilfordPanF50", relPath: "Black-and-White/Ilford/Ilford Pan F Plus 50.png", isBW: true),

    StockSpec(id: "agfavista200", relPath: "Color/Agfa/Agfa Vista 200.png", isBW: false),
    StockSpec(id: "agfaPrecisa100", relPath: "Color/Agfa/Agfa Precisa 100.png", isBW: false),
    StockSpec(id: "agfaUltra100", relPath: "Color/Agfa/Agfa Ultra Color 100.png", isBW: false),
    StockSpec(id: "agfaAPX100", relPath: "Black-and-White/Agfa/Agfa APX 100.png", isBW: true),

    StockSpec(id: "polaroid690", relPath: "Color/Polaroid/Polaroid 690 Warm 3.png", isBW: false),
    StockSpec(id: "polaroid669", relPath: "Color/Polaroid/Polaroid 669 3.png", isBW: false),
    StockSpec(id: "polaroidPX680", relPath: "Color/Polaroid/Polaroid PX-680 3.png", isBW: false),

    StockSpec(id: "rolleiRetro80s", relPath: "Black-and-White/Rollei/Rollei Retro 80s.png", isBW: true),
    StockSpec(id: "rolleiIR400", relPath: "Black-and-White/Rollei/Rollei IR 400.png", isBW: true),

    StockSpec(id: "lomoXPro200", relPath: "Color/Lomography/Lomography X-Pro Slide 200.png", isBW: false),
    StockSpec(id: "lomoRedscale100", relPath: "Color/Lomography/Lomography Redscale 100.png", isBW: false)
]

let rootDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let haldDir = rootDir.appendingPathComponent("HaldCLUT")
let outDir = rootDir.appendingPathComponent("Sources/DarkroomCore/Resources/FilmLUTs")
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let targetSize = 48
let cs = CGColorSpace(name: CGColorSpace.sRGB)!

for stock in stocks {
    let srcURL = haldDir.appendingPathComponent(stock.relPath)
    guard let src = CGImageSourceCreateWithURL(srcURL as CFURL, nil),
          let cgImg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fatalError("Failed to load \(srcURL.path)")
    }
    let width = cgImg.width
    let level = Int(round(pow(Double(width), 1.0 / 3.0)))
    let cubeSize = level * level
    precondition(level * level * level == width && cgImg.height == width)

    var rgba = [UInt8](repeating: 0, count: width * width * 4)
    let ctx = CGContext(data: &rgba, width: width, height: width, bitsPerComponent: 8, bytesPerRow: width * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(cgImg, in: CGRect(x: 0, y: 0, width: width, height: width))

    @inline(__always)
    func sampleSrc(_ r: Int, _ g: Int, _ b: Int) -> SIMD3<Float> {
        let idx = (r + g * cubeSize + b * cubeSize * cubeSize) * 4
        return SIMD3<Float>(Float(rgba[idx]) / 255.0, Float(rgba[idx + 1]) / 255.0, Float(rgba[idx + 2]) / 255.0)
    }

    var bytes = Data()
    bytes.reserveCapacity(8 + targetSize * targetSize * targetSize * 6)
    bytes.append(contentsOf: [0x44, 0x4C, 0x55, 0x54]) // "DLUT"
    var sz = UInt16(targetSize).littleEndian
    var flags = UInt16(0).littleEndian
    withUnsafeBytes(of: &sz) { bytes.append(contentsOf: $0) }
    withUnsafeBytes(of: &flags) { bytes.append(contentsOf: $0) }

    let srcMax = Float(cubeSize - 1)
    let dstMax = Float(targetSize - 1)

    for bz in 0..<targetSize {
        let fb = (Float(bz) / dstMax) * srcMax
        let b0 = min(cubeSize - 1, Int(fb)), b1 = min(cubeSize - 1, b0 + 1)
        let tb = fb - Float(b0)
        for gy in 0..<targetSize {
            let fg = (Float(gy) / dstMax) * srcMax
            let g0 = min(cubeSize - 1, Int(fg)), g1 = min(cubeSize - 1, g0 + 1)
            let tg = fg - Float(g0)
            for rx in 0..<targetSize {
                let fr = (Float(rx) / dstMax) * srcMax
                let r0 = min(cubeSize - 1, Int(fr)), r1 = min(cubeSize - 1, r0 + 1)
                let tr = fr - Float(r0)

                let c00 = sampleSrc(r0, g0, b0) + (sampleSrc(r1, g0, b0) - sampleSrc(r0, g0, b0)) * tr
                let c10 = sampleSrc(r0, g1, b0) + (sampleSrc(r1, g1, b0) - sampleSrc(r0, g1, b0)) * tr
                let c01 = sampleSrc(r0, g0, b1) + (sampleSrc(r1, g0, b1) - sampleSrc(r0, g0, b1)) * tr
                let c11 = sampleSrc(r0, g1, b1) + (sampleSrc(r1, g1, b1) - sampleSrc(r0, g1, b1)) * tr
                let c0 = c00 + (c10 - c00) * tg
                let c1 = c01 + (c11 - c01) * tg
                var c = c0 + (c1 - c0) * tb

                if stock.isBW {
                    let y = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
                    c = SIMD3<Float>(y, y, y)
                }

                var ur = UInt16(max(0, min(65535, (c.x * 65535.0).rounded()))).littleEndian
                var ug = UInt16(max(0, min(65535, (c.y * 65535.0).rounded()))).littleEndian
                var ub = UInt16(max(0, min(65535, (c.z * 65535.0).rounded()))).littleEndian
                withUnsafeBytes(of: &ur) { bytes.append(contentsOf: $0) }
                withUnsafeBytes(of: &ug) { bytes.append(contentsOf: $0) }
                withUnsafeBytes(of: &ub) { bytes.append(contentsOf: $0) }
            }
        }
    }

    let outURL = outDir.appendingPathComponent("\(stock.id).dlut")
    try bytes.write(to: outURL, options: .atomic)
}

print("Baked \(stocks.count) .dlut files into \(outDir.path)")
