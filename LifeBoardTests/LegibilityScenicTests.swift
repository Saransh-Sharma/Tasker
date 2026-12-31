import SwiftUI
import UIKit
import XCTest
@testable import LifeBoard

@MainActor
final class LegibilityScenicTests: XCTestCase {
    private let styles: [UIUserInterfaceStyle] = [.light, .dark]

    func testImagesUseTheSampleEvenWhenSystemAppearanceIsOpposite() {
        let palette = Theme(index: 0).tokens.color
        for style in styles {
            let traits = UITraitCollection(userInterfaceStyle: style)
            for role in [LegibilityRole.primary, .secondary, .metadata, .onImage, .disabled, .action] {
                for (light, ground) in [(0.0, UIColor.black), (1.0, UIColor.white)] {
                    let ink = palette.color(for: role, on: .image, imageLuminance: light)
                    XCTAssertGreaterThanOrEqual(contrastRatio(ink.resolvedColor(with: traits), ground), 4.5)
                }
            }
        }
    }

    func testSelectedAndDisabledInksClearRealWellAndThumb() {
        let palette = Theme(index: 0).tokens.color
        for style in styles {
            for variant in [UIAccessibilityContrast.normal, .high] {
                let traits = UITraitCollection { t in
                    t.userInterfaceStyle = style
                    t.accessibilityContrast = variant
                }
                for plane in [palette.surfacePrimary, palette.surfaceSecondary, palette.surfaceTertiary] {
                    let ground = plane.resolvedColor(with: traits)
                    let words = [palette.textDisabled, palette.textQuaternary, palette.statusSuccess,
                                 palette.statusWarning, palette.statusDanger, palette.stateInfo]
                    for token in words {
                        let ink = token.resolvedColor(with: traits)
                        XCTAssertGreaterThanOrEqual(contrastRatio(composited(ink, over: ground), ground), 4.5)
                    }
                    for token in [palette.actionFocus, palette.taskCheckboxBorder, palette.chartSecondary] {
                        XCTAssertGreaterThanOrEqual(contrastRatio(token.resolvedColor(with: traits), ground), 3)
                    }
                }
                for role in [LegibilityRole.primary, .disabled, .onAccent] {
                    let ink = palette.color(for: role, on: .accent).resolvedColor(with: traits)
                    XCTAssertGreaterThanOrEqual(contrastRatio(ink, palette.actionPrimary.resolvedColor(with: traits)), 4.5)
                }
            }
        }
    }

    func testLightAndDarkHeaderReadingFieldsAcrossAllSixPhases() {
        for kind in ScenicLandscape.Kind.allCases where kind != .automatic {
            for style in styles {
                let palette = kind.palette(dark: style == .dark)
                let ink = resolvedColor(kind.ink, style: style)
                let ground = resolvedColor(palette.zenith, style: style)
                XCTAssertGreaterThanOrEqual(contrastRatio(ink, ground), 4.5, "\(kind)")
            }
        }
    }

    func testHeaderExpandsWithTheWords() throws {
        for kind in [ScenicLandscape.Kind.morning, .night] {
            let header = ScenicLandscapeHeader(kind, title: "A long translated title", subtitle: "Tuesday morning", isActive: false)
                .frame(width: 320)
                .fixedSize(horizontal: false, vertical: true)
            let regular = try XCTUnwrap(ImageRenderer(content: header.dynamicTypeSize(.large)).uiImage)
            let large = try XCTUnwrap(ImageRenderer(content: header.dynamicTypeSize(.accessibility5)).uiImage)
            XCTAssertGreaterThan(large.size.height, regular.size.height)
            XCTAssertEqual(large.size.width, regular.size.width)
        }
    }
}
