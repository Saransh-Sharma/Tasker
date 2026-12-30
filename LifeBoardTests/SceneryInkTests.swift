import SwiftUI
import UIKit
import XCTest
@testable import LifeBoard

/// Text drawn straight on the landscape: light at night, dark by day.
@MainActor
final class SceneryInkTests: XCTestCase {
    func testInkIsLightAtNightAndDarkByDay() throws {
        XCTAssertGreaterThan(try inkBrightness(.night), 0.8)
        for phase in [CelestialPhase.dawn, .morning, .midday, .goldenHour] {
            XCTAssertLessThan(try inkBrightness(phase), 0.3, "\(phase)")
        }
    }

    /// Paper a scaffold laid over the sky takes paper ink, at night too.
    func testInkOnPaperStaysDarkAtNight() throws {
        XCTAssertLessThan(try inkBrightness(.night, isUnderPaper: true), 0.3)
    }

    /// Bar titles and headings use paper ink on every screen below a root, so
    /// the paper must carry it over the darkest plate, wherever they scroll.
    func testNightPaperCarriesDarkInkFromTopToBottom() {
        XCTAssertTrue(SceneryPaper.isThick(phase: .night, colorScheme: .light))
        XCTAssertFalse(SceneryPaper.isThick(phase: .night, colorScheme: .dark), "Dark appearance has light ink")
        XCTAssertFalse(SceneryPaper.isThick(phase: .morning, colorScheme: .light))

        let paper = resolvedColor(Color(SemanticColorTokens.foundationCanvas), style: .light)
        let ink = resolvedColor(Color(SemanticColorTokens.inkSecondary), style: .light)
        let screens = [SceneryPaper.featureStops(isDark: false, isThick: true)]
            + [ScreenMode.editor, .utility, .focused].map { SceneryPaper.scaffoldStops(mode: $0, isThick: true) }
        for stop in screens.flatMap({ $0 }) {
            let ground = composited(paper.withAlphaComponent(stop.opacity), over: .black)
            XCTAssertGreaterThanOrEqual(contrastRatio(ink, ground), 4.5, "at \(stop.location)")
        }
    }

    func testDayPaperIsUnchanged() {
        XCTAssertEqual(
            SceneryPaper.featureStops(isDark: false, isThick: false).map { $0.opacity }, [0.12, 0.34, 0.78, 0.96, 0.86, 0.62]
        )
    }

    private func inkBrightness(_ phase: CelestialPhase, isUnderPaper: Bool = false) throws -> CGFloat {
        let swatch = Rectangle()
            .nightSkyAwareForeground(Color(SemanticColorTokens.inkPrimary))
            .frame(width: 4, height: 4)
            .environment(\.lifeBoardAtmosphereSnapshot, AtmosphereSnapshot.resolve().replacingPhase(phase))
            .environment(\.sceneryIsUnderPaper, isUnderPaper)
            .environment(\.colorScheme, .light)
        let image = try XCTUnwrap(ImageRenderer(content: swatch).cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        try pixel.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return pixel.prefix(3).reduce(CGFloat.zero) { $0 + CGFloat($1) } / (3 * 255)
    }
}
