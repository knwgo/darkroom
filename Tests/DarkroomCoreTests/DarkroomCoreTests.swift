import XCTest
import CoreGraphics
import ImageIO
import Metal
@testable import DarkroomCore

final class DarkroomCoreTests: XCTestCase {

    func testSupportedRAWExtensions() {
        let valid = ["photo.NEF", "shot.nef", "sony.ARW", "canon.CR3", "leica.DNG", "fuji.RAF"]
        for name in valid {
            XCTAssertTrue(RAWLoader.isSupportedRAW(url: URL(fileURLWithPath: "/tmp/\(name)")), "\(name) should be accepted")
        }

        let invalid = ["photo.jpg", "image.PNG", "live.heic", "scan.tiff", "noext"]
        for name in invalid {
            XCTAssertFalse(RAWLoader.isSupportedRAW(url: URL(fileURLWithPath: "/tmp/\(name)")), "\(name) should be rejected")
        }
    }

    func testSplineCurveIdentityAndMonotonicity() {
        let identity = [CurvePoint(x: 0, y: 0), CurvePoint(x: 1, y: 1)]
        for i in 0...10 {
            let x = Float(i) / 10.0
            XCTAssertEqual(SplineCurve.evaluate(points: identity, at: x), x, accuracy: 1e-5)
        }

        let sCurve = [
            CurvePoint(x: 0.0, y: 0.0),
            CurvePoint(x: 0.25, y: 0.18),
            CurvePoint(x: 0.75, y: 0.84),
            CurvePoint(x: 1.0, y: 1.0)
        ]
        XCTAssertEqual(SplineCurve.evaluate(points: sCurve, at: 0.0), 0.0, accuracy: 1e-5)
        XCTAssertEqual(SplineCurve.evaluate(points: sCurve, at: 1.0), 1.0, accuracy: 1e-5)

        var prev: Float = -1.0
        for i in 0...100 {
            let x = Float(i) / 100.0
            let y = SplineCurve.evaluate(points: sCurve, at: x)
            XCTAssertGreaterThanOrEqual(y, prev - 1e-5, "S-curve must remain monotonic at x=\(x)")
            prev = y
        }
    }

    func testCube3DAnd1DParsing() throws {
        // Synthetic 2x2x2 3D .cube
        let cube3D = """
        # Test 3D LUT
        TITLE "Test Cube"
        LUT_3D_SIZE 2
        DOMAIN_MIN 0.0 0.0 0.0
        DOMAIN_MAX 1.0 1.0 1.0
        0.0 0.0 0.0
        1.0 0.0 0.0
        0.0 1.0 0.0
        1.0 1.0 0.0
        0.0 0.0 1.0
        1.0 0.0 1.0
        0.0 1.0 1.0
        1.0 1.0 1.0
        """
        let lut3d = try LUTParser.parseCube(cube3D)
        XCTAssertEqual(lut3d.title, "Test Cube")
        XCTAssertEqual(lut3d.size, 2)
        XCTAssertEqual(lut3d.data.count, 8)
        XCTAssertEqual(lut3d.data[0].x, 0.0, accuracy: 1e-5)
        XCTAssertEqual(lut3d.data[1].x, 1.0, accuracy: 1e-5) // R=1, G=0, B=0
        XCTAssertEqual(lut3d.data[7], SIMD4<Float>(1, 1, 1, 1))

        // Synthetic 1D .cube
        let cube1D = """
        TITLE "Test 1D"
        LUT_1D_SIZE 3
        0.0 0.0 0.0
        0.5 0.4 0.6
        1.0 1.0 1.0
        """
        let lut1d = try LUTParser.parseCube(cube1D)
        XCTAssertEqual(lut1d.title, "Test 1D")
        XCTAssertEqual(lut1d.size, 33)
        XCTAssertEqual(lut1d.data.count, 33 * 33 * 33)
    }

    func test3DLParsing() throws {
        // Synthetic 2x2x2 .3dl (10-bit 0..1023, B-fastest)
        let content = """
        0 1023
        0 0 0
        0 0 1023
        0 1023 0
        0 1023 1023
        1023 0 0
        1023 0 1023
        1023 1023 0
        1023 1023 1023
        """
        let lut = try LUTParser.parse3DL(content)
        XCTAssertEqual(lut.size, 2)
        XCTAssertEqual(lut.data.count, 8)
        // Index 1 in R-fastest is (r=1, g=0, b=0) -> (1, 0, 0)
        XCTAssertEqual(lut.data[1].x, 1.0, accuracy: 1e-4)
        XCTAssertEqual(lut.data[1].z, 0.0, accuracy: 1e-4)
    }

    func testBuiltinFilmLUTsValidity() {
        XCTAssertEqual(BuiltinFilmLUTs.allPresets.count, 5)
        for preset in BuiltinFilmLUTs.allPresets {
            let lut = preset.lut
            XCTAssertEqual(lut.size, 33)
            XCTAssertEqual(lut.data.count, 33 * 33 * 33)
            for entry in lut.data {
                XCTAssertTrue(entry.x >= 0 && entry.x <= 1)
                XCTAssertTrue(entry.y >= 0 && entry.y <= 1)
                XCTAssertTrue(entry.z >= 0 && entry.z <= 1)
            }
        }
    }

    func testEndToEndNikonNEFPipelineAndJPEGExport() throws {
        let nefURL = URL(fileURLWithPath: "/Users/wangkai71/go/darkroom/_GOO4760.NEF")
        guard FileManager.default.fileExists(atPath: nefURL.path) else {
            throw XCTSkip("_GOO4760.NEF not present in workspace")
        }

        let loader = RAWLoader()
        let meta = try loader.loadMetadata(from: nefURL)
        XCTAssertEqual(meta.width, 8256)
        XCTAssertEqual(meta.height, 5504)

        let engine = try RenderEngine()
        let proxy = try loader.decodeToLinearTexture(
            url: nefURL,
            maxLongEdge: 2048,
            device: engine.device,
            ciContext: engine.ciContext
        )
        XCTAssertEqual(max(proxy.width, proxy.height), 2048)

        var params = EditParameters()
        params.exposure = 0.5
        params.curves.master = [
            CurvePoint(x: 0.0, y: 0.0),
            CurvePoint(x: 0.25, y: 0.20),
            CurvePoint(x: 0.75, y: 0.82),
            CurvePoint(x: 1.0, y: 1.0)
        ]
        params.splitToning = SplitToning(
            shadowHue: 0.58,
            shadowSaturation: 0.25,
            highlightHue: 0.10,
            highlightSaturation: 0.20,
            balance: 0.1
        )
        params.filmLUT = FilmLUTSettings(
            selectedPresetID: "portra400",
            intensity: 0.85,
            inputSpace: .sRGB
        )
        params.grain = GrainProfile.medium400.defaultSettings
        params.geometry.straightenDegrees = 5.0
        params.geometry.cropX = 0.05
        params.geometry.cropY = 0.05
        params.geometry.cropWidth = 0.90
        params.geometry.cropHeight = 0.90
        params.geometry.aspectRatio = .ratio3x2

        let portraLUT = BuiltinFilmLUTs.preset(for: "portra400")?.lut
        let rendered = try engine.render(source: proxy, params: params, lut: portraLUT)
        XCTAssertGreaterThan(rendered.width, 1000)
        XCTAssertGreaterThan(rendered.height, 600)

        // Verify non-black, non-NaN output pixels from shared MTLTexture
        let sampleCount = rendered.width * rendered.height
        var pixels = [UInt16](repeating: 0, count: sampleCount * 4)
        rendered.getBytes(
            &pixels,
            bytesPerRow: rendered.width * 8,
            from: MTLRegionMake2D(0, 0, rendered.width, rendered.height),
            mipmapLevel: 0
        )
        var nonZeroCount = 0
        for i in stride(from: 0, to: pixels.count, by: 400) {
            let r = Float(Float16(bitPattern: pixels[i]))
            let g = Float(Float16(bitPattern: pixels[i + 1]))
            let b = Float(Float16(bitPattern: pixels[i + 2]))
            XCTAssertFalse(r.isNaN || g.isNaN || b.isNaN, "Rendered pixel contains NaN")
            if r > 0.01 || g > 0.01 || b > 0.01 {
                nonZeroCount += 1
            }
        }
        XCTAssertGreaterThan(nonZeroCount, 10, "Rendered output should not be all black")

        // Export 1: Web HD (2048px) sRGB
        let exporter = JPEGExporter()
        let tempDir = FileManager.default.temporaryDirectory
        let webHDURL = tempDir.appendingPathComponent("darkroom_test_webhd_\(UUID().uuidString).jpg")
        let compactP3URL = tempDir.appendingPathComponent("darkroom_test_compact_p3_\(UUID().uuidString).jpg")
        defer {
            try? FileManager.default.removeItem(at: webHDURL)
            try? FileManager.default.removeItem(at: compactP3URL)
        }

        try exporter.export(
            rawURL: nefURL,
            metadata: meta,
            params: params,
            lut: portraLUT,
            spec: JPEGExportSpec(resolutionPreset: .resWebHD, colorSpace: .sRGB, quality: 0.92, preserveEXIF: true, stripGPS: true),
            renderEngine: engine,
            destinationURL: webHDURL
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: webHDURL.path))
        let src1 = try XCTUnwrap(CGImageSourceCreateWithURL(webHDURL as CFURL, nil))
        let props1 = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src1, 0, nil) as? [CFString: Any])
        let w1 = try XCTUnwrap(props1[kCGImagePropertyPixelWidth] as? Int)
        let h1 = try XCTUnwrap(props1[kCGImagePropertyPixelHeight] as? Int)
        XCTAssertEqual(max(w1, h1), 2048)
        XCTAssertNotNil(props1[kCGImagePropertyProfileName])
        XCTAssertNotNil(props1[kCGImagePropertyExifDictionary])

        // Export 2: Compact (1200px) Display P3
        try exporter.export(
            rawURL: nefURL,
            metadata: meta,
            params: params,
            lut: portraLUT,
            spec: JPEGExportSpec(resolutionPreset: .resCompact, colorSpace: .displayP3, quality: 0.85, preserveEXIF: true, stripGPS: true),
            renderEngine: engine,
            destinationURL: compactP3URL
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: compactP3URL.path))
        let src2 = try XCTUnwrap(CGImageSourceCreateWithURL(compactP3URL as CFURL, nil))
        let props2 = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(src2, 0, nil) as? [CFString: Any])
        let w2 = try XCTUnwrap(props2[kCGImagePropertyPixelWidth] as? Int)
        let h2 = try XCTUnwrap(props2[kCGImagePropertyPixelHeight] as? Int)
        XCTAssertEqual(max(w2, h2), 1200)
        XCTAssertNotNil(props2[kCGImagePropertyProfileName])
        XCTAssertNotNil(props2[kCGImagePropertyExifDictionary])
    }
}
